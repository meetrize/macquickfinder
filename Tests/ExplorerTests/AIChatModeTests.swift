import Foundation
import Testing
@testable import Explorer

struct AIChatModeTests {
    @Test func spreadsheetAttachmentSuggestsAnalyzeFromAsk() {
        let attachment = AIPendingAttachment(
            path: "/tmp/demo.xlsx",
            displayName: "demo.xlsx",
            kind: .spreadsheet
        )
        let suggestion = AIModeAdvisor.suggest(
            current: .ask,
            prompt: "总结一下这个表",
            attachments: [attachment]
        )
        #expect(suggestion?.recommended == .analyze)
    }

    @Test func imageAttachmentSuggestsVision() {
        let attachment = AIPendingAttachment(
            path: "/tmp/shot.png",
            displayName: "shot.png",
            kind: .image
        )
        let suggestion = AIModeAdvisor.suggest(
            current: .ask,
            prompt: "图里有什么",
            attachments: [attachment]
        )
        #expect(suggestion?.recommended == .vision)
    }

    @Test func matchingModeReturnsNil() {
        let attachment = AIPendingAttachment(
            path: "/tmp/demo.xlsx",
            displayName: "demo.xlsx",
            kind: .spreadsheet
        )
        let suggestion = AIModeAdvisor.suggest(
            current: .analyze,
            prompt: "读表",
            attachments: [attachment]
        )
        #expect(suggestion == nil)
    }

    @Test func renamePromptSuggestsCode() {
        let suggestion = AIModeAdvisor.suggest(
            current: .ask,
            prompt: "/rename 批量重命名这些文件",
            attachments: []
        )
        #expect(suggestion?.recommended == .code)
    }

    @Test func webpageDeliverySuggestsWorkflow() {
        let suggestion = AIModeAdvisor.suggest(
            current: .ask,
            prompt: "写一个网页展示本地 JSON 数据",
            attachments: []
        )
        #expect(suggestion?.recommended == .workflow)
        #expect(suggestion?.reason == L10n.AI.Mode.reasonWorkflow)
    }

    @Test func matchingWorkflowReturnsNil() {
        let suggestion = AIModeAdvisor.suggest(
            current: .workflow,
            prompt: "做一个网站首页",
            attachments: []
        )
        #expect(suggestion == nil)
    }

    @Test func modeSlotsMapAsExpected() {
        #expect(AIChatMode.ask.preferredSlot == .global)
        #expect(AIChatMode.analyze.preferredSlot == .longContext)
        #expect(AIChatMode.vision.preferredSlot == .vision)
        #expect(AIChatMode.code.preferredSlot == .code)
        #expect(AIChatMode.longContext.preferredSlot == .longContext)
        #expect(AIChatMode.workflow.preferredSlot == .code)
        #expect(AIChatMode.allCases.contains(.workflow))
    }
}
