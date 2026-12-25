import ACENTProjectCore
import AppKit
import SwiftUI

/// 경계를 마우스로 끌어 너비를 바꾸는 핸들. 끝낼 때 UserDefaults에 저장해 다시 열어도 유지한다.
/// 잡는 영역은 보이는 선보다 넓고, 호버하면 좌우 크기 조절 커서가 나온다.
struct ResizeHandle: View {
    @Binding var value: CGFloat
    let range: ClosedRange<CGFloat>
    let key: String
    @State private var start: CGFloat?

    var body: some View {
        Rectangle()
            .fill(Theme.border)
            .frame(width: 1, height: .infinity)
            .contentShape(Rectangle().inset(by: -4))
            .gesture(DragGesture()
                .onChanged { drag in
                    if start == nil { start = value }
                    value = min(max((start ?? value) + drag.translation.width, range.lowerBound), range.upperBound)
                }
                .onEnded { _ in
                    UserDefaults.standard.set(value, forKey: key)
                    start = nil
                })
            .onHover { inside in
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
    }
}

/// PR 상세 시트처럼 너비와 높이를 함께 바꾸는 모서리 핸들.
struct ResizeCornerHandle: View {
    @Binding var size: CGSize
    let range: (width: ClosedRange<CGFloat>, height: ClosedRange<CGFloat>)
    let key: String
    @State private var start: CGSize?

    var body: some View {
        Rectangle()
            .fill(Color.clear)
            .frame(width: 18, height: 18)
            .contentShape(Rectangle())
            .gesture(DragGesture()
                .onChanged { drag in
                    if start == nil { start = size }
                    let origin = start ?? size
                    size = CGSize(
                        width: min(max(origin.width + drag.translation.width, range.width.lowerBound), range.width.upperBound),
                        height: min(max(origin.height + drag.translation.height, range.height.lowerBound), range.height.upperBound))
                }
                .onEnded { _ in
                    UserDefaults.standard.set([size.width, size.height], forKey: key)
                    start = nil
                })
            .onHover { inside in
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
    }
}