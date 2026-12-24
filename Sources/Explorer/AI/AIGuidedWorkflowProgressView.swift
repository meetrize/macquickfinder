import SwiftUI

/// 引导式流程：规划确认卡 + 节点轨道（窄宽降级为垂直时间线）。
struct AIGuidedWorkflowProgressView: View {
    @EnvironmentObject private var chat: AIChatController
    var cwd: String = ""
    var selectedPaths: [String] = []

    var body: some View {
        if let run = chat.activeGuidedWorkflowRun {
            VStack(alignment: .leading, spacing: 8) {
                header(run: run)
                if chat.isPlanningGuidedWorkflow || run.phase == .planning {
                    planningRow
                } else if run.phase == .awaitingUserConfirm, let definition = run.definition {
                    confirmCard(definition: definition, run: run)
                } else if let definition = run.definition {
                    nodeTrack(definition: definition, run: run)
                    if run.phase == .completed {
                        Text(L10n.AI.Workflow.statusCompleted)
                            .font(.system(size: 10))
                            .foregroundStyle(.green)
                        if chat.workflowSavePromptVisible {
                            saveRulePrompt
                        }
                    } else if run.phase == .exhausted {
                        Text(L10n.AI.Workflow.statusExhausted)
                            .font(.system(size: 10))
                            .foregroundStyle(.orange)
                    }
                }
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.9))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
        }
    }

    private func header(run: AIGuidedWorkflowRun) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "point.3.connected.trianglepath.dotted")
                .font(.system(size: 11, weight: .semibold))
            Text(L10n.AI.Workflow.progressTitle)
                .font(.system(size: 11, weight: .semibold))
            if let source = run.planSource {
                Text("·")
                    .foregroundStyle(.secondary)
                Text(sourceLabel(source))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if let plan = chat.activeAcceptancePlan {
                Text(L10n.AI.Acceptance.roundLabel(plan.round, plan.maxRounds))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            Button {
                chat.clearAcceptancePlan()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(L10n.AI.Acceptance.dismissProgress)
        }
    }

    private var planningRow: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text(L10n.AI.Workflow.planningInProgress)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    private func confirmCard(definition: AIWorkflowDefinition, run: AIGuidedWorkflowRun) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(definition.title)
                .font(.system(size: 12, weight: .semibold))
            Text(definition.goal)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(3)
            if chat.workflowRuleMatches.count > 1 {
                ruleMatchPicker
            }
            nodeTrack(definition: definition, run: run)
            HStack(spacing: 8) {
                Button(L10n.AI.Workflow.confirmExecute) {
                    chat.confirmGuidedWorkflowPlan(cwd: cwd, selectedPaths: selectedPaths)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                Button(L10n.AI.Workflow.replanOnline) {
                    chat.replanGuidedWorkflow(cwd: cwd, selectedPaths: selectedPaths)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }

    private var ruleMatchPicker: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.AI.Workflow.ruleCandidates)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(chat.workflowRuleMatches) { match in
                        let selected = chat.selectedWorkflowRuleMatchID == match.id
                        Button {
                            chat.selectWorkflowRuleMatch(id: match.id)
                        } label: {
                            Text(match.rule.title)
                                .font(.system(size: 10, weight: selected ? .semibold : .regular))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(selected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func nodeTrack(definition: AIWorkflowDefinition, run: AIGuidedWorkflowRun) -> some View {
        ViewThatFits(in: .horizontal) {
            horizontalNodes(definition: definition, run: run)
            verticalNodes(definition: definition, run: run)
        }
    }

    private func horizontalNodes(definition: AIWorkflowDefinition, run: AIGuidedWorkflowRun) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(Array(definition.nodes.enumerated()), id: \.element.id) { index, node in
                    nodeChip(node: node, status: run.nodeStatuses[node.id] ?? .pending, run: run)
                    if index < definition.nodes.count - 1 {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 4)
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func verticalNodes(definition: AIWorkflowDefinition, run: AIGuidedWorkflowRun) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(definition.nodes) { node in
                HStack(spacing: 6) {
                    statusDot(run.nodeStatuses[node.id] ?? .pending)
                    Text(node.title)
                        .font(.system(size: 11))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if node.kind == .humanGate || node.verify.type == .human,
                       run.nodeStatuses[node.id] == .verifying || run.nodeStatuses[node.id] == .ready {
                        Button(L10n.AI.Workflow.confirmHumanGate) {
                            chat.confirmGuidedWorkflowHumanGate(nodeID: node.id)
                        }
                        .controlSize(.mini)
                    }
                }
            }
        }
    }

    private func nodeChip(node: AIWorkflowNode, status: AIWorkflowNodeStatus, run: AIGuidedWorkflowRun) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                statusDot(status)
                Text(node.title)
                    .font(.system(size: 10, weight: status == .running || status == .verifying ? .semibold : .regular))
                    .lineLimit(1)
            }
            if node.kind == .humanGate || node.verify.type == .human,
               status == .verifying || status == .ready {
                Button(L10n.AI.Workflow.confirmHumanGate) {
                    chat.confirmGuidedWorkflowHumanGate(nodeID: node.id)
                }
                .controlSize(.mini)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(statusFill(status))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(statusBorder(status), lineWidth: run.currentNodeID == node.id ? 1.5 : 0.5)
        )
        .help("\(node.kind.rawValue) · \(status.rawValue)")
    }

    private func statusDot(_ status: AIWorkflowNodeStatus) -> some View {
        Image(systemName: statusSymbol(status))
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(statusColor(status))
    }

    private func statusSymbol(_ status: AIWorkflowNodeStatus) -> String {
        switch status {
        case .pending: return "circle"
        case .ready: return "circle.dotted"
        case .running: return "arrow.triangle.2.circlepath"
        case .verifying: return "magnifyingglass"
        case .passed: return "checkmark.circle.fill"
        case .failed: return "xmark.circle.fill"
        case .skipped: return "minus.circle"
        case .blocked: return "hand.raised.fill"
        }
    }

    private func statusColor(_ status: AIWorkflowNodeStatus) -> Color {
        switch status {
        case .pending: return .secondary
        case .ready: return .accentColor.opacity(0.85)
        case .running: return .blue
        case .verifying: return .orange
        case .passed: return .green
        case .failed, .blocked: return .red
        case .skipped: return .secondary
        }
    }

    private func statusFill(_ status: AIWorkflowNodeStatus) -> Color {
        switch status {
        case .passed: return Color.green.opacity(0.12)
        case .failed, .blocked: return Color.red.opacity(0.12)
        case .running: return Color.blue.opacity(0.10)
        case .verifying: return Color.orange.opacity(0.12)
        case .ready: return Color.accentColor.opacity(0.08)
        default: return Color.primary.opacity(0.04)
        }
    }

    private func statusBorder(_ status: AIWorkflowNodeStatus) -> Color {
        statusColor(status).opacity(0.45)
    }

    private var saveRulePrompt: some View {
        HStack(spacing: 8) {
            Text(L10n.AI.Workflow.saveRulePrompt)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Button(L10n.AI.Workflow.saveRuleAction) {
                _ = chat.saveCurrentWorkflowAsRule()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.mini)
            Button(L10n.AI.Workflow.dismissSaveRule) {
                chat.dismissWorkflowSavePrompt()
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
        .padding(.top, 2)
    }

    private func sourceLabel(_ source: String) -> String {
        switch source {
        case "online", "online_retry":
            return L10n.AI.Workflow.sourceOnline
        case "builtin_fallback":
            return L10n.AI.Workflow.sourceBuiltin
        default:
            if source.hasPrefix("rule:") {
                return L10n.AI.Workflow.sourceRule
            }
            return source
        }
    }
}
