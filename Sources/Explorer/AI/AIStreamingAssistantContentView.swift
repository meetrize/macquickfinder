import SwiftUI

/// 流式助手正文：Markdown 分段渲染；`meofind-actions` / `meofind-tools` 用卡片预览，不展示转义墙。
struct AIStreamingAssistantContentView: View {
    let content: String
    /// 仅在本气泡仍在流式生成时显示转圈；流结束后即使围栏未闭合也不应永久 ProgressView。
    var isStreaming: Bool = true

    var body: some View {
        let segments = AIStreamingContentPresenter.segments(from: content)
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                switch segment {
                case .markdown(let text):
                    AIMarkdownView(markdown: text)
                case .meofindActions(let body, let isComplete):
                    meofindActionsCard(body: body, isComplete: isComplete)
                case .meofindTools(let body, let isComplete):
                    meofindToolsCard(body: body, isComplete: isComplete)
                case .codeFence(let language, let body, let isComplete):
                    codeFenceCard(language: language, body: body, isComplete: isComplete)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func meofindActionsCard(body: String, isComplete: Bool) -> some View {
        let drafts = AIStreamingContentPresenter.actionDrafts(from: body)
        let showSpinner = isStreaming && !isComplete
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if showSpinner {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .font(.system(size: 12))
                }
                Text((isComplete || !isStreaming)
                     ? L10n.AI.Chat.streamingActionsReady
                     : L10n.AI.Chat.streamingActionsGenerating)
                    .font(.system(size: 11, weight: .semibold))
                Spacer(minLength: 0)
            }

            if drafts.isEmpty {
                Text(L10n.AI.Chat.streamingActionsWaitingJSON)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(drafts) { draft in
                    actionDraftRow(draft)
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.accentColor.opacity(0.08))
        )
    }

    @ViewBuilder
    private func actionDraftRow(_ draft: AIStreamingContentPresenter.ActionDraft) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(L10n.AI.Actions.opLabel(draft.op, done: draft.isParsedComplete))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(draft.isParsedComplete ? Color.green : Color.accentColor)
                if let path = draft.path, !path.isEmpty {
                    Text(path)
                        .font(.system(size: 11, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 0)
                if draft.contentCharCount > 0 {
                    Text(L10n.AI.Actions.bytesLabel(draft.contentCharCount))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }

            if !draft.contentPreview.isEmpty {
                Text(draft.contentPreview)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(6)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
    }

    @ViewBuilder
    private func meofindToolsCard(body: String, isComplete: Bool) -> some View {
        let drafts = AIStreamingContentPresenter.toolDrafts(from: body)
        let showSpinner = isStreaming && !isComplete
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if showSpinner {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "globe")
                        .foregroundStyle(Color.accentColor)
                        .font(.system(size: 12, weight: .semibold))
                }
                Text((isComplete || !isStreaming)
                     ? L10n.AI.Chat.streamingToolsReady
                     : L10n.AI.Chat.streamingToolsGenerating)
                    .font(.system(size: 11, weight: .semibold))
                Spacer(minLength: 0)
            }

            if drafts.isEmpty {
                if isStreaming {
                    Text(L10n.AI.Chat.streamingToolsWaiting)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            } else {
                ForEach(drafts) { draft in
                    toolDraftRow(draft)
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.accentColor.opacity(0.08))
        )
    }

    @ViewBuilder
    private func toolDraftRow(_ draft: AIStreamingContentPresenter.ToolDraft) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: toolSymbol(draft.tool))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 14, alignment: .center)
                .padding(.top, 1)
            Text(toolSummary(draft))
                .font(.system(size: 11))
                .foregroundStyle(.primary)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(6)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
    }

    private func toolSymbol(_ tool: AIToolName) -> String {
        switch tool {
        case .webSearch: return "magnifyingglass"
        case .webFetch: return "link"
        case .deepResearch: return "brain.head.profile"
        }
    }

    private func toolSummary(_ draft: AIStreamingContentPresenter.ToolDraft) -> String {
        let detail = draft.detail.trimmingCharacters(in: .whitespacesAndNewlines)
        switch draft.tool {
        case .webSearch:
            return detail.isEmpty
                ? L10n.AI.Chat.streamingToolsSearchFallback
                : L10n.AI.Chat.streamingToolsSearch(detail)
        case .webFetch:
            return detail.isEmpty
                ? L10n.AI.Chat.streamingToolsFetchFallback
                : L10n.AI.Chat.streamingToolsFetch(detail)
        case .deepResearch:
            return detail.isEmpty
                ? L10n.AI.Chat.streamingToolsDeepFallback
                : L10n.AI.Chat.streamingToolsDeep(detail)
        }
    }

    @ViewBuilder
    private func codeFenceCard(language: String, body: String, isComplete: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if isStreaming && !isComplete {
                    ProgressView()
                        .controlSize(.small)
                }
                Text(language.isEmpty
                     ? L10n.AI.Chat.streamingCodeBlock
                     : L10n.AI.Chat.streamingCodeBlockNamed(language))
                    .font(.system(size: 11, weight: .semibold))
                Spacer(minLength: 0)
                if !body.isEmpty {
                    Text(L10n.AI.Actions.bytesLabel(body.count))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }

            // 普通代码围栏：流式中也按真实换行展示（非 JSON 转义墙）。
            Text(body)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineLimit(isComplete ? nil : 16)
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
    }
}
