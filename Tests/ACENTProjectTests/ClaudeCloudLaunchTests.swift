import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

private final class FakeClaudeLauncher: ClaudeCloudLaunching, @unchecked Sendable {
    var executable: String? = "/tmp/fake-claude"
    var status: ClaudeCLIAuthStatus? = ClaudeCLIAuthStatus(loggedIn: true, authMethod: "claude.ai")
    var result: ClaudeCloudLaunchResult = .started(
        ClaudeCloudLaunchSuccess(
            sessionID: "session_test",
            sessionURL: URL(string: "https://claude.ai/code/session_test"),
            output: "Created cloud session"
        )
    )
    var launches: [(executable: String, arguments: [String], directory: URL)] = []
    var delay: Duration = .zero

    func locateExecutable() -> String? { executable }

    func authStatus(executable: String) async -> ClaudeCLIAuthStatus? { status }

    func launch(executable: String, arguments: [String], directory: URL) async -> ClaudeCloudLaunchResult {
        launches.append((executable, arguments, directory))
        if delay > .zero { try? await Task.sleep(for: delay) }
        return result
    }
}

private final class FakeRepoPreparer: ClaudeRepositoryPreparing, @unchecked Sendable {
    var directory: URL
    var error: Error?
    var prepares: [(repository: String, login: String, branch: String?, token: String?)] = []

    init(directory: URL) { self.directory = directory }

    func prepare(repository: String, login: String, defaultBranch: String?, token: String?, root: URL) async throws -> URL {
        prepares.append((repository, login, defaultBranch, token))
        if let error { throw error }
        return directory
    }
}

@MainActor
final class ClaudeCloudLaunchTests: XCTestCase {
    override func tearDown() {
        LanguageStore.shared.pin(.korean)
        super.tearDown()
    }

