import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

final class SidebarOrderTests: XCTestCase {
    func testRestoreKeepsSavedOrderDropsMissingAndAppendsNew() {
        XCTAssertEqual(
            SidebarOrder.restore(saved: ["b", "gone", "a"], current: ["a", "b", "c"]),
            ["b", "a", "c"]
        )
        XCTAssertEqual(SidebarOrder.restore(saved: [], current: ["a", "b"]), ["a", "b"])
        XCTAssertEqual(SidebarOrder.restore(saved: ["a", "a", "b"], current: ["b", "a"]), ["a", "b"])
    }

    func testMovePlacesItemAtDestinationIndex() {
        XCTAssertEqual(SidebarOrder.move(["a", "b", "c"], from: 0, to: 2), ["b", "c", "a"])
        XCTAssertEqual(SidebarOrder.move(["a", "b", "c"], from: 2, to: 0), ["c", "a", "b"])
        XCTAssertEqual(SidebarOrder.move(["a", "b", "c"], from: 1, to: 1), ["a", "b", "c"])
    }

    func testVisibleReorderKeepsHiddenOrganizationSlots() {
        let global = ["a1", "b1", "a2", "b2"]
        let visible = SidebarOrder.move(["a1", "a2"], from: 0, to: 1)
        XCTAssertEqual(visible, ["a2", "a1"])
        XCTAssertEqual(
            SidebarOrder.applyVisibleOrder(global: global, visible: visible),
            ["a2", "b1", "a1", "b2"]
        )
    }

    func testClosedProjectsAreRemovedFromSavedOrder() {
        XCTAssertEqual(
            SidebarOrder.removingClosed(saved: ["open", "closed", "also"], closedIDs: ["closed"]),
            ["open", "also"]
        )
        let restored = SidebarOrder.restore(
            saved: SidebarOrder.removingClosed(saved: ["closed", "keep"], closedIDs: ["closed"]),
            current: ["keep", "new"]
        )
        XCTAssertEqual(restored, ["keep", "new"])
    }

    func testProjectOrderPersistsInUserDefaultsPerAccount() throws {
        let suite = "SidebarOrder-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        SidebarOrderStore.saveProjects(["p2", "p1"], account: "Alice", defaults: defaults)
        XCTAssertEqual(SidebarOrderStore.loadProjects(account: "alice", defaults: defaults), ["p2", "p1"])
        XCTAssertEqual(SidebarOrderStore.loadProjects(account: "bob", defaults: defaults), [])

        let relaunched = SidebarOrder.restore(
            saved: SidebarOrderStore.loadProjects(account: "Alice", defaults: defaults),
            current: ["p1", "p2", "p3"]
        )
        XCTAssertEqual(relaunched, ["p2", "p1", "p3"])
    }

    @MainActor
    func testSavedViewOrderPersistsAcrossHomePreferencesReload() throws {
        let suite = "SavedViewOrder-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let first = HomePreferences(account: "alice", defaults: defaults)
        first.save(name: "One")
        first.save(name: "Two")
        first.save(name: "Three")
        XCTAssertEqual(first.views.map(\.name), ["One", "Two", "Three"])
        first.moveView(id: first.views[2].id, onto: first.views[0].id)
        XCTAssertEqual(first.views.map(\.name), ["Three", "One", "Two"])

        let restored = HomePreferences(account: "Alice", defaults: defaults)
        XCTAssertEqual(restored.views.map(\.name), ["Three", "One", "Two"])

        restored.remove(restored.views[1].id)
        restored.save(name: "Four")
        let after = HomePreferences(account: "alice", defaults: defaults)
        XCTAssertEqual(after.views.map(\.name), ["Three", "Two", "Four"])

        let other = HomePreferences(account: "bob", defaults: defaults)
        XCTAssertTrue(other.views.isEmpty)
    }

    func testHiddenProjectsPersistInUserDefaultsPerAccount() throws {
        let suite = "SidebarHidden-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        SidebarHiddenStore.saveProjects(["p2", "p1"], account: "Alice", defaults: defaults)
        XCTAssertEqual(SidebarHiddenStore.loadProjects(account: "alice", defaults: defaults), ["p2", "p1"])
        XCTAssertEqual(SidebarHiddenStore.loadProjects(account: "bob", defaults: defaults), [])

        SidebarHiddenStore.saveProjects(["p1"], account: "Alice", defaults: defaults)
        XCTAssertEqual(SidebarHiddenStore.loadProjects(account: "Alice", defaults: defaults), ["p1"])
    }
}
