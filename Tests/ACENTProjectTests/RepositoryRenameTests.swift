import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

@MainActor
final class RepositoryRenameTests: XCTestCase {
    private let old = "acent-labs/git-desk"
    private let new = "acent-labs/acent-project"

    private func preferences() throws -> UserDefaults {
        let key = "test.acent-project.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: key))
        addTeardownBlock { defaults.removePersistentDomain(forName: key) }
        return defaults
    }

    private func repository(_ name: String, id: String = "R_kgDOWSmMLQ") throws -> Repo {
        let json: [String: Any] = [
            "name": String(name.split(separator: "/").last!), "nameWithOwner": name, "id": id,
            "owner": ["login": String(name.split(separator: "/")[0])],
            "url": "https://github.com/" + name, "isPrivate": false, "isArchived": false,
            "isFork": false, "stargazerCount": 0, "issues": ["totalCount": 0],
            "pullRequests": ["totalCount": 0], "repositoryTopics": ["nodes": []]
        ]
        return try Repo(JSONDecoder().decode(RepoNode.self, from: JSONSerialization.data(withJSONObject: json)))
    }

    func testOnlyKnownUnambiguousRepositoryCanReconcileNames() async throws {
        XCTAssertNil(RepositoryRename(repositories: []))
        XCTAssertNil(RepositoryRename(repositories: [try repository(new, id: "other")]))
        XCTAssertNil(RepositoryRename(repositories: [try repository("another/acent-project")]))
        XCTAssertNil(RepositoryRename(repositories: [try repository(new), try repository(old, id: "reused")]))
        let route = try XCTUnwrap(RepositoryRename(repositories: [try repository(new)]))
        XCTAssertEqual(route.resolve(old.uppercased()), new)
        for name in ["", new, old + "-other", "another/git-desk", old + "#1"] {
            XCTAssertEqual(route.resolve(name), name)
        }
    }

    func testSavedViewsFollowRenameAndRollbackWithoutRewritingStoredData() async throws {
        let defaults = try preferences()
        let original = HomePreferences(account: "person", defaults: defaults)
        original.togglePin("project")
        original.filter = HomeFilter(projectID: "project", repo: old, assignee: "person", search: old)
        original.save(name: old)
        let id = try XCTUnwrap(original.views.first?.id)
        let data = try XCTUnwrap(defaults.data(forKey: "projectHome.person"))
        let home = HomePreferences(account: "Person", defaults: defaults)
        home.open(try XCTUnwrap(home.views.first).filter)
        for name in [new, new, old, new] {
            home.reconcileRepositories([try repository(name)])
            let saved = try XCTUnwrap(home.views.first)
            XCTAssertEqual(saved.id, id)
            XCTAssertEqual(saved.name, old)
            XCTAssertEqual(saved.filter.repo, name)
            XCTAssertEqual(saved.filter.search, old)
            XCTAssertEqual(saved.filter.assignee, "person")
            XCTAssertEqual(home.filter, saved.filter)
            XCTAssertEqual(home.pins, ["project"])
            XCTAssertEqual(defaults.data(forKey: "projectHome.person"), data)
        }
        home.save(name: "second")
        let restored = HomePreferences(account: "person", defaults: defaults)
        restored.reconcileRepositories([try repository(old)])
        XCTAssertEqual(restored.views.map(\.filter.repo), [old, old])
        XCTAssertTrue(HomePreferences(account: "other", defaults: defaults).views.isEmpty)
    }

    func testAliasesDoNotDuplicateFavoritesOrResurrectRemovedOnes() async throws {
        let defaults = try preferences()
        let other = "another/git-desk"
        defaults.set([old, new, other], forKey: "favorites")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let app = AppStore(snapshotURL: url, authDefaults: defaults, githubLogin: nil)
        app.home.reconcileRepositories([try repository(new)])
        XCTAssertEqual(app.favorites, [new, other])
        XCTAssertEqual(defaults.stringArray(forKey: "favorites"), [old, new, other])
        app.toggleFavorite(new)
        XCTAssertEqual(defaults.stringArray(forKey: "favorites"), [other])
        app.home.reconcileRepositories([try repository(old)])
        XCTAssertEqual(app.favorites, [other])
        app.toggleFavorite(old)
        app.home.reconcileRepositories([try repository(new)])
        XCTAssertEqual(app.favorites, [new, other])
    }

    func testOldSnapshotsAndConnectionPreferenceSurviveRename() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("GitDesk/snapshots.json")
        let history = ["project": [Snapshot(day: "2026-12-15", total: 10, done: 3, late: 1)]]
        SnapshotStore.save(history, to: url)
        let data = try Data(contentsOf: url)
        let defaults = try preferences()
        for source in AuthSource.allCases {
            defaults.set(source.rawValue, forKey: "authSource")
            let app = AppStore(snapshotURL: url, authDefaults: defaults, githubLogin: nil)
            app.home.reconcileRepositories([try repository(new)])
            XCTAssertEqual(app.authSource, source)
            XCTAssertEqual(app.snapshots, history)
            XCTAssertEqual(try Data(contentsOf: url), data)
        }
        XCTAssertEqual(AppIdentity.registrationName(nil), "ACENT Git Desk")
        XCTAssertEqual(AppIdentity.registrationName("ACENT Git Desk"), "ACENT Git Desk")
        XCTAssertEqual(AppIdentity.registrationName("ACENT Project"), "ACENT Project")
        XCTAssertEqual(AppIdentity.registrationName("unexpected"), "ACENT Git Desk")
    }
}
