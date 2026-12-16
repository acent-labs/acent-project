import Foundation

struct ListedRepository: Decodable, Sendable {
    struct Owner: Decodable, Sendable {
        let type: String
        let login: String
    }

    let id: Int
    let nodeID: String?
    let fullName: String?
    let owner: Owner

    enum CodingKeys: String, CodingKey {
        case id, owner
        case nodeID = "node_id"
        case fullName = "full_name"
    }
}

struct HydratedRepositories {
    let nodes: [RepoNode]
    let unreadable: Int
    let messages: [String]
    let failures: [String]
}

extension GitHubClient {
    func listedRepositories() async throws -> [ListedRepository] {
        var page = 1
        var listed: [ListedRepository] = []
        var seen = Set<Int>()
        while true {
            try Task.checkCancellation()
            let (rows, more): ([ListedRepository], Bool) = try await getPage("user/repos?per_page=100&page=\(page)")
            let new = rows.filter { seen.insert($0.id).inserted }
            listed += new
            guard more else { return listed }
            guard !new.isEmpty else { throw GitHubError.graphQL("저장소 목록 조회 중 페이지가 반복되었습니다.") }
            page += 1
        }
    }

    func repositories(ids: [String]) async throws -> HydratedRepositories {
        var nodes: [RepoNode] = []
        var unreadable = 0
        var messages: [String] = []
        var failures: [String] = []
        for start in stride(from: 0, to: ids.count, by: 100) {
            try Task.checkCancellation()
            let batch = Array(ids[start..<min(start + 100, ids.count)])
            do {
                let (data, errors): (RepoNodesData, [String]) = try await graphQL(Q.repoNodes, ["ids": batch])
                messages += errors
                let found = data.nodes.compactMap { $0?.value }
                failures += data.nodes.compactMap { $0?.failure }
                unreadable += batch.count - found.count
                nodes += found
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                unreadable += batch.count
                failures.append("저장소 \(batch.count)개 상세 조회 · \(error.localizedDescription)")
            }
        }
        return HydratedRepositories(nodes: nodes, unreadable: unreadable, messages: messages, failures: failures)
    }
}
