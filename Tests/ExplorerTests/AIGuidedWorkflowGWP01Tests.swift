import Foundation
import Testing
@testable import Explorer

@MainActor
struct AIGuidedWorkflowGWP01Tests {
    private func makeChat() throws -> AIChatController {
        let stamp = UUID().uuidString
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("GWP01-\(stamp)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let sessions = AISessionStore(storageURL: root.appendingPathComponent("sessions.json"))
        let suite = "GWP01.\(stamp)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let providers = AIProviderStore(
            defaultsStore: defaults,
            storageURL: root.appendingPathComponent("providers.json")
        )
        let skills = SkillStore(rootURL: root.appendingPathComponent("skills", isDirectory: true))
        let web = WebResearchStore(supportDirectory: root.appendingPathComponent("webresearch", isDirectory: true))
        return AIChatController(
            sessions: sessions,
            providers: providers,
            skills: skills,
            webResearch: web,
            bootstrap: .none
        )
    }

    @Test func workflowModeForcesAcceptanceWhenGlobalOff() throws {
        let chat = try makeChat()
        chat.taskAcceptanceEnabled = false
        chat.setChatMode(.ask)
        #expect(!chat.isTaskAcceptanceEffectivelyEnabled)

        chat.setChatMode(.workflow)
        #expect(chat.isTaskAcceptanceEffectivelyEnabled)

        chat.beginGuidedWorkflowRunIfNeeded(goalHint: "写一个网页")
        #expect(chat.activeGuidedWorkflowRun != nil)
        #expect(chat.activeGuidedWorkflowRun?.goalHint == "写一个网页")

        // 切回对话后，只要 Run 仍在，仍强制验收，直到 clear。
        chat.setChatMode(.ask)
        #expect(chat.isTaskAcceptanceEffectivelyEnabled)

        chat.clearAcceptancePlan()
        #expect(chat.activeGuidedWorkflowRun == nil)
        #expect(!chat.isTaskAcceptanceEffectivelyEnabled)
    }

    @Test func beginGuidedWorkflowIgnoredOutsideWorkflowMode() throws {
        let chat = try makeChat()
        chat.setChatMode(.ask)
        chat.beginGuidedWorkflowRunIfNeeded(goalHint: "闲聊")
        #expect(chat.activeGuidedWorkflowRun == nil)
    }

    @Test func workflowTitlesNotKeys() {
        #expect(AIChatMode.workflow.title != "ai.mode.workflow")
        #expect(AIChatMode.workflow.subtitle != "ai.mode.workflow_subtitle")
        #expect(AIChatMode.workflow.systemImage == "point.3.connected.trianglepath.dotted")
    }
}
