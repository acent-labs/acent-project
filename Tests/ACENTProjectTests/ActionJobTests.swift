import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

final class ActionJobParsingTests: XCTestCase {
    func testJobProgressUsesCompletedStepsAndActiveState() throws {
        let json = """
        {"jobs":[
          {"id":11,"run_id":67,"name":"macOS","status":"in_progress","conclusion":null,
           "html_url":"https://github.com/demo/app/actions/runs/67/job/11",
           "steps":[
             {"name":"Set up","status":"completed","conclusion":"success","number":1},
             {"name":"Build","status":"in_progress","conclusion":null,"number":2},
             {"name":"Test","status":"queued","conclusion":null,"number":3}
           ]}
        ],"total_count":1}
        """
        let response = try JSONDecoder().decode(JobsResponse.self, from: Data(json.utf8))
        let job = try XCTUnwrap(response.jobs.first)
        XCTAssertTrue(job.active)
        XCTAssertFalse(job.canReadLogs)
        XCTAssertEqual(job.progress, 1.0 / 3.0, accuracy: 0.001)
        XCTAssertEqual(job.stepList.map(\.name), ["Set up", "Build", "Test"])
    }

    func testCompletedJobAllowsLogsAndFullProgress() throws {
        let json = """
        {"id":12,"run_id":67,"name":"lint","status":"completed","conclusion":"failure",
         "html_url":"https://example.org/job/12","steps":[
           {"name":"Lint","status":"completed","conclusion":"failure","number":1}
         ]}
        """
        let job = try JSONDecoder().decode(ActionJob.self, from: Data(json.utf8))
        XCTAssertTrue(job.finished)
        XCTAssertTrue(job.canReadLogs)
        XCTAssertEqual(job.progress, 1)
        XCTAssertEqual(job.state, "FAILURE")
    }

    func testLogSearchFiltersLinesWithoutChangingSource() {
        let text = "Build started\nerror: missing file\nBuild finished\n"
        XCTAssertEqual(ActionLog.lines(text, matching: ""), ["Build started", "error: missing file", "Build finished", ""])
        XCTAssertEqual(ActionLog.lines(text, matching: "ERROR"), ["error: missing file"])
        XCTAssertEqual(ActionLog.lines(text, matching: "nope"), [])
    }

    func testPollingStopsWhenJobsAndRunAreComplete() throws {
        let running = try JSONDecoder().decode(ActionJob.self, from: Data("""
        {"id":1,"run_id":67,"name":"macOS","status":"in_progress","steps":[]}
        """.utf8))
        let done = try JSONDecoder().decode(ActionJob.self, from: Data("""
        {"id":2,"run_id":67,"name":"macOS","status":"completed","conclusion":"success","steps":[]}
        """.utf8))
        XCTAssertTrue(ActionPoll.shouldContinue(jobs: [running], runStatus: "in_progress"))
        XCTAssertTrue(ActionPoll.shouldContinue(jobs: [done], runStatus: "queued"))
        XCTAssertFalse(ActionPoll.shouldContinue(jobs: [done], runStatus: "completed"))
        XCTAssertFalse(ActionPoll.shouldContinue(jobs: [], runStatus: "completed"))
    }
}

private actor ActionJobServer {
    private(set) var jobReads = 0
    private(set) var logReads = 0
    var jobStatus = "in_progress"

    nonisolated var client: GitHubClient {
        GitHubClient(token: "") { try await self.respond($0) }
    }

    func complete() { jobStatus = "completed" }

    private func respond(_ request: URLRequest) throws -> (Data, URLResponse) {
        let url = try XCTUnwrap(request.url)
        let http = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
        if url.path == "/repos/demo/app/actions/runs" {
            let sha = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "head_sha" }?.value
            XCTAssertEqual(sha, "abc123")
            let run: [String: Any] = [
                "id": 67, "repository": ["full_name": "demo/app"], "workflow_id": 12, "run_number": 48,
                "run_attempt": 1, "head_sha": "abc123", "name": "macOS", "status": jobStatus,
                "html_url": "https://example.org/runs/67"
            ]
            return (try JSONSerialization.data(withJSONObject: ["workflow_runs": [run]]), http)
        }
        if url.path == "/repos/demo/app/actions/runs/67/jobs" {
            jobReads += 1
            var job: [String: Any] = [
                "id": 11, "run_id": 67, "name": "macOS", "status": jobStatus,
                "html_url": "https://example.org/job/11",
                "steps": [["name": "Build", "status": jobStatus, "number": 1] as [String: Any]]
            ]
            if jobStatus == "completed" {
                job["conclusion"] = "success"
                job["steps"] = [["name": "Build", "status": jobStatus, "conclusion": "success", "number": 1] as [String: Any]]
            }
            return (try JSONSerialization.data(withJSONObject: ["jobs": [job], "total_count": 1]), http)
        }
        if url.path == "/repos/demo/app/actions/jobs/11/logs" {
            logReads += 1
            return (Data("ok\nfailed step\n".utf8), http)
        }
        throw URLError(.unsupportedURL)
    }
}

@MainActor
final class ActionJobClientTests: XCTestCase {
    func testPullChecksLoadRunsJobsAndLogs() async throws {
        let server = ActionJobServer()
        let checks = PullChecksWorkspace(
            target: PullTarget(id: "pr-1", repo: "demo/app", number: 1),
            headSHA: "abc123", client: server.client)
        await checks.load()
        XCTAssertEqual(checks.runs.map(\.id), [67])
        XCTAssertEqual(checks.selectedJobs.map(\.name), ["macOS"])
        XCTAssertTrue(checks.shouldPoll)
        let job = try XCTUnwrap(checks.selectedJobs.first)
        await checks.loadLogs(for: job)
        XCTAssertNil(checks.logs[job.id])
        await server.complete()
        await checks.load()
        XCTAssertFalse(checks.shouldPoll)
        let finished = try XCTUnwrap(checks.selectedJobs.first)
        await checks.loadLogs(for: finished)
        XCTAssertEqual(checks.logs[finished.id], "ok\nfailed step\n")
        XCTAssertEqual(ActionLog.lines(checks.logs[finished.id] ?? "", matching: "failed"), ["failed step"])
    }

    func testRunJobsWorkspaceStopsPollingAfterCompletion() async throws {
        let server = ActionJobServer()
        let desk = RunJobsWorkspace(repo: "demo/app", runID: 67, client: server.client)
        await desk.load()
        XCTAssertTrue(desk.shouldPoll)
        await server.complete()
        await desk.load()
        XCTAssertFalse(desk.shouldPoll)
        let reads = await server.jobReads
        XCTAssertEqual(reads, 2)
    }
}
