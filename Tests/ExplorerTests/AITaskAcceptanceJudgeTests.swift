import XCTest
@testable import Explorer

final class AITaskAcceptanceJudgeTests: XCTestCase {
    func testParseCompleteJSON() {
        let raw = """
        {"status":"complete","missing":[],"reason":"页文含收盘价"}
        """
        let verdict = AITaskAcceptanceJudge.parseJSON(raw)
        guard case .complete(let reason) = verdict else {
            return XCTFail("expected complete")
        }
        XCTAssertEqual(reason, "页文含收盘价")
    }

    func testParseMissingJSONWithFenceNoise() {
        let raw = """
        Sure.
        ```json
        {"status":"missing","missing":["has_data"],"reason":"no series"}
        ```
        """
        let verdict = AITaskAcceptanceJudge.parseJSON(raw)
        guard case .missing(let steps, let reason) = verdict else {
            return XCTFail("expected missing")
        }
        XCTAssertEqual(steps, ["has_data"])
        XCTAssertEqual(reason, "no series")
    }

    func testShouldInvokeOnWeakDataSignal() {
        var plan = AITaskAcceptanceTemplates.makePlan(
            kind: .htmlDataViz,
            goal: "K线",
            maxRounds: 8
        )
        let sample = """
        [MeoFind open]
        url: /tmp/k.html
        status: opened_in_preview
        /tmp/k.html
        --- page ---
        Hello chart placeholder
        """
        let parsed = AILocalActionResultParser.parse(content: sample, messageStatus: .ok)
        AITaskAcceptanceEvaluator.apply(parsed: parsed, to: &plan)
        XCTAssertEqual(plan.steps.first { $0.id == "no_error_ui" }?.status, .passed)
        // 弱信号保持 pending（不再标 failed），交 Judge；避免无限 repair。
        XCTAssertEqual(plan.steps.first { $0.id == "has_data" }?.status, .pending)
        XCTAssertTrue(AITaskAcceptanceJudge.shouldInvoke(plan: plan, parsed: parsed))
        XCTAssertFalse(AITaskAcceptanceJudge.isHardFailure(plan: plan, parsed: parsed))
    }

    func testHardFailureSkipsJudge() {
        var plan = AITaskAcceptanceTemplates.makePlan(
            kind: .htmlDataViz,
            goal: "K线",
            maxRounds: 8
        )
        let sample = """
        [MeoFind open]
        url: /tmp/k.html
        status: opened_in_preview
        /tmp/k.html
        --- page ---
        行情加载失败，请检查网络后刷新
        """
        let parsed = AILocalActionResultParser.parse(content: sample, messageStatus: .ok)
        AITaskAcceptanceEvaluator.apply(parsed: parsed, to: &plan)
        XCTAssertTrue(AITaskAcceptanceJudge.isHardFailure(plan: plan, parsed: parsed))
        XCTAssertFalse(AITaskAcceptanceJudge.shouldInvoke(plan: plan, parsed: parsed))
    }

    func testApplyCompleteMarksStepsPassed() {
        var plan = AITaskAcceptanceTemplates.makePlan(
            kind: .htmlDataViz,
            goal: "K线",
            maxRounds: 8
        )
        plan.setStatus(.passed, forStepID: "produce")
        plan.setStatus(.passed, forStepID: "open")
        plan.setStatus(.passed, forStepID: "no_error_ui")
        plan.setStatus(.failed, forStepID: "has_data", detail: "weak")
        AITaskAcceptanceJudge.apply(.complete(reason: "ok"), to: &plan)
        XCTAssertTrue(plan.isComplete)
        XCTAssertEqual(plan.steps.first { $0.id == "has_data" }?.status, .passed)
    }

    func testPageTextHasSignalInconclusiveWithoutKeywords() {
        let sample = """
        [MeoFind open]
        url: /tmp/k.html
        status: opened_in_preview
        --- page ---
        placeholder only
        """
        let parsed = AILocalActionResultParser.parse(content: sample, messageStatus: .ok)
        let evidence = AITaskAcceptanceEvidence(parsed: parsed)
        let plan = AITaskAcceptanceTemplates.makePlan(
            kind: .htmlDataViz,
            goal: "K线",
            maxRounds: 8
        )
        let verdict = AITaskAcceptanceChecks.evaluate(
            .pageTextHasSignal,
            evidence: evidence,
            plan: plan
        )
        guard case .inconclusive = verdict else {
            return XCTFail("expected inconclusive for weak page text")
        }
    }

    func testRegisteredChecksNonEmpty() {
        XCTAssertTrue(
            AITaskAcceptanceChecks.registeredCheckIDs.contains("page_text_has_signal")
        )
        XCTAssertTrue(
            AITaskAcceptanceChecks.registeredCheckIDs.contains("page_text_not_match")
        )
    }
}
