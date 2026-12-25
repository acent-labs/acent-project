import AppKit
import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

private actor SidebarProjectServer {
    let login: String
    var loads: [String: Int] = [:]

    init(_ login: String) { self.login = login }

    nonisolated var client: GitHubClient {
        GitHubClient(token: "") { try await self.respond($0) }
    }

    private func page(_ rows: [Any]) -> [String: Any] {
        ["nodes": rows, "pageInfo": ["hasNextPage": false, "endCursor": ""] as [String: Any]]
    }

    private func repo() -> [String: Any] {
        ["id": "repo-app", "name": "app", "nameWithOwner": "demo/app", "url": "https://example.org/repo",
         "owner": ["login": "demo", "__typename": "Organization"],
         "isPrivate": false, "isArchived": false, "isFork": false,
         "stargazerCount": 0, "hasIssuesEnabled": true, "viewerCanCreateIssues": true,
         "issues": ["totalCount": 0], "pullRequests": ["totalCount": 0], "repositoryTopics": page([])]
    }

    private func summary(_ id: String, title: String) -> [String: Any] {
        ["id": id, "number": 1, "title": title, "url": "https://example.org/\(id)", "closed": false,
         "repositories": ["nodes": [["nameWithOwner": "demo/app"]]], "items": ["totalCount": 0]]
    }

    private func detail(_ id: String) -> [String: Any] {
        ["id": id, "number": 1, "title": "\(id)-\(loads[id, default: 0])", "closed": false,
         "url": "https://example.org/\(id)", "viewerCanUpdate": true,
         "owner": ["login": "demo"],
         "repositories": ["nodes": [["nameWithOwner": "demo/app"]]],
         "fields": ["nodes": []],
         "items": ["nodes": [], "totalCount": 0]]
    }

    private func respond(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let url = try XCTUnwrap(request.url)
        let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                                     headerFields: ["X-OAuth-Scopes": "project, repo"]))
        if url.path == "/user" { return (Data(#"{"login":"\#(login)"}"#.utf8), response) }
        if url.path == "/user/repos" { return (Data("[]".utf8), response) }
        if url.path.hasPrefix("/search/") {
            return (try JSONSerialization.data(withJSONObject: ["total_count": 0, "incomplete_results": false, "items": []]), response)
        }
        let body = try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any]
        let data: [String: Any]
        switch body?["query"] as? String {
        case Q.viewer:
            data = ["viewer": ["id": login, "login": login, "organizations": page([])]]
        case Q.viewerRepos:
            data = ["viewer": ["repositories": page([repo()])]]
        case Q.dashboard:
            let result = ["issueCount": 0]
            data = ["review": result, "mine": result, "assigned": result]
        case Q.projects:
            data = ["viewer": ["organizations": page([]), "projectsV2": page([
                summary("p1", title: "One"),
                summary("p2", title: "Two"),
                summary("p3", title: "Three")
            ])]]
        case Q.projectDetail:
            let id = try XCTUnwrap((body?["variables"] as? [String: Any])?["id"] as? String)
            loads[id, default: 0] += 1
            data = ["node": detail(id)]
        default:
            throw URLError(.badURL)
        }
        return (try JSONSerialization.data(withJSONObject: ["data": data]), response)
    }
}

@MainActor
final class SidebarProjectMenuTests: XCTestCase {
    private func makeStore(defaults: UserDefaults) -> AppStore {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return AppStore(snapshotURL: url, authDefaults: defaults, githubLogin: nil)
    }

    func testMoveHideUnhideAndRefreshStayLocalThenReload() async throws {
        let suite = "SidebarProjectMenu-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = makeStore(defaults: defaults)
        let server = SidebarProjectServer("alice")
        await store.connect { _ in (server.client, "Test") }
        XCTAssertEqual(store.orderedSidebarProjects.map(\.id), ["p1", "p2", "p3"])
        XCTAssertTrue(store.canAddProjectItem)
        XCTAssertEqual(store.preferredNewIssueRepo(for: "p1"), "demo/app")

        store.moveSidebarProject(id: "p1", by: -1)
        XCTAssertEqual(store.orderedSidebarProjects.map(\.id), ["p1", "p2", "p3"])
        store.moveSidebarProject(id: "p1", by: 1)
        XCTAssertEqual(store.orderedSidebarProjects.map(\.id), ["p2", "p1", "p3"])
        store.moveSidebarProject(id: "p3", by: 1)
        XCTAssertEqual(store.orderedSidebarProjects.map(\.id), ["p2", "p1", "p3"])
        store.moveSidebarProject(id: "p3", by: -1)
        XCTAssertEqual(store.orderedSidebarProjects.map(\.id), ["p2", "p3", "p1"])

        store.hideSidebarProject("p3")
        XCTAssertEqual(store.orderedSidebarProjects.map(\.id), ["p2", "p1"])
        XCTAssertEqual(store.hiddenSidebarProjectCount, 1)
        XCTAssertEqual(store.hiddenSidebarProjects.map(\.id), ["p3"])
        store.showHiddenSidebarProjects = true
        XCTAssertEqual(store.orderedSidebarProjects.map(\.id), ["p2", "p3", "p1"])
        store.unhideSidebarProject("p3")
        XCTAssertEqual(store.hiddenSidebarProjectCount, 0)
        XCTAssertFalse(store.showHiddenSidebarProjects)
        XCTAssertEqual(store.orderedSidebarProjects.map(\.id), ["p2", "p3", "p1"])

        store.hideSidebarProject("p2")
        store.section = .home
        store.projectModes["p1"] = .gantt
        store.requestNewProjectItem("p1")
        XCTAssertEqual(store.section, .project("p1"))
        XCTAssertEqual(store.projectModes["p1"], .gantt)
        XCTAssertEqual(store.pendingNewProjectItem, "p1")
        XCTAssertEqual(store.issues?.newRepository, "demo/app")

        store.section = .project("p1")
        store.projectModes["p1"] = .insight
        store.requestNewProjectItem("p1")
        XCTAssertEqual(store.projectModes["p1"], .insight)

        let before = await server.loads["p1", default: 0]
        await store.refreshProject("p1")
        let after = await server.loads["p1", default: 0]
        XCTAssertEqual(after, before + 1)
        XCTAssertEqual(store.projectCache["p1"]?.title, "p1-\(after)")

        let relaunched = makeStore(defaults: defaults)
        await relaunched.connect { _ in (server.client, "Test") }
        XCTAssertEqual(relaunched.orderedSidebarProjects.map(\.id), ["p3", "p1"])
        XCTAssertEqual(relaunched.hiddenSidebarProjectIDs, ["p2"])
        XCTAssertEqual(SidebarOrderStore.loadProjects(account: "alice", defaults: defaults), ["p2", "p3", "p1"])
        XCTAssertEqual(SidebarHiddenStore.loadProjects(account: "alice", defaults: defaults), ["p2"])

        let other = makeStore(defaults: defaults)
        let bob = SidebarProjectServer("bob")
        await other.connect { _ in (bob.client, "Test") }
        XCTAssertEqual(other.orderedSidebarProjects.map(\.id), ["p1", "p2", "p3"])
        XCTAssertTrue(other.hiddenSidebarProjectIDs.isEmpty)
    }

