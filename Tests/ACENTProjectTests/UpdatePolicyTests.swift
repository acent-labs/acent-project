import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

final class UpdatePolicyTests: XCTestCase {
    private let feed = "https://github.com/acent-labs/git-desk/releases/latest/download/appcast.xml"
    private let archive = "https://github.com/acent-labs/git-desk/releases/download/v0.5.10/Git-Desk-0.5.10-macOS.zip"

    func testProductNameAndPersistentIdentifiers() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("Resources/Info.plist"))
        let info = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        XCTAssertEqual(AppIdentity.name, "ACENT Project")
        XCTAssertEqual(info["CFBundleName"] as? String, AppIdentity.name)
        XCTAssertEqual(info["CFBundleDisplayName"] as? String, AppIdentity.name)
        let registration = try XCTUnwrap(info["ACENTProjectGitHubAppName"] as? String)
        XCTAssertEqual(AppIdentity.registrationName(registration), AppIdentity.name)
        XCTAssertEqual(info["CFBundleExecutable"] as? String, AppIdentity.executable)
        XCTAssertEqual(info["CFBundleIdentifier"] as? String, "app.git-desk.mac")
        XCTAssertEqual(Auth.service, "app.git-desk.mac")
        XCTAssertEqual(Auth.account, "github-token")
        XCTAssertTrue(SnapshotStore.url.path.hasSuffix("/GitDesk/snapshots.json"))
        XCTAssertTrue(WorkspaceCacheStore.directory.path.hasSuffix("/GitDesk/cache"))
        XCTAssertNotNil(GitHubDeviceFlow.configured(info["GitDeskGitHubClientID"] as? String))
    }

    func testRenamedBundleKeepsInstalledUpdatersArchiveContract() throws {
        let policy = try XCTUnwrap(UpdatePolicy(feed: feed))
        let url = "https://github.com/acent-labs/git-desk/releases/download/v0.5.11/Git-Desk-0.5.11-macOS.zip"
        let manual = url.replacingOccurrences(of: "Git-Desk-", with: "ACENT-Project-")
        XCTAssertEqual(policy.archive("0.5.11"), url)
        XCTAssertTrue(policy.accepts(current: 10, build: "11", version: "0.5.11", archiveURL: url, length: 42))
        XCTAssertFalse(policy.accepts(current: 10, build: "11", version: "0.5.11", archiveURL: manual, length: 42))
    }

    func testCanonicalGitHubReleaseOnly() throws {
        let policy = try XCTUnwrap(UpdatePolicy(feed: feed))
        XCTAssertEqual(policy.repository, "acent-labs/git-desk")
        XCTAssertTrue(policy.accepts(current: 9, build: "10", version: "0.5.10", archiveURL: archive, length: 100))
        for altered in [archive.replacingOccurrences(of: "https:", with: "http:"),
                        archive.replacingOccurrences(of: "github.com", with: "github.com.example.org"),
                        archive.replacingOccurrences(of: "acent-labs/", with: "other/"),
                        archive.replacingOccurrences(of: "v0.5.10/", with: "v0.5.9/"),
                        archive.replacingOccurrences(of: "macOS.zip", with: "macOS.pkg"),
                        archive + "?download=1", archive + "#extra"] {
            XCTAssertFalse(policy.accepts(current: 9, build: "10", version: "0.5.10", archiveURL: altered, length: 100))
        }
    }

    func testRejectsUntrustedFeedsAndPathInjection() {
        XCTAssertNil(UpdatePolicy(repository: "acent-labs/other"))
        XCTAssertNil(UpdatePolicy(repository: "other/git-desk"))
        XCTAssertNil(UpdatePolicy(feed: feed.replacingOccurrences(of: "/git-desk/", with: "/acent-project-releases/")))
        for origin in ["http://github.com", "https://user@github.com", "https://github.com:8443",
                       "https://github.com.example.org", "file://github.com", "https://github.com@evil.test"] {
            XCTAssertNil(UpdatePolicy(feed: feed.replacingOccurrences(of: "https://github.com", with: origin)))
        }
        for repo in ["", "a", "a/", "/b", "a/..", "a/.", "a/b/c", "a/%2e%2e", "a/b?x", "a/b#c",
                     "a/b\n", "a/b c", "a/b\\c", "-a/b", "a/b;id", "a.b/c"] {
            XCTAssertNil(UpdatePolicy(repository: repo))
        }
        XCTAssertNil(UpdatePolicy(feed: feed + "?auth=1"))
    }

    func testOnlyTheTwoExactSignedReleaseRoutesAreAllowedDuringTransition() throws {
        let newFeed = "https://github.com/acent-labs/acent-project/releases/latest/download/appcast.xml"
        let newZip = "https://github.com/acent-labs/acent-project/releases/download/v0.5.10/ACENT-Project-0.5.10-macOS.zip"
        let renamed = try XCTUnwrap(UpdatePolicy(repository: "acent-labs/acent-project"))
        XCTAssertEqual(renamed.feed, newFeed)
        XCTAssertEqual(renamed.archive("0.5.10"), newZip)
        for (source, target, alternate) in [(feed, archive, newZip), (newFeed, newZip, archive)] {
            let locked = try XCTUnwrap(UpdatePolicy(feed: source))
            XCTAssertTrue(locked.acceptsSignedUpdate(current: 9, build: "10", version: "0.5.10", archiveURL: target, length: 1))
            XCTAssertFalse(locked.acceptsSignedUpdate(current: 9, build: "10", version: "0.5.10", archiveURL: alternate, length: 1))
            let bridge = try XCTUnwrap(UpdatePolicy(feed: source, supportsRename: true))
            XCTAssertTrue(bridge.acceptsSignedUpdate(current: 9, build: "10", version: "0.5.10", archiveURL: alternate, length: 1))
            XCTAssertFalse(bridge.accepts(current: 9, build: "10", version: "0.5.10", archiveURL: alternate, length: 1))
            XCTAssertFalse(bridge.acceptsSignedUpdate(current: 10, build: "10", version: "0.5.10", archiveURL: alternate, length: 1))
            XCTAssertFalse(bridge.acceptsSignedUpdate(current: 9, build: "10", version: "0.5.10", archiveURL: target, length: 0))
            for bad in [archive.replacingOccurrences(of: "Git-Desk-", with: "ACENT-Project-"),
                        newZip.replacingOccurrences(of: "ACENT-Project-", with: "Git-Desk-"),
                        newZip.replacingOccurrences(of: "github.com", with: "github.com.example.org"),
                        newZip + "?token=x", newZip + "#x", newZip.replacingOccurrences(of: "https:", with: "http:")] {
                XCTAssertFalse(bridge.acceptsSignedUpdate(current: 9, build: "10", version: "0.5.10", archiveURL: bad, length: 1))
            }
        }
        XCTAssertNil(UpdatePolicy(repository: "another/acent-project"))
        XCTAssertNil(UpdatePolicy(feed: newFeed + "?test"))
        XCTAssertNil(UpdatePolicy(feed: newFeed.replacingOccurrences(of: "github.com", with: "github.com@other.example")))
    }

    func testBuildNumbersAreCanonicalAndStrictlyIncreasing() throws {
        let policy = try XCTUnwrap(UpdatePolicy(feed: feed))
        XCTAssertEqual(UpdatePolicy.release(tag: "v0.5.9", previous: 8)?.build, 9)
        XCTAssertEqual(UpdatePolicy.release(tag: "v0.5.10", previous: 9)?.version, "0.5.10")
        XCTAssertEqual(UpdatePolicy.release(tag: "v0.6.80", previous: 79)?.version, "0.6.80")
        XCTAssertEqual(UpdatePolicy.release(tag: "v0.12.120", previous: 80)?.build, 120)
        for tag in ["v0.5.8", "v0.5.9", "v0.5.010", "0.5.10", "v0.5.10-rc", "v0.4.10", "v0.05.10", "v1.5.10",
                    "v0.5.+10", "v0.5.999999999999999999999", "v0.5", "v0.5.10.1", "v0..10"] {
            XCTAssertNil(UpdatePolicy.release(tag: tag, previous: 9), tag)
        }
        XCTAssertNil(UpdatePolicy.release(tag: "v0.5.8", previous: 0))
        XCTAssertNil(UpdatePolicy.release(tag: "v0.5.10000", previous: 9999))
        for n in [9, 10, 11] {
            XCTAssertFalse(policy.accepts(current: n, build: "9", version: "0.5.9", archiveURL: policy.archive("0.5.9"), length: 20))
        }
        XCTAssertFalse(policy.accepts(current: 9, build: "10", version: "0.5.11", archiveURL: archive, length: 100))
        XCTAssertFalse(policy.accepts(current: 9, build: "10", version: "0.5.10", archiveURL: archive, length: 0))
    }

    func testNewMinorVersionReachesInstalledBuildsWithThisPolicy() throws {
        let policy = try XCTUnwrap(UpdatePolicy(repository: UpdatePolicy.renamedRepository))
        let next = "https://github.com/acent-labs/acent-project/releases/download/v0.6.80/ACENT-Project-0.6.80-macOS.zip"
        XCTAssertEqual(policy.archive("0.6.80"), next)
        XCTAssertTrue(policy.accepts(current: 79, build: "80", version: "0.6.80", archiveURL: next, length: 1))
        XCTAssertTrue(policy.accepts(current: 11, build: "79", version: "0.5.79", archiveURL: policy.archive("0.5.79"), length: 1))
        XCTAssertFalse(policy.accepts(current: 79, build: "80", version: "0.6.81", archiveURL: next, length: 1))
        XCTAssertFalse(policy.accepts(current: 79, build: "80", version: "0.7.80", archiveURL: next, length: 1))
        for version in ["0.4.80", "0.06.80", "1.6.80", "0.6.080", "0.6"] {
            XCTAssertFalse(policy.accepts(current: 79, build: "80", version: version,
                                          archiveURL: policy.archive(version), length: 1), version)
        }
    }

    func testRejectsInconsistentOrWeakenedConfiguration() throws {
        let info: [String: Any] = [
            "CFBundleIdentifier": "app.git-desk.mac", "CFBundleVersion": "9", "CFBundleShortVersionString": "0.5.9",
            "SUFeedURL": feed, "SURequireSignedFeed": true, "SURequireFeedBundleIdentifier": true,
            "SUVerifyUpdateBeforeExtraction": true, "SUAllowsAutomaticUpdates": false, "SUAutomaticallyUpdate": false
        ]
        let config = try XCTUnwrap(UpdatePolicy.configuration(info))
        XCTAssertEqual(config.build, 9)
        XCTAssertEqual(config.policy.archive("0.5.10"), archive)
        XCTAssertEqual(config.policy.allowedUpdateRepositories, [UpdatePolicy.legacyRepository])
        var bridge = info
        bridge["ACENTProjectRepositoryTransition"] = true
        XCTAssertEqual(UpdatePolicy.configuration(bridge)?.policy.allowedUpdateRepositories, UpdatePolicy.repositories)
        bridge["SURequireSignedFeed"] = false
        XCTAssertNil(UpdatePolicy.configuration(bridge))
        for (key, value) in info {
            var changed = info
            changed[key] = nil
            XCTAssertNil(UpdatePolicy.configuration(changed))
            if let flag = value as? Bool { changed[key] = !flag } else { changed[key] = "unexpected" }
            XCTAssertNil(UpdatePolicy.configuration(changed))
        }
    }

    func testBuildCommitShowsShortHashOnlyForFullCommitIDs() {
        XCTAssertEqual(AppVersion.shortCommit("f7b8116ca2be08a0bab52fb216803fb1506d3d63"), "f7b8116")
        XCTAssertNil(AppVersion.shortCommit(nil))
        XCTAssertNil(AppVersion.shortCommit("f7b81"))
        XCTAssertNil(AppVersion.shortCommit("not-a-commit-id"))
    }
}
