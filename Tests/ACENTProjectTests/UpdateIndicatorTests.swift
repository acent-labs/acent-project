import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

final class UpdateIndicatorTests: XCTestCase {
    func testStartsHiddenUntilANewerVersionIsFound() {
        var indicator = UpdateIndicator()
        XCTAssertEqual(indicator.phase, .hidden)
        XCTAssertFalse(indicator.isVisible)
        XCTAssertFalse(indicator.canActivate)
        XCTAssertEqual(indicator.title, "")

        indicator.found("0.6.108")
        XCTAssertEqual(indicator.phase, .available(version: "0.6.108"))
        XCTAssertTrue(indicator.isVisible)
        XCTAssertTrue(indicator.canActivate)
        XCTAssertEqual(indicator.version, "0.6.108")
        XCTAssertEqual(indicator.title, "업데이트 0.6.108")
        XCTAssertEqual(indicator.help, "새 버전 0.6.108을 설치합니다")
    }

    func testBlankVersionStaysHidden() {
        var indicator = UpdateIndicator()
        indicator.found("   ")
        XCTAssertEqual(indicator.phase, .hidden)
        XCTAssertFalse(indicator.isVisible)
    }

    func testCheckingOfflineAndErrorsStayHiddenWhenNothingWasFound() {
        var indicator = UpdateIndicator()
        indicator.checkFailed()
        XCTAssertEqual(indicator.phase, .hidden)
        XCTAssertFalse(indicator.isVisible)

        indicator.notFound()
        XCTAssertEqual(indicator.phase, .hidden)
        XCTAssertFalse(indicator.isVisible)
    }

    func testNoUpdateHidesAPreviouslyAvailableIndicator() {
        var indicator = UpdateIndicator()
        indicator.found("0.6.108")
        indicator.notFound()
        XCTAssertEqual(indicator.phase, .hidden)
        XCTAssertFalse(indicator.isVisible)
    }

    func testFailedCheckKeepsAnAlreadyFoundUpdateVisible() {
        var indicator = UpdateIndicator()
        indicator.found("0.6.108")
        indicator.checkFailed()
        XCTAssertEqual(indicator.phase, .available(version: "0.6.108"))
        XCTAssertTrue(indicator.isVisible)
    }

    func testInstallProgressShowsDownloadAndInstallThenRestoresOnFailure() {
        var indicator = UpdateIndicator()
        indicator.found("0.6.108")
        indicator.beginDownload()
        XCTAssertEqual(indicator.phase, .downloading(version: "0.6.108"))
        XCTAssertTrue(indicator.isVisible)
        XCTAssertTrue(indicator.isBusy)
        XCTAssertEqual(indicator.title, "내려받는 중")
        XCTAssertEqual(indicator.help, "새 버전 0.6.108을 내려받는 중입니다")

        indicator.beginInstall()
        XCTAssertEqual(indicator.phase, .installing(version: "0.6.108"))
        XCTAssertEqual(indicator.title, "설치하는 중")
        XCTAssertEqual(indicator.help, "새 버전 0.6.108을 설치하는 중입니다")

        indicator.checkFailed()
        XCTAssertEqual(indicator.phase, .available(version: "0.6.108"))
        XCTAssertFalse(indicator.isBusy)
        XCTAssertEqual(indicator.title, "업데이트 0.6.108")
    }

    func testDismissRestoresTheIndicatorAndSkipHidesIt() {
        var indicator = UpdateIndicator()
        indicator.found("0.6.108")
        indicator.beginDownload()
        indicator.userDismissed()
        XCTAssertEqual(indicator.phase, .available(version: "0.6.108"))
        XCTAssertTrue(indicator.isVisible)

        indicator.userSkipped()
        XCTAssertEqual(indicator.phase, .hidden)
        XCTAssertFalse(indicator.isVisible)
    }

    func testProgressWithoutAFoundVersionStaysHidden() {
        var indicator = UpdateIndicator()
        indicator.beginDownload()
        indicator.beginInstall()
        indicator.userDismissed()
        XCTAssertEqual(indicator.phase, .hidden)
        XCTAssertFalse(indicator.isVisible)
    }
}
