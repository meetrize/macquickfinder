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

    func testIgnoresURLQueryAmpersandsInHeredoc() {
        let weather = #"""
        python3 - <<'PY'
        import json, urllib.request
        url = 'https://api.open-meteo.com/v1/forecast?latitude=32.0603&longitude=118.7969&daily=weather_code,temperature_2m_max&timezone=Asia%2FShanghai&forecast_days=3'
        with urllib.request.urlopen(url, timeout=15) as r:
            d = json.load(r)
        print(d)
        PY
        """#
        XCTAssertFalse(AIShellDetachRisk.detects(weather))
    }

    func testIgnoresURLQueryAmpersandsInDoubleQuotes() {
        XCTAssertFalse(AIShellDetachRisk.detects(
            #"curl "https://example.com/a?x=1&y=2&z=3""#
        ))
    }

    func testIgnoresNohupInsideQuotedString() {
        XCTAssertFalse(AIShellDetachRisk.detects(#"python3 -c "print('nohup is a word')""#))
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
