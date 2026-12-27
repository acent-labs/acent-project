import XCTest
@testable import ACENTProjectCore

final class ClaudeTrustPromptTests: XCTestCase {
    private let down = ClaudeTrustPrompt.Step.press([0x1B, 0x5B, 0x42])
    private let enter = ClaudeTrustPrompt.Step.press([0x0D])

    private let painted = "\r\r\n\u{1B}[93m" + String(repeating: "─", count: 240) + "\u{1B}[m\r\r\n"
        + " \u{1B}[93;1mTrust this folder?\u{1B}[m\r\r\n\r\n"
        + " \u{1B}[1m/tmp/claude-repos/june/acent-labs/acent-project\u{1B}[m\r\r\n\r\n"
        + " Files here can run code without asking. \u{1B}]8;id=tq3bj3;https://code.claude.com/docs/en/permissions\u{07}"
        + "\u{1B}[37;2mLearn more: https://code.claude.com/docs/en/permissions\u{1B}]8;;\u{07}\u{1B}[m\r\r\n\r\n"
        + " \u{1B}[94m❯ \u{1B}[4GNo, exit\u{1B}[m\r\r\n   Yes, I trust this folder\r\r\n\r\n"
        + " \u{1B}[37;2menter to confirm · \u{1B}[21Gesc to cancel\u{1B}[m\r\r\n\u{1B}[2G\u{1B}[4A"
        + "\u{1B}[>0q\u{1B}[?u\u{1B}]7501;?\u{07}\u{1B}[c"
    private let movedToYes = "\u{1B}[4B\r\u{1B}[4A   No, exit\r\r\n \u{1B}[94m❯ \u{1B}[4GYes, I trust this folder\u{1B}[m\u{1B}[2G"
    private let resetToNo = "\u{1B}[3B\r\u{1B}[4A \u{1B}[94m❯ \u{1B}[4GNo, exit\r\r\n   \u{1B}[mYes, I trust this folder\u{1B}[2G\u{1B}[A"
    private let accepted = "\u{1B}[>4m\u{1B}[<u\u{1B}[?1004l\u{1B}[?2031l\u{1B}[?2004l\u{1B}[3B\r\u{1B}[K\u{1B}[12A\u{1B}[K"
        + String(repeating: "\r\r\n\u{1B}[K", count: 11) + "\u{1B}[11A"

    func testAnswerWaitsForThePromptAndRepeatsWhenTheSelectionResets() {
        var player = Player()
        XCTAssertEqual(player.step(at: 0, painted), .wait)
        XCTAssertEqual(player.step(at: 0.4), .wait)
        XCTAssertEqual(player.step(at: 0.7), down)
        XCTAssertEqual(player.step(at: 0.8, movedToYes), .wait)
        XCTAssertEqual(player.step(at: 1.1), enter)
        XCTAssertEqual(player.step(at: 1.3, resetToNo), .wait)
        XCTAssertEqual(player.step(at: 2.2), down)
        XCTAssertEqual(player.step(at: 2.6, movedToYes), enter)
        XCTAssertEqual(player.step(at: 2.7, accepted), .absent)
    }

    func testTrustReachingBeyondTheFolderIsNeverApproved() {
        var player = Player()
        let prompt = "Trust this repository and your home folder?\r\n ❯ No, exit\r\n   Yes, I trust this repository and my home folder\r\n"
        XCTAssertEqual(player.step(at: 0, prompt), .wait)
        XCTAssertEqual(player.step(at: 2), .wait)
        XCTAssertEqual(player.step(at: 5), .stuck)
    }

    #if os(macOS)
    func testLaunchGetsPastAPromptThatIgnoresTheFirstAnswer() throws {
        let result = try launch(approval: "Yes, I trust this folder", ignoredAnswers: 1)
        guard case .started(let success) = result else { return XCTFail("\(result)") }
        XCTAssertEqual(success.sessionURL?.absoluteString, "https://claude.ai/code/session_FAKE123")
        XCTAssertEqual(success.sessionID, "session_FAKE123")
    }

    func testLaunchReportsAPromptItMustNotAnswerWithoutWaitingForTheTimeout() throws {
        let startedAt = Date()
        let result = try launch(approval: "Yes, I trust this repository and my home folder", ignoredAnswers: 0)
        guard case .failed(.unknownPrompt) = result else { return XCTFail("\(result)") }
        XCTAssertLessThan(Date().timeIntervalSince(startedAt), ClaudeCloudLaunch.timeout / 3)
    }

    func testSilentCLIStoppedAtTheTimeoutIsUnconfirmedInsteadOfFailed() {
        let result = ClaudePTYLauncher.launch(
            executable: "/bin/sleep", arguments: ["30"], directory: FileManager.default.temporaryDirectory, timeout: 0.5)
        XCTAssertEqual(result, .failed(.unconfirmed))
    }

    private func launch(approval: String, ignoredAnswers: Int) throws -> ClaudeCloudLaunchResult {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let folder = root.appendingPathComponent("session_tools", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let script = root.appendingPathComponent("claude")
        try Data(#"""
        #!/bin/bash
        choice=no
        ignored="$2"
        paint() {
          printf '\033[H\033[2J Trust this folder?\r\n %s\r\n' "$PWD"
          if [ "$choice" = yes ]; then printf '   No, exit\r\n ❯ %s\r\n' "$1"; else printf ' ❯ No, exit\r\n   %s\r\n' "$1"; fi
        }
        paint "$1"
        while IFS= read -rsn1 key; do
          if [ "$key" = $'\033' ]; then
            IFS= read -rsn2 key
            [ "$key" = '[B' ] && choice=yes
            [ "$key" = '[A' ] && choice=no
            paint "$1"
          elif [ -z "$key" ]; then
            if [ "$ignored" -gt 0 ]; then ignored=$((ignored - 1)); choice=no; paint "$1"; continue; fi
            [ "$choice" = yes ] || exit 1
            printf '\033[H\033[2J'
            sleep 0.3
            printf 'Created cloud session: demo\r\nView: https://claude.ai/code/session_FAKE123\r\n'
            exit 0
          fi
        done
        """#.utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        return ClaudePTYLauncher.launch(
            executable: script.path, arguments: [approval, String(ignoredAnswers)], directory: folder)
    }
    #endif
}

private struct Player {
    private var screen = ClaudeTerminalScreen()
    private var trust = ClaudeTrustPrompt()

    mutating func step(at offset: TimeInterval, _ output: String = "") -> ClaudeTrustPrompt.Step {
        screen.feed(Data(output.utf8))
        return trust.step(screen: screen, now: Date(timeIntervalSinceReferenceDate: offset))
    }
}
