#if ACENT_PROJECT_UPDATER
import Sparkle
import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

@MainActor
final class SparkleIntegrationTests: XCTestCase {
    func testFrameworkAndDelegateAreConnected() async throws {
        let framework = Bundle(for: SPUUpdater.self)
        XCTAssertEqual(framework.bundleIdentifier, "org.sparkle-project.Sparkle")
        XCTAssertEqual(framework.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String, "2.11.0")
        let delegate = ACENTProjectUpdater()
        let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: delegate, userDriverDelegate: delegate)
        XCTAssertTrue(delegate.responds(to: #selector(SPUUpdaterDelegate.feedURLString(for:))))
        XCTAssertTrue(delegate.responds(to: #selector(SPUUpdaterDelegate.updater(_:shouldProceedWithUpdate:updateCheck:))))
        XCTAssertTrue(delegate.responds(to: #selector(SPUUpdaterDelegate.updater(_:didFindValidUpdate:))))
        XCTAssertTrue(delegate.responds(to: #selector(SPUUpdaterDelegate.updaterDidNotFindUpdate(_:))))
        XCTAssertTrue(delegate.supportsGentleScheduledUpdateReminders)
        XCTAssertTrue(delegate.responds(to: #selector(SPUStandardUserDriverDelegate.standardUserDriverShouldHandleShowingScheduledUpdate(_:andInImmediateFocus:))))
        XCTAssertTrue(delegate.responds(to: #selector(SPUStandardUserDriverDelegate.standardUserDriverWillHandleShowingUpdate(_:forUpdate:state:))))
        XCTAssertNil(delegate.feedURLString(for: controller.updater))
        XCTAssertFalse(delegate.indicator.isVisible)
    }

    func testUnconfiguredBuildNeverStartsUpdateChecks() async {
        let updater = ACENTProjectUpdater()
        updater.start()
        updater.check()
        updater.install()
        XCTAssertFalse(updater.canCheck)
        XCTAssertFalse(updater.indicator.isVisible)
    }
}
#endif
