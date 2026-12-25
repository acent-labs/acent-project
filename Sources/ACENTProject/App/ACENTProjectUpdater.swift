import ACENTProjectCore
#if ACENT_PROJECT_UPDATER
import Combine
import Sparkle
import SwiftUI

@MainActor
final class ACENTProjectUpdater: NSObject, ObservableObject, SPUUpdaterDelegate, @preconcurrency SPUStandardUserDriverDelegate {
    @Published private(set) var canCheck = false
    @Published private(set) var indicator = UpdateIndicator()
    private var controller: SPUStandardUpdaterController?
    private var configuration: (policy: UpdatePolicy, build: Int)?

    #if ACENT_PROJECT_SPARKLE_TEST
    static func verifyTestBundle() -> Never {
        let host = Bundle.main
        let framework = Bundle(for: SPUUpdater.self)
        let delegate = ACENTProjectUpdater()
        guard host.bundleIdentifier == "app.git-desk.mac.sparkle-test",
              host.object(forInfoDictionaryKey: "SUFeedURL") == nil,
              host.object(forInfoDictionaryKey: "SUPublicEDKey") == nil,
              framework.bundleIdentifier == "org.sparkle-project.Sparkle",
              framework.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == "2.11.0",
              framework.bundleURL.resolvingSymlinksInPath().path ==
                  host.privateFrameworksURL?.appendingPathComponent("Sparkle.framework").resolvingSymlinksInPath().path,
              delegate.responds(to: #selector(SPUUpdaterDelegate.updater(_:shouldProceedWithUpdate:updateCheck:))),
              delegate.responds(to: #selector(SPUUpdaterDelegate.feedURLString(for:))),
              delegate.supportsGentleScheduledUpdateReminders,
              delegate.responds(to: #selector(SPUStandardUserDriverDelegate.standardUserDriverShouldHandleShowingScheduledUpdate(_:andInImmediateFocus:))),
              delegate.responds(to: #selector(SPUStandardUserDriverDelegate.standardUserDriverWillHandleShowingUpdate(_:forUpdate:state:)))
        else { exit(1) }
        delegate.start()
        guard delegate.controller == nil, !delegate.canCheck, !delegate.indicator.isVisible else { exit(2) }
        let offline = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: delegate, userDriverDelegate: delegate)
        guard delegate.feedURLString(for: offline.updater) == nil else { exit(3) }
        print("\(AppIdentity.name) · embedded Sparkle 2.11.0 · offline controller OK · update checks disabled")
        exit(0)
    }
    #endif

    func start() {
        guard controller == nil, let info = Bundle.main.infoDictionary,
              let config = UpdatePolicy.configuration(info),
              let encoded = info["SUPublicEDKey"] as? String,
              let bytes = Data(base64Encoded: encoded), bytes.count == 32, bytes.contains(where: { $0 != 0 })
        else { return }
        configuration = config
        let updater = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
        controller = updater
        updater.updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
        updater.startUpdater()
    }

    func check() {
        guard canCheck else { return }
        controller?.checkForUpdates(nil)
    }

    /// 사이드바 표시를 누르면 기존 Sparkle 확인·설치 흐름을 바로 연다.
    func install() {
        guard indicator.canActivate else { return }
        controller?.checkForUpdates(nil)
    }

    func feedURLString(for updater: SPUUpdater) -> String? {
        configuration?.policy.feed
    }

    func updater(_ updater: SPUUpdater, shouldProceedWithUpdate item: SUAppcastItem,
                 updateCheck: SPUUpdateCheck) throws {
        guard let config = configuration, !item.isInformationOnlyUpdate, item.infoURL == nil,
              let url = item.fileURL, config.policy.acceptsSignedUpdate(current: config.build, build: item.versionString,
                  version: item.displayVersionString, archiveURL: url.absoluteString, length: item.contentLength)
        else {
            throw NSError(domain: UpdatePolicy.bundleID, code: 1, userInfo: [
                NSLocalizedDescriptionKey: L10n.t("업데이트 버전이나 다운로드 주소를 확인할 수 없어 중단했습니다.")
            ])
        }
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        indicator.found(item.displayVersionString)
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
        indicator.notFound()
    }

    func updater(_ updater: SPUUpdater, willDownloadUpdate item: SUAppcastItem, with request: NSMutableURLRequest) {
        indicator.found(item.displayVersionString)
        indicator.beginDownload()
    }

    func updater(_ updater: SPUUpdater, failedToDownloadUpdate item: SUAppcastItem, error: Error) {
        indicator.found(item.displayVersionString)
        indicator.restoreAvailable()
    }

    func userDidCancelDownload(_ updater: SPUUpdater) {
        indicator.restoreAvailable()
    }

    func updater(_ updater: SPUUpdater, willInstallUpdate item: SUAppcastItem) {
        indicator.found(item.displayVersionString)
        indicator.beginInstall()
    }

    func updater(_ updater: SPUUpdater, userDidMake choice: SPUUserUpdateChoice, forUpdate updateItem: SUAppcastItem,
                 state: SPUUserUpdateState) {
        switch choice {
        case .install:
            indicator.found(updateItem.displayVersionString)
            indicator.beginDownload()
        case .dismiss:
            indicator.found(updateItem.displayVersionString)
            indicator.userDismissed()
        case .skip:
            indicator.userSkipped()
        @unknown default:
            indicator.userDismissed()
        }
    }

    func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        let code = (error as NSError).code
        if code == Int(SUError.noUpdateError.rawValue) {
            indicator.notFound()
        } else if code == Int(SUError.installationCanceledError.rawValue) {
            indicator.userDismissed()
        } else {
            indicator.checkFailed()
        }
    }

    var supportsGentleScheduledUpdateReminders: Bool { true }

    /// 예약 확인은 대화상자를 띄우지 않고 사이드바 표시만 켠다. 실행 직후 알림이 작업을 가리지 않게 한다.
    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem,
                                                              andInImmediateFocus immediateFocus: Bool) -> Bool {
        false
    }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem,
                                                   state: SPUUserUpdateState) {
        indicator.found(update.displayVersionString)
    }

    func standardUserDriverWillFinishUpdateSession() {
        if indicator.isBusy { indicator.restoreAvailable() }
    }
}
#endif
