import Foundation
import Testing
@testable import Explorer

struct AIActionParserTests {
    @Test func parsesMeofindActionsFence() {
        let markdown = """
        建议如下：

        ```meofind-actions
        [
          {"op":"rename","from":"a.jpg","to":"海边日落.jpg"},
          {"op":"mkdir","path":"归档"},
          {"op":"move","from":"b.pdf","to":"归档/b.pdf"}
        ]
        ```
        """
        let actions = AIActionParser.parseSuggestions(from: markdown)
        #expect(actions.count == 3)
        #expect(actions[0].op == .rename)
        #expect(actions[0].from == "a.jpg")
        #expect(actions[0].to == "海边日落.jpg")
        #expect(actions[1].op == .mkdir)
        #expect(actions[2].op == .move)
    }

    @Test func ignoresUnknownOps() {
        let json = #"[{"op":"teleport","from":"x"}]"#
        #expect(AIActionParser.decodeActions(json).isEmpty)
    }

    @Test func parsesWriteOpWithContent() {
        let markdown = """
        ```meofind-actions
        [{"op":"write","path":"hello.py","content":"print('hello')\\n"}]
        ```
        """
        let actions = AIActionParser.parseSuggestions(from: markdown)
        #expect(actions.count == 1)
        #expect(actions[0].op == .write)
        #expect(actions[0].path == "hello.py")
        #expect(actions[0].content == "print('hello')\n")
    }

    @Test func parsesAdjacentWriteObjectsWithoutArray() {
        // 模型常输出多个并列对象，而非 JSON 数组 —— 旧解析会 Extra data 失败。
        let markdown = """
        ```meofind-actions
        {"op":"write","path":"/tmp/a.py","content":"print(1)\\n"}
        {"op":"write","path":"/tmp/b.html","content":"<html></html>\\n"}
        ```
        """
        let actions = AIActionParser.parseSuggestions(from: markdown)
        #expect(actions.count == 2)
        #expect(actions[0].path == "/tmp/a.py")
        #expect(actions[1].path == "/tmp/b.html")
        #expect(actions[0].content == "print(1)\n")
    }

    @Test func parsesSingleObjectWithoutArray() {
        let json = #"{"op":"mkdir","path":"docs"}"#
        let actions = AIActionParser.decodeActions(json)
        #expect(actions.count == 1)
        #expect(actions[0].op == .mkdir)
    }

    @Test func parsesWriteContentContainingTripleBackticks() {
        let markdown = """
        ```meofind-actions
        [{"op":"write","path":"note.md","content":"demo:\\n```\\ncode\\n```\\n"}]
        ```
        """
        let actions = AIActionParser.parseSuggestions(from: markdown)
        #expect(actions.count == 1)
        #expect(actions[0].path == "note.md")
        #expect(actions[0].content?.contains("```") == true)
        #expect(actions[0].content?.contains("code") == true)
    }

    @Test func parsesShellAndOpenOps() {
        let markdown = """
        ```meofind-actions
        [
          {"op":"shell","command":"python3 app.py"},
          {"op":"open","url":"http://localhost:8765/"}
        ]
        ```
        """
        let actions = AIActionParser.parseSuggestions(from: markdown)
        #expect(actions.count == 2)
        #expect(actions[0].op == .shell)
        #expect(actions[0].shellCommand == "python3 app.py")
        #expect(actions[1].op == .open)
        #expect(actions[1].openTarget == "http://localhost:8765/")
    }
}

struct AIActionApplierWriteTests {
    @MainActor
    @Test func writesRelativePathUnderCwd() throws {
        let cwd = FileManager.default.temporaryDirectory
            .appendingPathComponent("meofind-ai-write-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: cwd, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: cwd) }

        let suggestion = AIFileActionSuggestion(
            op: .write,
            path: "hello.py",
            content: "print('hello')\n"
        )
        let result = AIActionApplier.execute([suggestion], cwd: cwd.path)
        #expect(result.first?.status == .applied)

        let written = try String(
            contentsOf: cwd.appendingPathComponent("hello.py"),
            encoding: .utf8
        )
        #expect(written == "print('hello')\n")
    }
}

struct AISlashCommandTests {
    @Test func matchingPrefix() {
        #expect(AISlashCommand.matching(prefix: "/").count == AISlashCommand.allCases.count)
        #expect(AISlashCommand.matching(prefix: "/sum").map(\.rawValue) == ["summarize"])
        #expect(AISlashCommand.matching(prefix: "hello").isEmpty)
    }

    @Test func expandsSummarize() {
        let expanded = AISlashCommand.expandIfNeeded(
            "/summarize",
            files: ["/tmp/a.txt"],
            cwd: "/tmp"
        )
        #expect(expanded != nil)
        #expect(expanded!.contains("/tmp/a.txt"))
        #expect(expanded!.hasPrefix("/") == false)
    }
}

struct AIExplainFailureTests {
    @Test func promptContainsExitCodeAndCommand() {
        let text = AIExplainFailure.buildPrompt(
            cwd: "/proj",
            command: "make build",
            exitCode: 2,
            stderr: "error: boom",
            stdout: "start"
        )
        #expect(text.contains("make build"))
        #expect(text.contains("2") || text.contains("exit"))
        #expect(text.contains("error: boom"))
    }
}
