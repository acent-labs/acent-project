import Foundation

extension PageInfo {
    func next(seen: inout Set<String>) throws -> String? {
        guard hasNextPage else { return nil }
        guard let endCursor, !endCursor.isEmpty, seen.insert(endCursor).inserted else {
            throw GitHubError.graphQL("GitHub가 다음 페이지를 반환하지 않았습니다. 새로고침해 주세요.")
        }
        return endCursor
    }
}

extension GitHubClient {
    func projectSummaries(login: String) async throws -> ([ProjectSummary], [String]) {
        var summaries: [ProjectSummary] = []
        var ids = Set<String>()
        var alerts: [String] = []
        var people = Set<String>()
        var organizations = Set<String>()
        var after: String?
        var orgAfter: String?
        var first = true

        func collect(_ page: Conn<ProjectSummaryNode>?, owner: String) {
            guard let page else {
                alerts.append("\(owner) 프로젝트를 확인할 수 없습니다.")
                return
            }
            for node in page.list where ids.insert(node.id).inserted {
                summaries.append(ProjectSummary(node, owner: owner))
            }
        }

        repeat {
            try Task.checkCancellation()
            let (data, errors): (ProjectListData, [String]) = try await graphQL(Q.projects, [
                "after": after as Any? ?? NSNull(), "orgAfter": orgAfter as Any? ?? NSNull()
            ])
            alerts += errors
            if first || after != nil {
                let page = data.viewer.projectsV2
                collect(page, owner: login)
                after = try page?.pageInfo?.next(seen: &people)
            }
            if first || orgAfter != nil {
                let orgs = data.viewer.organizations
                for org in orgs.list {
                    var page = org.projectsV2
                    collect(page, owner: org.login)
                    var cursors = Set<String>()
                    do {
                        while let cursor = try page?.pageInfo?.next(seen: &cursors) {
                            try Task.checkCancellation()
                            let (result, messages): (NodeData<ProjectListData.OrgProjects>, [String]) =
                                try await graphQL(Q.moreOrgProjects, ["id": org.id, "after": cursor])
                            alerts += messages
                            page = result.node?.projectsV2
                            collect(page, owner: org.login)
                        }
                    } catch {
                        alerts.append("\(org.login) · \(error.localizedDescription)")
                    }
                }
                orgAfter = try orgs.pageInfo?.next(seen: &organizations)
            }
            first = false
        } while after != nil || orgAfter != nil
        return (summaries, alerts)
    }

    func searchPages(_ initial: SearchConn, query: String) async -> (SearchResult, [String]) {
        struct Search: Decodable { let search: SearchConn }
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
            alerts.append(error.localizedDescription)
        }
        if items.count < initial.issueCount {
            alerts.append("GitHub 검색 결과 \(initial.issueCount)건 중 \(items.count)건을 가져왔습니다.")
        }
        return (SearchResult(count: initial.issueCount, items: items), alerts)
    }
}
