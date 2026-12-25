import Foundation

package extension PageInfo {
    package func next(seen: inout Set<String>) throws -> String? {
        guard hasNextPage else { return nil }
        guard let endCursor, !endCursor.isEmpty, seen.insert(endCursor).inserted else {
            throw GitHubError.graphQL(L10n.t("GitHub가 다음 페이지를 반환하지 않았습니다. 새로고침해 주세요."))
        }
        return endCursor
    }
}

package extension GitHubClient {
    private func repositoryOrganizations() async throws -> [String] {
        struct Repository: Decodable {
            struct Owner: Decodable {
                let type: String
                let login: String
            }
            let id: Int
            let owner: Owner
        }
        var page = 1
        var owners: [String] = []
        var seen = Set<Int>()
        while true {
            try Task.checkCancellation()
            let (repos, more): ([Repository], Bool) = try await getPage("user/repos?per_page=100&page=\(page)")
            let new = repos.filter { seen.insert($0.id).inserted }
            owners += new.compactMap { $0.owner.type == "Organization" ? $0.owner.login : nil }
            guard more else { return owners }
            guard !new.isEmpty else { throw GitHubError.graphQL(L10n.t("저장소 소유자 조회 중 페이지가 반복되었습니다.")) }
            page += 1
        }
    }

    package func projectSummaries(login: String, memberships: [OrgNode], repositoryOwners: [String],
                          checkMetadata: Bool) async throws -> ([ProjectSummary], [OrgNode], [String]) {
        var summaries: [ProjectSummary] = []
        var ids = Set<String>()
        var alerts: [String] = []
        var known = Set<String>()
        var organizations = memberships.filter { known.insert($0.login.lowercased()).inserted }
        var queried = Set<String>()
        var personalCursors = Set<String>()
        var organizationCursors = Set<String>()
        var after: String?
        var orgAfter: String?
        var first = true

        func collect(_ page: Conn<ProjectSummaryNode>?, owner: String) {
            guard let page else {
                alerts.append(L10n.ownerProjectsUnavailable(owner))
                return
            }
            for node in page.list where ids.insert(node.id).inserted {
                summaries.append(ProjectSummary(node, owner: owner))
            }
        }

        func collectOrganization(_ org: ProjectListData.OrgProjects, direct: Bool = false) async throws {
            let key = org.login.lowercased()
            if known.insert(key).inserted { organizations.append(OrgNode(id: org.id, login: org.login)) }
            guard direct || org.projectsV2 != nil else { return }
            guard queried.insert(key).inserted else { return }
            var page = org.projectsV2
            collect(page, owner: org.login)
            var cursors = Set<String>()
            while let cursor = try page?.pageInfo?.next(seen: &cursors) {
                try Task.checkCancellation()
                let (result, messages): (NodeData<ProjectListData.OrgProjects>, [String]) =
                    try await graphQL(Q.moreOrgProjects, ["id": org.id, "after": cursor])
                alerts += messages
                guard let node = result.node, node.id == org.id else {
                    throw GitHubError.graphQL(L10n.t("조직 프로젝트의 다음 페이지를 확인할 수 없습니다."))
                }
                page = node.projectsV2
                collect(page, owner: org.login)
            }
        }

        var viewerError: Error?
        do {
            repeat {
                try Task.checkCancellation()
                let (data, errors): (ProjectListData, [String]) = try await graphQL(Q.projects, [
                    "after": after as Any? ?? NSNull(), "orgAfter": orgAfter as Any? ?? NSNull()
                ])
                alerts += errors
                if first || after != nil {
                    let page = data.viewer.projectsV2
                    collect(page, owner: login)
                    after = try page?.pageInfo?.next(seen: &personalCursors)
                }
                if first || orgAfter != nil {
                    let orgs = data.viewer.organizations
                    for org in orgs?.list ?? [] {
                        do { try await collectOrganization(org) }
                        catch {
                            if LoadCancellation.shouldIgnore(error) { throw error }
                            alerts.append("\(org.login) · \(error.localizedDescription)")
                        }
                    }
                    orgAfter = try orgs?.pageInfo?.next(seen: &organizationCursors)
                }
                first = false
            } while after != nil || orgAfter != nil
        } catch {
            if LoadCancellation.shouldIgnore(error) { throw error }
            viewerError = error
            alerts.append(error.localizedDescription)
        }

        var candidates = organizations.map(\.login) + repositoryOwners
        if checkMetadata {
            do { candidates += try await repositoryOrganizations() }
            catch {
                if LoadCancellation.shouldIgnore(error) { throw error }
                alerts.append(L10n.orgDiscoveryFailed(error.localizedDescription))
            }
        }
        var attempted = queried
        for owner in candidates where attempted.insert(owner.lowercased()).inserted {
            try Task.checkCancellation()
            do {
                let (result, messages): (OrganizationProjectsData, [String]) =
                    try await graphQL(Q.orgProjects, ["login": owner])
                guard let org = result.organization, org.login.lowercased() == owner.lowercased() else {
                    throw GitHubError.graphQL(messages.first ?? L10n.t("조직을 확인할 수 없습니다."))
                }
                alerts += messages.map { "\(owner) · \($0)" }
                try await collectOrganization(org, direct: true)
            } catch {
                if LoadCancellation.shouldIgnore(error) { throw error }
                alerts.append(L10n.orgProjectsFailed(owner: owner, error: error.localizedDescription))
            }
        }
        try Task.checkCancellation()
        if let viewerError, first && queried.isEmpty && summaries.isEmpty { throw viewerError }
        return (summaries, organizations, alerts)
    }

    package func searchPages(_ initial: SearchConn, query: String) async throws -> (SearchResult, [String]) {
        struct Search: Decodable {
            let search: SearchConn
        }
        var page = initial
        var seen = Set<String>()
        var cursors = Set<String>()
        var items: [Work] = []
        var alerts: [String] = []
        do {
            while true {
                for node in page.nodes ?? [] {
                    if let node, let work = Work(node), seen.insert(work.id).inserted { items.append(work) }
                }
                guard let after = try page.pageInfo?.next(seen: &cursors) else { break }
                try Task.checkCancellation()
                let (next, errors): (Search, [String]) = try await graphQL(Q.moreSearch, ["query": query, "after": after])
                page = next.search
                alerts += errors
            }
        } catch {
            if LoadCancellation.shouldIgnore(error) { throw error }
            alerts.append(error.localizedDescription)
        }
        if items.count < initial.issueCount {
            alerts.append(L10n.searchTruncated(total: initial.issueCount, loaded: items.count))
        }
        return (SearchResult(count: initial.issueCount, items: items), alerts)
    }
}
