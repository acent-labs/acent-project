import XCTest
@testable import GitDesk

final class UpdatePolicyTests: XCTestCase {
    private let feed = "https://github.com/acent-labs/git-desk/releases/latest/download/appcast.xml"
    private let archive = "https://github.com/acent-labs/git-desk/releases/download/v0.5.10/Git-Desk-0.5.10-macOS.zip"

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
        XCTAssertNil(UpdatePolicy(feed: feed.replacingOccurrences(of: "/git-desk/", with: "/git-desk-releases/")))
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

    func testBuildNumbersAreCanonicalAndStrictlyIncreasing() throws {
        let policy = try XCTUnwrap(UpdatePolicy(feed: feed))
        XCTAssertEqual(UpdatePolicy.releaseBuild(tag: "v0.5.9", previous: 8), 9)
        XCTAssertEqual(UpdatePolicy.releaseBuild(tag: "v0.5.10", previous: 9), 10)
        for tag in ["v0.5.8", "v0.5.9", "v0.5.010", "0.5.10", "v0.5.10-rc", "v0.6.10", "v0.5.+10", "v0.5.999999999999999999999"] {
            XCTAssertNil(UpdatePolicy.releaseBuild(tag: tag, previous: 9))
        }
        XCTAssertNil(UpdatePolicy.releaseBuild(tag: "v0.5.8", previous: 0))
        XCTAssertNil(UpdatePolicy.releaseBuild(tag: "v0.5.10000", previous: 9999))
        for n in [9, 10, 11] {
            XCTAssertFalse(policy.accepts(current: n, build: "9", version: "0.5.9", archiveURL: policy.archive(9), length: 20))
        }
        XCTAssertFalse(policy.accepts(current: 9, build: "10", version: "0.5.11", archiveURL: archive, length: 100))
        XCTAssertFalse(policy.accepts(current: 9, build: "10", version: "0.5.10", archiveURL: archive, length: 0))
    }

    func testRejectsInconsistentOrWeakenedConfiguration() throws {
        let info: [String: Any] = [
            "CFBundleIdentifier": "app.git-desk.mac", "CFBundleVersion": "9", "CFBundleShortVersionString": "0.5.9",
            "SUFeedURL": feed, "SURequireSignedFeed": true, "SURequireFeedBundleIdentifier": true,
            "SUVerifyUpdateBeforeExtraction": true, "SUAllowsAutomaticUpdates": false, "SUAutomaticallyUpdate": false
        ]
        let config = try XCTUnwrap(UpdatePolicy.configuration(info))
        XCTAssertEqual(config.build, 9)
        XCTAssertEqual(config.policy.archive(10), archive)
        for (key, value) in info {
            var changed = info
            changed[key] = nil
            XCTAssertNil(UpdatePolicy.configuration(changed))
            if let flag = value as? Bool { changed[key] = !flag } else { changed[key] = "unexpected" }
            XCTAssertNil(UpdatePolicy.configuration(changed))
        }
    }
}
