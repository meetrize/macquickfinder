import AppKit
import SwiftUI

/// Deep 研究结果：结论 / 已验证 / 未验证 / 来源。
struct AIDeepResearchResultView: View {
    let packet: DeepResearchPacket
    var onContinueWithAnswer: (() -> Void)?

    @State private var showVerified = true
    @State private var showUnverified = true
    @State private var showSources = true
    @State private var showTrace = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.AI.WebResearch.deepResultTitle)
                .font(.system(size: 11, weight: .semibold))

            if packet.answer.isEmpty {
                Text(L10n.AI.WebResearch.deepResultEmpty)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } else {
                Text(packet.answer)
                    .font(.system(size: 12))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text(packet.verificationNote)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            disclosure(
                title: L10n.AI.WebResearch.deepVerified,
                count: packet.verifiedClaims.count,
                isOn: $showVerified
            ) {
                claimList(packet.verifiedClaims)
            }

            disclosure(
                title: L10n.AI.WebResearch.deepUnverified,
                count: packet.unverifiedClaims.count,
                isOn: $showUnverified
            ) {
                claimList(packet.unverifiedClaims)
            }

            disclosure(
                title: L10n.AI.WebResearch.sources,
                count: packet.sources.count,
                isOn: $showSources
            ) {
                ForEach(packet.sources.prefix(12)) { source in
                    Button {
                        if let url = URL(string: source.url) {
                            NSWorkspace.shared.open(url)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(source.title.isEmpty ? source.url : source.title)
                                .font(.system(size: 11))
                                .lineLimit(1)
                            Text(source.url)
                                .font(.system(size: 9))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }

            if let trace = packet.trace, !trace.isEmpty {
                disclosure(
                    title: L10n.AI.WebResearch.deepTrace,
                    count: nil,
                    isOn: $showTrace
                ) {
                    Text(trace)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .lineLimit(20)
                }
            }

            if onContinueWithAnswer != nil, !packet.answer.isEmpty {
                Button(L10n.AI.WebResearch.deepContinue) {
                    onContinueWithAnswer?()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
    }

    @ViewBuilder
    private func disclosure<Content: View>(
        title: String,
        count: Int?,
        isOn: Binding<Bool>,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        DisclosureGroup(isExpanded: isOn) {
            content()
        } label: {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                if let count {
                    Text("(\(count))")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private func claimList(_ claims: [String]) -> some View {
        if claims.isEmpty {
            Text("—")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(claims.enumerated()), id: \.offset) { _, claim in
                    Text("• \(claim)")
                        .font(.system(size: 11))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
