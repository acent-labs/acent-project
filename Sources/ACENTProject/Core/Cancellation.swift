import Foundation

package extension Error {
    /// 새로고침, 조직·화면 전환, 연결 교체로 요청이 끊긴 경우.
    /// `CancellationError`, `URLError.cancelled`(`NSURLErrorCancelled`)를 포함한다.
    package var isCancellation: Bool {
        if self is CancellationError { return true }
        if let url = self as? URLError, url.code == .cancelled { return true }
        let ns = self as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return true }
        if ns.domain == NSCocoaErrorDomain && ns.code == NSUserCancelledError { return true }
        return false
    }
}

package enum LoadCancellation {
    /// 정상 취소는 사용자 오류·부분 실패 배너에 넣지 않는다.
    package static func shouldIgnore(_ error: Error) -> Bool {
        error.isCancellation || Task.isCancelled
    }
}
