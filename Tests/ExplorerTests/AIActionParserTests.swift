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

    @Test func parsesAngleBracketMeofindActionsTags() {
        // 模型常误输出 XML 标签而非 ``` 围栏 → 聊天里像源码，且不会出「应用建议」。
        let raw = """
        <meofind-actions>
        [{"op":"open","url":"/Users/shisan/Downloads/world-temperature-monthly.html"}]
        </meofind-actions>
        """
        let actions = AIActionParser.parseSuggestions(from: raw)
        #expect(actions.count == 1)
        #expect(actions[0].op == .open)
        #expect(actions[0].path == "/Users/shisan/Downloads/world-temperature-monthly.html")

        let normalized = AIActionDSMLNormalizer.normalize(raw)
        #expect(normalized.contains("```meofind-actions"))
        #expect(!normalized.lowercased().contains("<meofind-actions>"))
        #expect(!normalized.lowercased().contains("</meofind-actions>"))

        let segments = AIStreamingContentPresenter.segments(from: raw)
        #expect(segments.contains { segment in
            if case .meofindActions(_, true) = segment { return true }
            return false
        })
    }

    @Test func normalizesIncompleteAngleBracketActionsWhileStreaming() {
        let partial = """
        先打开文件：
        <meofind-actions>
        [{"op":"open","url":"/tmp/a.html"}]
        """
        let normalized = AIActionDSMLNormalizer.normalize(partial)
        #expect(normalized.contains("```meofind-actions"))
        #expect(!normalized.contains("<meofind-actions>"))
        let segments = AIStreamingContentPresenter.segments(from: partial)
        #expect(segments.contains { segment in
            if case .meofindActions(_, false) = segment { return true }
            return false
        })
    }

    @Test func parsesDeepSeekDSMLMeofindActionsLeak() {
        // 网关把 DSML tool_calls 泄漏进 content（全角 ｜，DeepSeek V4 方言）。
        let fw = "｜DSML｜"
        let leaked = """
        <\(fw)calls><\(fw)invoke name="meofind-actions"><\(fw)parameter name="actions" string="false">[{"op":"write","path":"design-log.md","content":"# log\\n"}]</\(fw)parameter></\(fw)invoke></\(fw)calls>
        """
        let actions = AIActionParser.parseSuggestions(from: leaked)
        #expect(actions.count == 1)
        #expect(actions[0].op == .write)
        #expect(actions[0].path == "design-log.md")
        #expect(actions[0].content?.contains("# log") == true)

        let normalized = AIActionDSMLNormalizer.normalize(leaked)
        #expect(normalized.contains("```meofind-actions"))
        #expect(!normalized.contains(fw))
    }

    @Test func parsesASCIIPipeDSMLVariant() {
        let leaked = #"""
        <|DSML|tool_calls>
        <|DSML|invoke name="meofind-actions">
        <|DSML|parameter name="actions" string="false">[{"op":"mkdir","path":"sites"}]</|DSML|parameter>
        </|DSML|invoke>
        </|DSML|tool_calls>
        """#
        let actions = AIActionParser.parseSuggestions(from: leaked)
        #expect(actions.count == 1)
        #expect(actions[0].op == .mkdir)
        #expect(actions[0].path == "sites")
    }

    @Test func parsesDoublePipeDSMLVariantFromScreenshot() {
        // 截图实况：`<||DSML||calls>`（双竖线），且常无闭合标签。
        let leaked = #"""
        <||DSML||calls><||DSML||invoke name="meofind-actions"><||DSML||parameter name="actions" string="false">[{"op":"write","path":"/tmp/design-log.md","content":"# 设计记录\n"}]
        """#
        let actions = AIActionParser.parseSuggestions(from: leaked)
        #expect(actions.count == 1)
        #expect(actions[0].op == .write)
        #expect(actions[0].path == "/tmp/design-log.md")

        let normalized = AIActionDSMLNormalizer.normalize(leaked)
        #expect(normalized.contains("```meofind-actions"))
        #expect(!normalized.uppercased().contains("DSML"))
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

    @Test func parsesExpandedFileManagementOpsAndAliases() {
        let markdown = """
        ```meofind-actions
        [
          {"op":"copy","from":"a.txt","to":"b/a.txt"},
          {"op":"duplicate","path":"a.txt"},
          {"op":"trash","path":"old.txt"},
          {"op":"tag","path":"doc.pdf","tags":["合同","重要"]},
          {"op":"untag","path":"doc.pdf","tags":["临时"]},
          {"op":"compress","paths":["a.txt","b.txt"],"to":"bundle.zip"},
          {"op":"unzip","path":"bundle.zip","to":"out"},
          {"op":"cd","path":"/tmp/demo"},
          {"op":"select","paths":["/tmp/demo/a.txt","/tmp/demo/b.txt"]},
          {"op":"reveal_in_finder","path":"/tmp/demo/a.txt"}
        ]
        ```
        """
        let actions = AIActionParser.parseSuggestions(from: markdown)
        #expect(actions.count == 10)
        #expect(actions[0].op == .copy)
        #expect(actions[1].op == .duplicate)
        #expect(actions[2].op == .trash)
        #expect(actions[3].op == .tag)
        #expect(actions[3].tags == ["合同", "重要"])
        #expect(actions[4].op == .untag)
        #expect(actions[5].op == .archive)
        #expect(actions[5].paths == ["a.txt", "b.txt"])
        #expect(actions[5].to == "bundle.zip")
        #expect(actions[6].op == .extract)
        #expect(actions[7].op == .navigate)
        #expect(actions[8].op == .select)
        #expect(actions[8].paths?.count == 2)
        #expect(actions[9].op == .reveal)
    }
}

struct AIActionCatalogTests {
    @Test func coversAllSupportedOps() {
        let catalogOps = Set(AIActionCatalog.entries.map(\.op))
        let supported = Set(AIFileActionSuggestion.Op.supportedCases)
        #expect(catalogOps == supported)
        for entry in AIActionCatalog.entries {
            #expect(entry.isDestructive == AIFileActionSuggestion(op: entry.op).isDestructive)
            #expect(!entry.fields.isEmpty)
            #expect(!AIActionCatalog.summary(for: entry.op).hasPrefix("ai.actions.catalog."))
        }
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

    @MainActor
    @Test func copiesAndDuplicatesUnderCwd() throws {
        let fm = FileManager.default
        let cwd = fm.temporaryDirectory
            .appendingPathComponent("meofind-ai-copy-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: cwd, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: cwd) }

        let source = cwd.appendingPathComponent("a.txt")
        try "hello\n".write(to: source, atomically: true, encoding: .utf8)
        try fm.createDirectory(at: cwd.appendingPathComponent("backup"), withIntermediateDirectories: true)

        let copyResult = AIActionApplier.execute(
            [AIFileActionSuggestion(op: .copy, from: "a.txt", to: "backup")],
            cwd: cwd.path
        )
        #expect(copyResult.first?.status == .applied)
        #expect(fm.fileExists(atPath: cwd.appendingPathComponent("backup/a.txt").path))

        let dupResult = AIActionApplier.execute(
            [AIFileActionSuggestion(op: .duplicate, path: "a.txt")],
            cwd: cwd.path
        )
        #expect(dupResult.first?.status == .applied)
        #expect(fm.fileExists(atPath: cwd.appendingPathComponent("a copy.txt").path))

        let conflict = AIActionApplier.execute(
            [AIFileActionSuggestion(op: .copy, from: "a.txt", to: "backup/a.txt")],
            cwd: cwd.path
        )
        guard case .failed = conflict.first?.status else {
            return #expect(Bool(false), "expected copy conflict failure")
        }
    }

    @MainActor
    @Test func mkdirThenTrash() throws {
        let fm = FileManager.default
        let cwd = fm.temporaryDirectory
            .appendingPathComponent("meofind-ai-trash-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: cwd, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: cwd) }

        let mkdir = AIActionApplier.execute(
            [AIFileActionSuggestion(op: .mkdir, path: "nested/dir")],
            cwd: cwd.path
        )
        #expect(mkdir.first?.status == .applied)

        let file = cwd.appendingPathComponent("nested/dir/x.txt")
        try "x".write(to: file, atomically: true, encoding: .utf8)
        let trash = AIActionApplier.execute(
            [AIFileActionSuggestion(op: .trash, path: "nested/dir/x.txt")],
            cwd: cwd.path
        )
        #expect(trash.first?.status == .applied)
        #expect(!fm.fileExists(atPath: file.path))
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

struct AILocalOpenRouteTests {
    @MainActor
    @Test func previewableHTMLOpensInPreviewNotExternally() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory
            .appendingPathComponent("meofind-ai-open-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let html = dir.appendingPathComponent("chart.html")
        try "<html><body>ok</body></html>\n".write(to: html, atomically: true, encoding: .utf8)

        let route = AIActionApplier.localOpenRoute(for: html)
        guard case .openInPreview(let path) = route else {
            return #expect(Bool(false), "expected openInPreview, got \(route)")
        }
        #expect(path == (html.path as NSString).standardizingPath)
    }

    @MainActor
    @Test func directoryUsesNavigate() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory
            .appendingPathComponent("meofind-ai-open-dir-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let route = AIActionApplier.localOpenRoute(for: dir)
        guard case .navigateDirectory(let path) = route else {
            return #expect(Bool(false), "expected navigateDirectory, got \(route)")
        }
        #expect(path == (dir.path as NSString).standardizingPath)
    }

    @MainActor
    @Test func openInPreviewNotificationCarriesPath() {
        let note = Notification(
            name: .aiActionOpenInPreview,
            object: nil,
            userInfo: ["path": "/tmp/chart.html"]
        )
        #expect(AIActionNavigationBridge.path(from: note) == "/tmp/chart.html")
    }
}

struct AIAutoApplyEligibilityTests {
    @MainActor
    @Test func allowAutoApplyClearsPrematureAttemptedMark() {
        let chat = AIChatController.makeWindowScoped()
        let messageID = UUID()
        // 模拟面板 onAppear / abandonHistorical 在流式结束前把消息标成 attempted。
        chat.markActionApplyAttempted(for: messageID)
        #expect(!chat.isEligibleForAutoApply(messageID: messageID))

        chat.allowAutoApply(for: messageID)
        #expect(chat.isEligibleForAutoApply(messageID: messageID))
        #expect(chat.autoApplySignal > 0)
    }

    @MainActor
    @Test func reopenAutoApplyForUserToggleRestoresEligibility() {
        let chat = AIChatController.makeWindowScoped()
        let messageID = UUID()
        chat.markActionApplyAttempted(for: messageID)
        chat.reopenAutoApplyForUserToggle(messageID: messageID)
        #expect(chat.isEligibleForAutoApply(messageID: messageID))
    }
}

struct AIFileOpOverwriteTests {
    @MainActor
    @Test func writeOverwriteAllowedWithoutApproval() async throws {
        let fm = FileManager.default
        let cwd = fm.temporaryDirectory
            .appendingPathComponent("meofind-ai-overwrite-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: cwd, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: cwd) }

        let target = cwd.appendingPathComponent("chart.html")
        try "old".write(to: target, atomically: true, encoding: .utf8)

        let chat = AIChatController.makeWindowScoped()
        chat.requireFileOpApproval = false

        let suggestion = AIFileActionSuggestion(
            op: .write,
            path: "chart.html",
            content: "new-content\n"
        )
        let results = await AIActionApplier.executeSequentially(
            [suggestion],
            cwd: cwd.path,
            chat: chat
        )
        #expect(results.first?.status == .applied)
        let written = try String(contentsOf: target, encoding: .utf8)
        #expect(written == "new-content\n")
        #expect(chat.pendingFileOpConfirmation == nil)
    }

    @MainActor
    @Test func resolveFileOpConfirmationResumesWaiter() async {
        let chat = AIChatController.makeWindowScoped()
        let task = Task { @MainActor in
            await chat.awaitFileOpConfirmation(
                kind: .overwrite,
                fileName: "a.html",
                path: "/tmp/a.html",
                relatedAssistantMessageID: nil
            )
        }
        // 等 pending 挂上
        for _ in 0..<20 {
            if chat.pendingFileOpConfirmation != nil { break }
            await Task.yield()
        }
        #expect(chat.pendingFileOpConfirmation != nil)
        chat.resolveFileOpConfirmation(true)
        let allowed = await task.value
        #expect(allowed == true)
        #expect(chat.pendingFileOpConfirmation == nil)
    }
}
