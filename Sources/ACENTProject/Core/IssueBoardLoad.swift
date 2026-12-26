import Foundation

/// 모바일 이슈 보드가 한 번에 읽는 양과, 덜 읽은 개수를 보여 주는 규칙.
package enum IssueBoardLoad {
    /// GitHub 이슈 목록 한 페이지 크기. 첫 조회는 이 한 페이지만 읽는다.
    package static let pageSize = 100

    /// 덜 읽은 목록은 현재 개수를 전체처럼 보이지 않게 `12+`로 적는다.
    package static func countLabel(_ count: Int, complete: Bool) -> String {
        complete ? "\(count)" : "\(count)+"
    }

    package static func isComplete(more: Bool) -> Bool { !more }
}
