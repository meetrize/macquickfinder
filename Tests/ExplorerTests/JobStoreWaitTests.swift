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
}
