import Foundation
import Testing
@testable import Explorer

struct AIGuidedWorkflowDeliverableEditTests {
    @Test func mergeAndResolveDeliverablePaths() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("gwp-deliv-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let html = dir.appendingPathComponent("index.html")
        try "<html>ok</html>".write(to: html, atomically: true, encoding: .utf8)

        var run = AIGuidedWorkflowRun(phase: .awaitingAdvance, advanceMode: .manual)
        run.applyDefinition(
            AIWorkflowBuiltinTemplates.webLocalHTML(goal: "g"),
            source: "builtin"
        )
        run.mergeDeliverablePaths(nodeId: "implement", paths: [html.path])
        run.upsertTrace(nodeId: "implement") { trace in
            trace.lastEvidenceExcerpt = "wrote \(html.path)"
        }
        let resolved = run.resolvedDeliverablePaths(for: "implement")
        #expect(resolved.contains(html.path))
    }

    @Test func saveAndLoadEditableFile() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("gwp-edit-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let css = dir.appendingPathComponent("a.css")
        try "body{}".write(to: css, atomically: true, encoding: .utf8)

        #expect(AIWorkflowNodeTrace.isEditableDeliverable(path: css.path))
        try AIGuidedWorkflowDeliverableIO.saveText("body{color:red}", to: css.path)
        let loaded = AIGuidedWorkflowDeliverableIO.loadText(at: css.path)
        #expect(loaded == "body{color:red}")
    }

    @Test func editedOutcomeTextRoundTripInTrace() throws {
        var run = AIGuidedWorkflowRun(phase: .awaitingAdvance)
        run.applyDefinition(
            AIWorkflowBuiltinTemplates.webLocalHTML(goal: "g"),
            source: "builtin"
        )
        run.recordEditedOutcomeText(nodeId: "analyze", text: "完整分析稿\n第二段")
        #expect(run.traces["analyze"]?.editedOutcomeText?.contains("完整分析稿") == true)
        #expect(run.traces["analyze"]?.lastAssistantExcerpt?.contains("完整分析稿") == true)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(run)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(AIGuidedWorkflowRun.self, from: data)
        #expect(decoded.traces["analyze"]?.editedOutcomeText?.contains("第二段") == true)
    }

    @Test func continuePromptIncludesEditedOutcome() {
        var run = AIGuidedWorkflowRun(phase: .running)
        run.applyDefinition(
            AIWorkflowBuiltinTemplates.webLocalHTML(goal: "g"),
            source: "builtin"
        )
        run.notePassed(nodeID: "analyze")
        run.recordEditedOutcomeText(nodeId: "analyze", text: "用户改过的分析全文")
        let prompt = AIGuidedWorkflowPromptBuilder.continuePrompt(
            run: run,
            nodeID: "implement",
            preamble: "P"
        )
        #expect(prompt.contains("User-edited deliverable"))
        #expect(prompt.contains("用户改过的分析全文"))
    }
}
