import XCTest
@testable import Explorer

@MainActor
final class AITaskAcceptanceContinueKindTests: XCTestCase {
    func testCompleteHTMLStopsAfterFinalize() {
        let chat = AIChatController.shared
        var plan = AITaskAcceptanceTemplates.makePlan(
            kind: .htmlDataViz,
            goal: "viz",
            maxRounds: 8
        )
        plan.setStatus(.passed, forStepID: "produce")
        plan.setStatus(.passed, forStepID: "open")
        plan.setStatus(.passed, forStepID: "no_error_ui")
        plan.setStatus(.passed, forStepID: "has_data")
        plan.setStatus(.passed, forStepID: "done")
        plan.markFinalized()

        let sample = """
        [MeoFind open]
        url: /tmp/a.html
        status: opened_in_preview
        --- page ---
        广东 人口 8500
        """
        let parsed = AILocalActionResultParser.parse(content: sample, messageStatus: .ok)
        XCTAssertNil(chat.resolveLocalActionContinueKind(parsed: parsed, acceptance: plan))
    }

    func testCompleteHTMLSynthesizeOnceBeforeFinalize() {
        let chat = AIChatController.shared
        var plan = AITaskAcceptanceTemplates.makePlan(
            kind: .htmlDataViz,
            goal: "viz",
            maxRounds: 8
        )
        plan.setStatus(.passed, forStepID: "produce")
        plan.setStatus(.passed, forStepID: "open")
        plan.setStatus(.passed, forStepID: "no_error_ui")
        plan.setStatus(.passed, forStepID: "has_data")
        plan.setStatus(.passed, forStepID: "done")
        XCTAssertTrue(plan.isComplete)
        XCTAssertFalse(plan.didFinalize)

        let sample = """
        [MeoFind open]
        url: /tmp/a.html
        status: opened_in_preview
        --- page ---
        广东 人口 8500 万人 排名
        """
        let parsed = AILocalActionResultParser.parse(content: sample, messageStatus: .ok)
        XCTAssertEqual(
            chat.resolveLocalActionContinueKind(parsed: parsed, acceptance: plan),
            .synthesize
        )
    }

    func testExhaustedPlanDoesNotContinue() {
        let chat = AIChatController.shared
        var plan = AITaskAcceptanceTemplates.makePlan(
            kind: .htmlDataViz,
            goal: "viz",
            maxRounds: 3
        )
        plan.round = 3
        plan.markExhausted()
        let sample = """
        [MeoFind open]
        url: /tmp/a.html
        status: opened_in_preview
        --- page ---
        placeholder
        """
        let parsed = AILocalActionResultParser.parse(content: sample, messageStatus: .ok)
        XCTAssertNil(chat.resolveLocalActionContinueKind(parsed: parsed, acceptance: plan))
    }

    func testOpenSuccessIncompleteDoesNotBlindAdvanceOrSynthesize() {
        let chat = AIChatController.shared
        var plan = AITaskAcceptanceTemplates.makePlan(
            kind: .htmlDataViz,
            goal: "viz",
            maxRounds: 8
        )
        plan.setStatus(.passed, forStepID: "produce")
        plan.setStatus(.passed, forStepID: "open")
        plan.setStatus(.passed, forStepID: "no_error_ui")
        // has_data still pending → 等 Judge，禁止 blind advance/synthesize
        let sample = """
        [MeoFind open]
        url: /tmp/a.html
        status: opened_in_preview
        --- page ---
        Hello chart placeholder text here
        """
        let parsed = AILocalActionResultParser.parse(content: sample, messageStatus: .ok)
        XCTAssertTrue(parsed.needsObservationSynthesis)
        XCTAssertNil(chat.resolveLocalActionContinueKind(parsed: parsed, acceptance: plan))
    }

    func testWriteOnlyHTMLStillAdvances() {
        let chat = AIChatController.shared
        let plan = AITaskAcceptanceTemplates.makePlan(
            kind: .htmlDataViz,
            goal: "viz",
            maxRounds: 8
        )
        let sample = """
        [MeoFind write]
        写入 a.html （100 字节）
        status: ok
        """
        let parsed = AILocalActionResultParser.parse(content: sample, messageStatus: .ok)
        XCTAssertEqual(
            chat.resolveLocalActionContinueKind(parsed: parsed, acceptance: plan),
            .advance
        )
    }
}