    func testLocatorPrefersKnownInstallLocationsOverEmptyPath() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let localBin = root.appendingPathComponent(".local/bin", isDirectory: true)
        try FileManager.default.createDirectory(at: localBin, withIntermediateDirectories: true)
        let binary = localBin.appendingPathComponent("claude")
        FileManager.default.createFile(atPath: binary.path, contents: Data("#!/bin/sh\n".utf8))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)
        XCTAssertTrue(ClaudeCLILocator.searchDirectories.contains { $0.hasSuffix("/.local/bin") })
        XCTAssertTrue(ClaudeCLILocator.searchDirectories.contains("/opt/homebrew/bin"))
        XCTAssertTrue(ClaudeCLILocator.searchDirectories.contains("/usr/local/bin"))
    }

    func testCloudArgumentsPassPromptWithoutShellAndOptionalRef() {
        let prompt = "Implement issue; rm -rf / && echo pwned"
        XCTAssertEqual(
            ClaudeCloudLaunch.arguments(prompt: prompt, baseRef: nil, forwardHomeSettings: false),
            ["--cloud", prompt, "--forward-home-settings", "false", "--setting-sources", "user"]
        )
        XCTAssertEqual(
            ClaudeCloudLaunch.arguments(prompt: prompt, baseRef: "main", forwardHomeSettings: true),
            ["--cloud", prompt, "--ref", "main", "--forward-home-settings", "true", "--setting-sources", "user"]
        )
    }

    func testParsesSessionURLAndIDFromANSIOutput() {
        let raw = "\u{001B}[32mCreated cloud session:\u{001B}[0m session_abc123\nView: https://claude.ai/code/session_abc123?from=cli\n"
        XCTAssertEqual(ClaudeCloudOutput.sessionID(in: raw), "session_abc123")
        XCTAssertEqual(
            ClaudeCloudOutput.sessionURL(in: raw)?.absoluteString,
            "https://claude.ai/code/session_abc123?from=cli"
        )
    }

    func testClassifiesMissingLoginAndOnboarding() {
        XCTAssertEqual(
            ClaudeCloudOutput.classifyFailure("Cloud sessions need a claude.ai sign-in.", exitCode: 1),
            .notSignedIn
        )
        XCTAssertEqual(
            ClaudeCloudOutput.classifyFailure("Welcome to Claude Code\nLet's get started.", exitCode: nil),
            .needsSetup
        )
    }

    func testCursorMovesDoNotGlueOnboardingWords() {
        let raw = "Welcome\u{001B}[9Gto\u{001B}[12GClaude\u{001B}[19GCode\r\nLet's\u{001B}[8Gget\u{001B}[12Gstarted."
        XCTAssertTrue(ClaudeCloudOutput.looksLikeOnboarding(raw))
        XCTAssertTrue(ClaudeCloudOutput.stripANSI(raw).contains("Welcome to Claude Code")
                      || ClaudeCloudOutput.stripANSI(raw).contains("Let's get started"))
    }

    func testParsesOSC8SessionHyperlinkAndIgnoresOnboardingURL() {
        let raw = "\u{001B}]8;;https://claude.ai/code/session_osc8\u{0007}Open\u{001B}]8;;\u{0007}"
        XCTAssertEqual(
            ClaudeCloudOutput.sessionURL(in: raw, hyperlinks: ["https://claude.ai/code/session_osc8"])?.absoluteString,
            "https://claude.ai/code/session_osc8"
        )
        XCTAssertNil(ClaudeCloudOutput.acceptedSessionURL("https://claude.ai/code/onboarding?magic=env-setup"))
    }

    func testTrustSelectionUsesReconstructedSelectedLine() {
        var screen = ClaudeTerminalScreen(rows: 8, cols: 80)
        screen.feed(Data("Trust this repository?\r\n❯ No, continue without trusting the repository\r\n  Yes, I trust this repository and my home folder\r\n".utf8))
        XCTAssertEqual(screen.selectedLine()?.contains("No, continue without trusting the repository"), true)
        XCTAssertTrue(ClaudeCloudOutput.looksLikeTrustPrompt(screen.text()))
    }

    func testSettingsPromptIsDetectedWithoutTreatingItAsOnboarding() {
        let text = "Without this, cloud sessions keep their own default settings\nYes, send my settings"
        XCTAssertTrue(ClaudeCloudOutput.looksLikeSettingsPrompt(text))
        XCTAssertFalse(ClaudeCloudOutput.looksLikeOnboarding(text))
        XCTAssertEqual(ClaudeCloudOutput.classifyFailure(text, exitCode: nil), .needsSettingsChoice)
    }

    func testManagedRepositoryStaysInsideAppCache() {
        let root = URL(fileURLWithPath: "/tmp/acent-cache")
        let directory = ClaudeManagedRepository.directory(
            root: root, login: "June", repository: "acent-labs/acent-project")
        XCTAssertTrue(directory.path.hasPrefix(root.path))
        XCTAssertTrue(directory.path.contains("claude-repos"))
        XCTAssertTrue(ClaudeManagedRepository.remotesMatch(
            "https://github.com/acent-labs/acent-project.git", repository: "acent-labs/acent-project"))
        XCTAssertFalse(ClaudeManagedRepository.remotesMatch(
            "https://github.com/other/repo.git", repository: "acent-labs/acent-project"))
    }

    func testMacLaunchUsesFakeProcessAndSavesSessionURL() async throws {
        let env = try makeStore()
        env.store.claudeCloudLauncher = env.launcher
        env.store.claudeRepositoryPreparer = env.preparer
        await env.store.startClaudeCloudImplementation(for: env.issue)
        XCTAssertEqual(env.launcher.launches.count, 1)
        XCTAssertEqual(env.launcher.launches[0].executable, "/tmp/fake-claude")
        XCTAssertEqual(env.launcher.launches[0].arguments.first, "--cloud")
        XCTAssertTrue(env.launcher.launches[0].arguments.contains("--forward-home-settings"))
        XCTAssertTrue(env.launcher.launches[0].arguments.contains("false"))
        XCTAssertTrue(env.launcher.launches[0].arguments[1].contains("acent-labs/acent-project#182"))
        XCTAssertEqual(env.launcher.launches[0].directory, env.preparer.directory)
        XCTAssertEqual(env.preparer.prepares.first?.repository, "acent-labs/acent-project")
        XCTAssertEqual(
            env.store.claudeImplementation(for: env.issue)?.sessionURL?.absoluteString,
            "https://claude.ai/code/session_test"
        )
        XCTAssertNil(env.store.claudeLaunchError(for: env.issue))
        XCTAssertFalse(env.store.isLaunchingClaude(for: env.issue))
    }

    func testMissingCLIAndSignedOutShowErrorsWithoutFallbackURL() async throws {
        let env = try makeStore()
        env.launcher.executable = nil
        env.store.claudeCloudLauncher = env.launcher
        env.store.claudeRepositoryPreparer = env.preparer
        await env.store.startClaudeCloudImplementation(for: env.issue)
        XCTAssertEqual(env.launcher.launches.count, 0)
        XCTAssertEqual(env.store.claudeLaunchError(for: env.issue), ClaudeCloudLaunchFailure.missingCLI.message)
        XCTAssertNil(env.store.claudeImplementation(for: env.issue))

        env.launcher.executable = "/tmp/fake-claude"
        env.launcher.status = ClaudeCLIAuthStatus(loggedIn: false)
        await env.store.startClaudeCloudImplementation(for: env.issue)
        XCTAssertEqual(env.store.claudeLaunchError(for: env.issue), ClaudeCloudLaunchFailure.notSignedIn.message)
        XCTAssertEqual(env.launcher.launches.count, 0)
    }

    func testDuplicateClicksAndUnconfirmedLaunchDoNotStartAnotherSession() async throws {
        let env = try makeStore()
        env.launcher.delay = .milliseconds(80)
        env.store.claudeCloudLauncher = env.launcher
        env.store.claudeRepositoryPreparer = env.preparer
        async let first: Void = env.store.startClaudeCloudImplementation(for: env.issue)
        try await Task.sleep(for: .milliseconds(10))
        await env.store.startClaudeCloudImplementation(for: env.issue)
        await first
        XCTAssertEqual(env.launcher.launches.count, 1)

        let other = try makeStore()
        other.launcher.result = .failed(.unconfirmed)
        other.store.claudeCloudLauncher = other.launcher
        other.store.claudeRepositoryPreparer = other.preparer
        await other.store.startClaudeCloudImplementation(for: other.issue)
        XCTAssertEqual(other.launcher.launches.count, 1)
        XCTAssertEqual(other.store.claudeImplementation(for: other.issue)?.launchUnconfirmed, true)
        await other.store.startClaudeCloudImplementation(for: other.issue)
        XCTAssertEqual(other.launcher.launches.count, 1)
    }

    func testRepositoryPrepareFailureIsShown() async throws {
        let env = try makeStore()
        env.preparer.error = ClaudeRepositoryError.failed("저장소 acent-labs/acent-project 를 준비하지 못했습니다.")
        env.store.claudeCloudLauncher = env.launcher
        env.store.claudeRepositoryPreparer = env.preparer
        await env.store.startClaudeCloudImplementation(for: env.issue)
        XCTAssertEqual(env.launcher.launches.count, 0)
        XCTAssertEqual(
            env.store.claudeLaunchError(for: env.issue),
            "저장소 acent-labs/acent-project 를 준비하지 못했습니다."
        )
        XCTAssertNil(env.store.claudeImplementation(for: env.issue))
    }

    func testDefiniteLaunchFailureDoesNotLeaveAwaitingStart() async throws {
        let env = try makeStore()
        env.launcher.result = .failed(.cli("Claude Code가 클라우드 세션을 시작하지 못했습니다."))
        env.store.claudeCloudLauncher = env.launcher
        env.store.claudeRepositoryPreparer = env.preparer
        await env.store.startClaudeCloudImplementation(for: env.issue)
        XCTAssertNil(env.store.claudeImplementation(for: env.issue))
        XCTAssertEqual(env.store.claudeLaunchError(for: env.issue), "Claude Code가 클라우드 세션을 시작하지 못했습니다.")
    }

    func testUnconfirmedLaunchCanBeRetriedOnlyAfterExplicitRecovery() async throws {
        let env = try makeStore()
        env.launcher.result = .failed(.unconfirmed)
        env.store.claudeCloudLauncher = env.launcher
        env.store.claudeRepositoryPreparer = env.preparer
        await env.store.startClaudeCloudImplementation(for: env.issue)
        XCTAssertEqual(env.store.claudeImplementation(for: env.issue)?.launchUnconfirmed, true)
        await env.store.startClaudeCloudImplementation(for: env.issue)
        XCTAssertEqual(env.launcher.launches.count, 1)
        env.launcher.result = .started(
            ClaudeCloudLaunchSuccess(
                sessionID: "session_retry",
                sessionURL: URL(string: "https://claude.ai/code/session_retry"),
                output: "ok"
            )
        )
        await env.store.startClaudeCloudImplementation(for: env.issue, allowUnconfirmedRetry: true)
        XCTAssertEqual(env.launcher.launches.count, 2)
        XCTAssertEqual(
            env.store.claudeImplementation(for: env.issue)?.sessionURL?.absoluteString,
            "https://claude.ai/code/session_retry"
        )
    }

    func testSavedRequestsWithoutSessionFieldsStillLoad() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let request = ClaudeImplementationRequest(
            id: "req-old", login: "alice", issueID: "issue-1",
            repository: "acent-labs/acent-project", issueNumber: 177)
        ClaudeImplementationStore.save(["issue-1": request], login: "alice", directory: directory)
        let loaded = ClaudeImplementationStore.load(login: "alice", directory: directory)
        XCTAssertEqual(loaded["issue-1"]?.id, "req-old")
        XCTAssertNil(loaded["issue-1"]?.sessionURL)
        XCTAssertNil(loaded["issue-1"]?.launchUnconfirmed)
    }

    private func makeStore() throws -> (store: AppStore, launcher: FakeClaudeLauncher, preparer: FakeRepoPreparer, issue: DeskIssue) {
        let snapshot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: snapshot) }
        let store = AppStore(snapshotURL: snapshot, githubLogin: nil)
        let launcher = FakeClaudeLauncher()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let preparer = FakeRepoPreparer(directory: directory)
        let issue = DeskIssue(
            id: "I_182", createdParent: nil,
            repository: DeskIssue.Repository(
                id: "R_1", nameWithOwner: "acent-labs/acent-project", isArchived: false, viewerPermission: "WRITE"),
            number: 182, title: "CLI로 시작", body: "본문",
            url: URL(string: "https://github.com/acent-labs/acent-project/issues/182")!,
            state: "OPEN", updatedAt: "2026-12-27T00:00:00Z", author: OptLoginNode(login: "june"),
            labels: Conn(nodes: [], pageInfo: nil, totalCount: 0),
            assignees: Conn(nodes: [], pageInfo: nil, totalCount: 0),
            milestone: nil, comments: CountNode(totalCount: 0), locked: false,
            viewerCanUpdate: true, viewerCanAssign: true, viewerCanLabel: true,
            viewerCanSetMilestone: true, viewerCanClose: true, viewerCanReopen: false)
        return (store, launcher, preparer, issue)
    }
}
