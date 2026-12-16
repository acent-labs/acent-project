#if ACENT_PROJECT_UPDATER
import Combine
import Sparkle
import SwiftUI

@MainActor
final class ACENTProjectUpdater: NSObject, ObservableObject, SPUUpdaterDelegate {
    @Published private(set) var canCheck = false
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
              delegate.responds(to: #selector(SPUUpdaterDelegate.feedURLString(for:)))
        else { exit(1) }
        delegate.start()
        guard delegate.controller == nil, !delegate.canCheck else { exit(2) }
        let offline = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: delegate, userDriverDelegate: nil)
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
        let updater = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)
        controller = updater
        updater.updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
        updater.startUpdater()
    }

    func check() {
        guard canCheck else { return }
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
                NSLocalizedDescriptionKey: "업데이트 버전이나 다운로드 주소를 확인할 수 없어 중단했습니다."
            ])
        }
    }
}
#endif
