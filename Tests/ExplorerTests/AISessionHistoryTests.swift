import Foundation
import Testing
@testable import Explorer

@MainActor
struct AISessionHistoryTests {
    @Test func filtersByTitleSourceAndMessage() {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AIHist-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("ai-sessions.json")
        let store = AISessionStore(storageURL: url)

        var a = store.createSession(title: "Weekly report", sourceTag: "interactive")
        a.messages.append(AIChatMessage(role: .user, content: "summarize sales"))
        store.upsert(a)

        _ = store.createSession(title: "Rename photos", sourceTag: "snippet:AI · 总结选中文件")
        _ = store.createSession(title: "default", sourceTag: "cli-fallback")

        #expect(store.sessionsMatching("weekly").count == 1)
        #expect(store.sessionsMatching("snippet").count == 1)
        #expect(store.sessionsMatching("sales").count == 1)
        #expect(store.sessionsMatching("fallback").count == 1)
        #expect(store.sessionsMatching("").count == 3)
    }

    @Test func pinRenameAndDelete() {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AIHist2-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = AISessionStore(storageURL: dir.appendingPathComponent("ai-sessions.json"))
        let session = store.createSession(title: "Temp", sourceTag: "cli")
        store.setPinned(id: session.id, pinned: true)
        store.renameSession(id: session.id, title: "Pinned CLI")
        #expect(store.session(id: session.id)?.pinned == true)
        #expect(store.session(id: session.id)?.title == "Pinned CLI")
        store.deleteSession(id: session.id)
        #expect(store.session(id: session.id) == nil)
    }

    @Test func sourceTagLabels() {
        #expect(AISourceTagDisplay.label(for: "interactive") != "interactive")
        #expect(AISourceTagDisplay.label(for: "snippet:Demo").contains("Demo")
            || AISourceTagDisplay.label(for: "snippet:Demo").contains("Snippet"))
        #expect(!AISourceTagDisplay.label(for: "cli-fallback").isEmpty)
    }
}
