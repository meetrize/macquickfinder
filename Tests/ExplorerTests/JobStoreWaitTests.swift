import XCTest
@testable import Explorer

@MainActor
final class JobStoreWaitTests: XCTestCase {
    func testWaitUntilFinishedReturnsImmediatelyWhenAlreadySucceeded() async {
        let store = JobStore.shared
        let jobID = store.createJob(
            snippetName: "test",
            displayCommand: "true",
            source: .aiAction,
            expandedContent: "true",
            workingDirectory: NSTemporaryDirectory()
        )
        store.markFinished(jobID: jobID, exitCode: 0)

        let (status, job) = await store.waitUntilFinished(jobID: jobID, timeout: 1)
        XCTAssertEqual(status, .succeeded)
        XCTAssertEqual(job?.id, jobID)
        XCTAssertEqual(job?.exitCode, 0)
    }

    func testWaitUntilFinishedTimeoutWhileRunningKeepsJob() async {
        let store = JobStore.shared
        let jobID = store.createJob(
            snippetName: "test-timeout",
            displayCommand: "sleep 30",
            source: .aiAction,
            expandedContent: "sleep 30",
            workingDirectory: NSTemporaryDirectory()
        )
        store.markRunning(jobID: jobID, process: Process())

        let (status, job) = await store.waitUntilFinished(jobID: jobID, timeout: 0.2)
        XCTAssertEqual(status, .running)
        XCTAssertEqual(job?.id, jobID)

        store.cancel(jobID: jobID)
    }

    func testTerminateAndClearAllJobsKillsRunningProcess() throws {
        let store = JobStore.shared
        store.terminateAndClearAllJobs()

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sleep")
        process.arguments = ["30"]
        try process.run()
        JobProcessTermination.adoptOwnProcessGroup(process)

        let jobID = store.createJob(
            snippetName: "test-kill",
            displayCommand: "sleep 30",
            source: .aiAction,
            expandedContent: "sleep 30",
            workingDirectory: NSTemporaryDirectory()
        )
        store.markRunning(jobID: jobID, process: process)
        XCTAssertTrue(process.isRunning)

        store.terminateAndClearAllJobs()

        // SIGTERM 后进程应很快退出；给一点时间让内核回收。
        let deadline = Date().addingTimeInterval(2)
        while process.isRunning, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        XCTAssertFalse(process.isRunning)
        XCTAssertTrue(store.jobs.isEmpty)
    }

    func testCancelAIJobsOnlyTouchesAIActionSource() {
        let store = JobStore.shared
        store.terminateAndClearAllJobs()

        let layoutA = UUID()
        let layoutB = UUID()
        let aiA = store.createJob(
            snippetName: "ai-a",
            displayCommand: "sleep 1",
            source: .aiAction,
            provenance: AIJobProvenance(
                ownerLayoutID: layoutA,
                sessionID: nil,
                userMessageID: nil,
                assistantMessageID: nil,
                actionIndex: 0,
                purposeTitle: "a",
                userPromptExcerpt: "prompt a",
                detachRisk: false
            )
        )
        let aiB = store.createJob(
            snippetName: "ai-b",
            displayCommand: "sleep 1",
            source: .aiAction,
            provenance: AIJobProvenance(
                ownerLayoutID: layoutB,
                sessionID: nil,
                userMessageID: nil,
                assistantMessageID: nil,
                actionIndex: 0,
                purposeTitle: "b",
                userPromptExcerpt: "prompt b",
                detachRisk: false
            )
        )
        let shell = store.createJob(
            snippetName: "shell",
            displayCommand: "echo hi",
            source: .shellSession
        )
        store.markRunning(jobID: aiA, process: Process())
        store.markRunning(jobID: aiB, process: Process())
        store.markRunning(jobID: shell, process: Process())

        XCTAssertEqual(store.cancelAIJobs(ownerLayoutID: layoutA), 1)
        XCTAssertEqual(store.job(id: aiA)?.status, .cancelled)
        XCTAssertEqual(store.job(id: aiB)?.status, .running)
        XCTAssertEqual(store.job(id: shell)?.status, .running)

        store.terminateAndClearAllJobs()
    }
}
