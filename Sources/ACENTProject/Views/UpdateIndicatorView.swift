import ACENTProjectCore
import SwiftUI

#if ACENT_PROJECT_UPDATER
/// 사이드바 하단의 업데이트 표시. 새 버전이 있을 때만 보이고, 누르면 Sparkle 설치 흐름을 연다.
struct UpdateIndicatorButton: View {
    @Environment(\.deskFonts) private var fonts
    @EnvironmentObject private var updates: ACENTProjectUpdater
    @State private var hovering = false

    var body: some View {
        let indicator = updates.indicator
        if indicator.isVisible {
            Button(action: updates.install) {
                HStack(spacing: 8) {
                    if indicator.isBusy {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: fonts.px(13), weight: .semibold))
                    }
                    Text(indicator.title)
                        .font(fonts.caption.weight(.semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Theme.fgOnAccent)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: Radius.md)
                        .fill(hovering ? Theme.interactiveFillHover : Theme.interactiveFill)
                )
                .contentShape(RoundedRectangle(cornerRadius: Radius.md))
            }
            .buttonStyle(.plain)
            .disabled(!indicator.canActivate)
            .help(indicator.help)
            .accessibilityLabel(indicator.title)
            .accessibilityHint(indicator.help)
            .onHover { hovering = $0 }
            .animation(Motion.fast, value: hovering)
            .padding(.bottom, Space.sm)
        }
    }
}
#endif
