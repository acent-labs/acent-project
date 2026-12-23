import Foundation

/// 화면 안 업데이트 표시 (#109). Sparkle 없이도 상태 전이와 노출 여부를 검사할 수 있다.
struct UpdateIndicator: Equatable {
    enum Phase: Equatable {
        case hidden
        case available(version: String)
        case downloading(version: String)
        case installing(version: String)
    }

    private(set) var phase: Phase = .hidden

    var version: String? {
        switch phase {
        case .hidden: return nil
        case let .available(version), let .downloading(version), let .installing(version):
            return version
        }
    }

    var isVisible: Bool { version != nil }

    var isBusy: Bool {
        switch phase {
        case .downloading, .installing: return true
        case .hidden, .available: return false
        }
    }

    var canActivate: Bool { isVisible }

    var title: String {
        switch phase {
        case .hidden: return ""
        case let .available(version): return L10n.updateTitle(version)
        case .downloading: return L10n.t("내려받는 중")
        case .installing: return L10n.t("설치하는 중")
        }
    }

    var help: String {
        guard let version else { return "" }
        switch phase {
        case .hidden: return ""
        case .available: return L10n.installVersion(version)
        case .downloading: return L10n.downloadingVersion(version)
        case .installing: return L10n.installingVersion(version)
        }
    }

    mutating func found(_ version: String) {
        let trimmed = version.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            hide()
            return
        }
        switch phase {
        case .downloading:
            phase = .downloading(version: trimmed)
        case .installing:
            phase = .installing(version: trimmed)
        case .hidden, .available:
            phase = .available(version: trimmed)
        }
    }

    mutating func hide() {
        phase = .hidden
    }

    mutating func beginDownload() {
        guard let version else { return }
        phase = .downloading(version: version)
    }

    mutating func beginInstall() {
        guard let version else { return }
        phase = .installing(version: version)
    }

    mutating func restoreAvailable() {
        guard let version else {
            hide()
            return
        }
        phase = .available(version: version)
    }

    /// 확인 실패·오프라인. 이미 확인된 새 버전은 남겨 두고, 진행 중이던 설치만 다시 누를 수 있게 되돌린다.
    mutating func checkFailed() {
        if isBusy { restoreAvailable() }
    }

    mutating func notFound() {
        hide()
    }

    mutating func userDismissed() {
        restoreAvailable()
    }

    mutating func userSkipped() {
        hide()
    }
}
