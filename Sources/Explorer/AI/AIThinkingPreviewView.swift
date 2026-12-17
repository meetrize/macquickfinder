import SwiftUI

/// 流式思考预览：限高、纯文本、默认折叠高度内滚动，避免大块 Markdown 占用内存。
struct AIThinkingPreviewView: View {
    let text: String
    let isLive: Bool
    var startedAt: Date?

    @State private var expanded = true
    @State private var elapsedSeconds = 0

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            ScrollView {
                Text(text)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(maxHeight: 96)
        } label: {
            HStack(spacing: 6) {
                if isLive {
                    ProgressView()
                        .controlSize(.mini)
                }
                Image(systemName: "sparkles")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Text(isLive ? L10n.AI.Chat.thinkingLive : L10n.AI.Chat.thinkingDone)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                if isLive, elapsedSeconds > 0 {
                    Text(L10n.AI.Chat.thinkingElapsed(elapsedSeconds))
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
        .onAppear { refreshElapsed() }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            guard isLive else { return }
            refreshElapsed()
        }
        .onChange(of: isLive) { live in
            if !live {
                expanded = false
            }
        }
    }

    private func refreshElapsed() {
        guard isLive, let startedAt else {
            elapsedSeconds = 0
            return
        }
        elapsedSeconds = max(0, Int(Date().timeIntervalSince(startedAt)))
    }
}

/// 尚无任何增量时的等待态（避免「只有转圈」）。
struct AIStreamingWaitingView: View {
    let startedAt: Date?
    @State private var elapsedSeconds = 0

    var body: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.AI.Chat.thinkingWaiting)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                if elapsedSeconds > 0 {
                    Text(L10n.AI.Chat.thinkingElapsed(elapsedSeconds))
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer(minLength: 0)
        }
        .onAppear { refreshElapsed() }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            refreshElapsed()
        }
    }

    private func refreshElapsed() {
        guard let startedAt else {
            elapsedSeconds = 0
            return
        }
        elapsedSeconds = max(0, Int(Date().timeIntervalSince(startedAt)))
    }
}
