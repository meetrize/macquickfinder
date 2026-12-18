import XCTest
@testable import Explorer

final class AIShellDetachRiskTests: XCTestCase {
    func testDetectsNohup() {
        XCTAssertTrue(AIShellDetachRisk.detects(#"nohup python3 -c "print(1)" >/dev/null 2>&1 &"#))
    }

    func testDetectsTrailingAmpersand() {
        XCTAssertTrue(AIShellDetachRisk.detects("python3 server.py &"))
    }

    func testDetectsDisownAndSetsid() {
        XCTAssertTrue(AIShellDetachRisk.detects("sleep 10 & disown"))
        XCTAssertTrue(AIShellDetachRisk.detects("setsid python3 app.py"))
    }

    func testIgnoresSafeRedirectsAndAnd() {
        XCTAssertFalse(AIShellDetachRisk.detects("python3 app.py 2>&1"))
        XCTAssertFalse(AIShellDetachRisk.detects("cd /tmp && python3 app.py"))
        XCTAssertFalse(AIShellDetachRisk.detects("sleep 60; osascript -e 'display dialog \"hi\"'"))
    }

    func testPurposeTitlePrefersPrompt() {
        let title = AIJobProvenance.makePurposeTitle(
            promptExcerpt: "帮我设一个下班提醒\n细节",
            command: "python3 -c 'print(1)'"
        )
        XCTAssertEqual(title, "帮我设一个下班提醒")
    }

    func testPurposeTitleFallsBackToCommand() {
        let title = AIJobProvenance.makePurposeTitle(
            promptExcerpt: nil,
            command: String(repeating: "a", count: 80)
        )
        XCTAssertEqual(title.count, 40)
        XCTAssertTrue(title.hasSuffix("…"))
    }
}
