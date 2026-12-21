import XCTest
@testable import Explorer

final class AITaskAcceptanceEvaluatorTests: XCTestCase {
    func testInferHTMLKindFromWriteAndOpen() {
        let sample = """
        [MeoFind write]
        写入 chart.html （100 字节）
        status: ok

        [MeoFind open]
        url: /tmp/chart.html
        status: opened_in_preview
        /tmp/chart.html
        --- page ---
        行情加载失败，请检查网络后刷新
        """
        let parsed = AILocalActionResultParser.parse(content: sample, messageStatus: .ok)
        XCTAssertEqual(AITaskAcceptanceEvaluator.inferKind(from: parsed), .htmlDataViz)
    }

    func testHTMLPlanFailsOnQuoteLoadError() {
        var plan = AITaskAcceptanceTemplates.makePlan(
            kind: .htmlDataViz,
            goal: "K线",
            maxRounds: 8
        )
        let sample = """
        [MeoFind write]
        写入 k.html （10 字节）
        status: ok

        [MeoFind open]
        url: /tmp/k.html
        status: opened_in_preview
        /tmp/k.html
        --- page ---
        常山北明
        行情加载失败，请检查网络后刷新
        """
        let parsed = AILocalActionResultParser.parse(content: sample, messageStatus: .ok)
        AITaskAcceptanceEvaluator.apply(parsed: parsed, to: &plan)
        XCTAssertEqual(plan.steps.first { $0.id == "produce" }?.status, .passed)
        XCTAssertEqual(plan.steps.first { $0.id == "open" }?.status, .passed)
        XCTAssertEqual(plan.steps.first { $0.id == "no_error_ui" }?.status, .failed)
        XCTAssertTrue(plan.hasFailedStep)
        XCTAssertFalse(plan.isComplete)
    }

    func testHTMLPlanPassesWithDataSignals() {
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
        常山北明 日线 K线
        开盘 10 收盘 11 成交量 100
        开盘 11 收盘 12 成交量 120
        开盘 12 收盘 13 成交量 130
        """
        let parsed = AILocalActionResultParser.parse(content: sample, messageStatus: .ok)
        AITaskAcceptanceEvaluator.apply(parsed: parsed, to: &plan)
        XCTAssertEqual(plan.steps.first { $0.id == "no_error_ui" }?.status, .passed)
        XCTAssertEqual(plan.steps.first { $0.id == "has_data" }?.status, .passed)
        XCTAssertEqual(plan.steps.first { $0.id == "done" }?.status, .passed)
        XCTAssertTrue(plan.isComplete)
    }

    func testHTMLPlanSoftPassesPopulationRaceSignals() {
        var plan = AITaskAcceptanceTemplates.makePlan(
            kind: .htmlDataViz,
            goal: "中国省级常住人口半世纪竞速",
            maxRounds: 8
        )
        let sample = """
        [MeoFind write]
        写入 race.html （2000 字节）
        status: ok

        [MeoFind open]
        url: /tmp/race.html
        status: opened_in_preview
        /tmp/race.html
        --- page ---
        中国省级常住人口 · 半世纪竞速
        1978 广东 山东 河南 江苏 四川
        人口 万人 排名
        """
        let parsed = AILocalActionResultParser.parse(content: sample, messageStatus: .ok)
        AITaskAcceptanceEvaluator.apply(parsed: parsed, to: &plan)
        XCTAssertEqual(plan.steps.first { $0.id == "open" }?.status, .passed)
        XCTAssertEqual(plan.steps.first { $0.id == "no_error_ui" }?.status, .passed)
        XCTAssertEqual(plan.steps.first { $0.id == "has_data" }?.status, .passed)
        XCTAssertTrue(plan.isComplete)
    }

    func testEmptyPageTextDoesNotHardFailNoErrorUI() {
        var plan = AITaskAcceptanceTemplates.makePlan(
            kind: .htmlDataViz,
            goal: "canvas chart",
            maxRounds: 8
        )
        let sample = """
        [MeoFind open]
        url: /tmp/c.html
        status: opened_in_preview
        /tmp/c.html
        --- page ---

        """
        let parsed = AILocalActionResultParser.parse(content: sample, messageStatus: .ok)
        AITaskAcceptanceEvaluator.apply(parsed: parsed, to: &plan)
        XCTAssertEqual(plan.steps.first { $0.id == "open" }?.status, .passed)
        XCTAssertNotEqual(plan.steps.first { $0.id == "no_error_ui" }?.status, .failed)
        XCTAssertFalse(AITaskAcceptanceJudge.isHardFailure(plan: plan, parsed: parsed))
        XCTAssertTrue(AITaskAcceptanceJudge.shouldInvoke(plan: plan, parsed: parsed))
    }
}