    func testAddItemAndRefreshGuardsBeforeLogin() {
        let store = AppStore(snapshotURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
                             githubLogin: nil)
        XCTAssertFalse(store.canRefreshProject)
        XCTAssertEqual(store.refreshProjectHelp, "GitHub에 연결된 뒤에 새로고침할 수 있습니다.")
        XCTAssertFalse(store.canAddProjectItem)
        XCTAssertEqual(store.addProjectItemHelp, "GitHub에 연결된 뒤에 항목을 추가할 수 있습니다.")
        store.requestNewProjectItem("p1")
        XCTAssertNil(store.pendingNewProjectItem)
    }

    @MainActor
    func testAppKitSidebarMenuKeepsTitlesOrderAndDisabledBounds() {
        let target = NSObject()
        let entries = ContextMenus.sidebarProject(
            hasURL: true, index: 0, count: 3, hidden: false,
            canRefresh: true, canAddItem: true)
        let menu = SidebarProjectNSMenu.make(entries: entries, target: target, action: #selector(NSObject.description))
        XCTAssertFalse(menu.autoenablesItems)
        let titles = menu.items.compactMap { $0.isSeparatorItem ? nil : $0.title }
        XCTAssertEqual(titles, [
            "보드로 열기", "표로 열기", "간트로 열기", "인사이트로 열기",
            "GitHub에서 열기", "링크 복사",
            "이 프로젝트 새로고침", "새 항목 추가",
            "위로 이동", "아래로 이동", "사이드바에서 숨기기"
        ])
        XCTAssertEqual(menu.items.filter(\.isSeparatorItem).count, 3)
        let up = menu.items.first { $0.title == "위로 이동" }
        XCTAssertEqual(up?.isEnabled, false)
        XCTAssertEqual(up?.toolTip, "이미 맨 위입니다.")
        XCTAssertEqual((up?.representedObject as? SidebarProjectMenuActionBox)?.action, .moveSidebarProjectUp)
        XCTAssertEqual(menu.items.first { $0.title == "아래로 이동" }?.isEnabled, true)
        XCTAssertNil(menu.items.first { $0.title == "보드로 열기" }?.toolTip)

        let hidden = ContextMenus.sidebarProject(
            hasURL: false, index: 2, count: 3, hidden: true,
            canRefresh: false, refreshHelp: "GitHub에 연결된 뒤에 새로고침할 수 있습니다.",
            canAddItem: false, addItemHelp: "이슈를 만들 수 있는 저장소가 없습니다.")
        let hiddenMenu = SidebarProjectNSMenu.make(entries: hidden, target: target, action: #selector(NSObject.description))
        XCTAssertEqual(hiddenMenu.items.compactMap { $0.isSeparatorItem ? nil : $0.title }, [
            "보드로 열기", "표로 열기", "간트로 열기", "인사이트로 열기",
            "이 프로젝트 새로고침", "새 항목 추가",
            "위로 이동", "아래로 이동", "사이드바에 다시 표시"
        ])
        XCTAssertEqual(hiddenMenu.items.first { $0.title == "이 프로젝트 새로고침" }?.isEnabled, false)
        XCTAssertEqual(hiddenMenu.items.first { $0.title == "새 항목 추가" }?.toolTip, "이슈를 만들 수 있는 저장소가 없습니다.")
        XCTAssertEqual(hiddenMenu.items.first { $0.title == "아래로 이동" }?.isEnabled, false)
        XCTAssertEqual((hiddenMenu.items.last?.representedObject as? SidebarProjectMenuActionBox)?.action, .unhideSidebarProject)
    }
}
