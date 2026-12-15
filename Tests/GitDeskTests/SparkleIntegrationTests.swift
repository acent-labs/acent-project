#if GIT_DESK_UPDATER
import Sparkle
import XCTest
@testable import GitDesk

@MainActor
final class SparkleIntegrationTests: XCTestCase {
    func testFrameworkAndDelegateAreConnected() async throws {
        let framework = Bundle(for: SPUUpdater.self)
        XCTAssertEqual(framework.bundleIdentifier, "org.sparkle-project.Sparkle")
        XCTAssertEqual(framework.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String, "2.11.0")
        let delegate = GitDeskUpdater()
        let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: delegate, userDriverDelegate: nil)
        XCTAssertTrue(delegate.responds(to: #selector(SPUUpdaterDelegate.feedURLString(for:))))
        XCTAssertTrue(delegate.responds(to: #selector(SPUUpdaterDelegate.updater(_:shouldProceedWithUpdate:updateCheck:))))
        XCTAssertNil(delegate.feedURLString(for: controller.updater))
    }

    func testUnconfiguredBuildNeverStartsUpdateChecks() async {
        let updater = GitDeskUpdater()
        updater.start()
        updater.check()
        XCTAssertFalse(updater.canCheck)
    }
}
#endif
