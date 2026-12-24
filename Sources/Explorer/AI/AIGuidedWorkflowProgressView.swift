import AppKit
import SwiftUI

/// 引导式流程：规划确认卡 + 节点轨道 + 节点详情（GWP-17）+ 失败条/暂停（GWP-18）。
struct AIGuidedWorkflowProgressView: View {
    @EnvironmentObject private var chat: AIChatController
    var cwd: String = ""
    var selectedPaths: [String] = []

    @State private var selectedNodeID: String?
    @State private var detailTab: DetailTab = .about
    @State private var amendmentDraft: String = ""
    @State private var selectedDeliverable: AIGuidedWorkflowDeliverableIO.Item = .outcomeText
    @State private var deliverableDraft: String = ""
    @State private var deliverableDirty = false
    @State private var deliverableEditable = true
    @State private var suppressDeliverableDirty = false

    private enum DetailTab: String, CaseIterable, Identifiable {
        case about, status, result
        var id: String { rawValue }

        var title: String {
            switch self {
            case .about: return L10n.AI.Workflow.detailTabAbout
            case .status: return L10n.AI.Workflow.detailTabStatus
            case .result: return L10n.AI.Workflow.detailTabResult
            }
        }
    }

    var body: some View {
        if let run = chat.activeGuidedWorkflowRun {
            VStack(alignment: .leading, spacing: 8) {
                header(run: run)
                if chat.isPlanningGuidedWorkflow || run.phase == .planning {
                    planningRow
                } else if run.phase == .awaitingUserConfirm, let definition = run.definition {
                    confirmCard(definition: definition, run: run)
                } else if let definition = run.definition {
                    controlBar(run: run)
                    nodeTrack(definition: definition, run: run)
                    failureBanner(run: run)
                    if run.phase == .awaitingAdvance {
                        awaitingAdvanceCard(run: run, definition: definition)
                    }
                    if let nodeID = selectedNodeID,
                       let node = definition.node(id: nodeID) {
                        nodeDetailCard(
                            node: node,
                            status: run.nodeStatuses[nodeID] ?? .pending,
                            trace: run.traces[nodeID],
                            run: run
                        )
                    }
                    if run.phase == .completed {
                        Text(L10n.AI.Workflow.statusCompleted)
                            .font(.system(size: 10))
                            .foregroundStyle(.green)
                        if chat.workflowSavePromptVisible {
                            saveRulePrompt(run: run)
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
            .onChange(of: run.id) { _ in
                selectedNodeID = nil
                amendmentDraft = ""
                resetDeliverableEditor(for: run)
            }
            .onChange(of: run.phase) { phase in
                if phase == .awaitingAdvance {
                    resetDeliverableEditor(for: run)
                }
            }
            .onAppear {
                if selectedNodeID == nil,
                   let failed = definitionFailedNodeID(run: run) {
                    selectedNodeID = failed
                    detailTab = .result
                }
                if run.phase == .awaitingAdvance {
                    resetDeliverableEditor(for: run)
                }
            }
        }
    }

    private func resetDeliverableEditor(for run: AIGuidedWorkflowRun) {
        let nodeID = run.awaitingAdvanceNodeID ?? run.lastPassedNodeID
        amendmentDraft = nodeID.flatMap { run.traces[$0]?.userAmendment } ?? ""
        let items = chat.guidedWorkflowDeliverableItems()
        let preferred = items.first(where: {
            if case .file = $0 { return true }
            return false
        }) ?? .outcomeText
        selectedDeliverable = preferred
        loadSelectedDeliverable()
    }

    private func loadSelectedDeliverable() {
        suppressDeliverableDirty = true
        defer { suppressDeliverableDirty = false }
        deliverableDirty = false
        switch selectedDeliverable {
        case .outcomeText:
            deliverableEditable = true
            deliverableDraft = chat.loadGuidedWorkflowDeliverable(.outcomeText) ?? ""
        case .file(let path):
            if AIWorkflowNodeTrace.isEditableDeliverable(path: path) {
                deliverableEditable = true
                deliverableDraft = chat.loadGuidedWorkflowDeliverable(.file(path)) ?? ""
            } else {
                deliverableEditable = false
                deliverableDraft = L10n.AI.Workflow.deliverableBinaryHint
            }
        }
    }

    @discardableResult
    private func saveSelectedDeliverableIfNeeded() -> Bool {
        guard deliverableDirty, deliverableEditable else { return true }
        if chat.saveGuidedWorkflowDeliverable(selectedDeliverable, content: deliverableDraft) {
            deliverableDirty = false
            return true
        }
        return false
    }

    private func definitionFailedNodeID(run: AIGuidedWorkflowRun) -> String? {
        run.definition?.nodes.first(where: {
            run.nodeStatuses[$0.id] == .failed
        })?.id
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

    private func controlBar(run: AIGuidedWorkflowRun) -> some View {
        HStack(spacing: 8) {
            Picker("", selection: Binding(
                get: { run.advanceMode },
                set: { chat.setGuidedWorkflowAdvanceMode($0) }
            )) {
                Text(L10n.AI.Workflow.advanceModeAutomatic).tag(AIWorkflowAdvanceMode.automatic)
                Text(L10n.AI.Workflow.advanceModeManual).tag(AIWorkflowAdvanceMode.manual)
            }
            .pickerStyle(.segmented)
            .controlSize(.mini)
            .frame(maxWidth: 200)
            .disabled(chat.isStreaming)

            if run.advanceMode == .manual || run.phase == .awaitingAdvance {
                Text(L10n.AI.Workflow.pausedBanner)
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                    .lineLimit(1)
            }

            if run.advanceMode == .manual,
               run.phase == .running || run.phase == .verifying || run.phase == .repairLoop
                || run.phase == .awaitingAdvance {
                Button(L10n.AI.Workflow.resumeAuto) {
                    chat.resumeGuidedWorkflowAutoContinue(cwd: cwd, selectedPaths: selectedPaths)
                }
                .controlSize(.mini)
                .buttonStyle(.bordered)
                .disabled(chat.isStreaming)
            } else if run.advanceMode == .automatic,
                      run.phase == .running || run.phase == .verifying || run.phase == .repairLoop {
                Button(L10n.AI.Workflow.pauseAuto) {
                    chat.pauseGuidedWorkflowAutoContinue()
                }
                .controlSize(.mini)
                .buttonStyle(.bordered)
            }
            Spacer(minLength: 0)
        }
    }

    private func awaitingAdvanceCard(run: AIGuidedWorkflowRun, definition: AIWorkflowDefinition) -> some View {
        let gateID = run.awaitingAdvanceNodeID ?? run.lastPassedNodeID
        let node = gateID.flatMap { definition.node(id: $0) }
        let nextID = run.currentNodeID ?? run.firstReadyNodeID
        let nextTitle = nextID.flatMap { definition.node(id: $0)?.title } ?? nextID
        let items = chat.guidedWorkflowDeliverableItems()
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "hand.raised.fill")
                    .foregroundStyle(.orange)
                    .font(.system(size: 11))
                Text(L10n.AI.Workflow.awaitingAdvanceTitle)
                    .font(.system(size: 11, weight: .semibold))
                Spacer(minLength: 0)
                if let title = node?.title {
                    Text(title)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Text(L10n.AI.Workflow.deliverablePickerLabel)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
            Picker("", selection: Binding(
                get: { selectedDeliverable },
                set: { newValue in
                    if deliverableDirty, deliverableEditable {
                        _ = saveSelectedDeliverableIfNeeded()
                    }
                    selectedDeliverable = newValue
                    loadSelectedDeliverable()
                }
            )) {
                ForEach(items) { item in
                    Text(deliverableTitle(item)).tag(item)
                }
            }
            .labelsHidden()
            .disabled(chat.isStreaming)

            Text(L10n.AI.Workflow.deliverableContentLabel)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
            ZStack(alignment: .topLeading) {
                TextEditor(text: $deliverableDraft)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(minHeight: 140, maxHeight: 280)
                    .disabled(chat.isStreaming || !deliverableEditable)
                    .onChange(of: deliverableDraft) { _ in
                        if !suppressDeliverableDirty {
                            deliverableDirty = true
                        }
                    }
                FieldEditorTextEditingKeyMonitor()
                    .frame(width: 0, height: 0)
            }
            .padding(4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color(nsColor: .textBackgroundColor))
            )

            if deliverableDirty {
                Text(L10n.AI.Workflow.deliverableUnsaved)
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
            }

            Text(L10n.AI.Workflow.amendmentLabel)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
            ZStack(alignment: .topLeading) {
                TextEditor(text: $amendmentDraft)
                    .font(.system(size: 11))
                    .frame(minHeight: 40, maxHeight: 72)
                    .disabled(chat.isStreaming)
                    .onChange(of: amendmentDraft) { value in
                        chat.updateGuidedWorkflowAmendment(value)
                    }
                FieldEditorTextEditingKeyMonitor()
                    .frame(width: 0, height: 0)
            }
            .padding(4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color(nsColor: .textBackgroundColor))
            )

            if let nextTitle {
                Text(L10n.AI.Workflow.nextNodeHint(nextTitle))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Button(L10n.AI.Workflow.saveDeliverable) {
                    _ = saveSelectedDeliverableIfNeeded()
                }
                .controlSize(.mini)
                .buttonStyle(.bordered)
                .disabled(chat.isStreaming || !deliverableDirty || !deliverableEditable)
                Button(L10n.AI.Workflow.openDeliverables) {
                    chat.revealGuidedWorkflowDeliverables()
                }
                .controlSize(.mini)
                .buttonStyle(.bordered)
                Button(L10n.AI.Workflow.refreshEvidence) {
                    chat.refreshGuidedWorkflowEvidence()
                }
                .controlSize(.mini)
                .buttonStyle(.bordered)
                Spacer(minLength: 0)
                Button(L10n.AI.Workflow.advanceNext) {
                    chat.advanceGuidedWorkflowToNextNode(
                        amendment: amendmentDraft,
                        pendingDeliverable: selectedDeliverable,
                        pendingContent: deliverableEditable ? deliverableDraft : nil,
                        cwd: cwd,
                        selectedPaths: selectedPaths
                    )
                    deliverableDirty = false
                }
                .controlSize(.mini)
                .buttonStyle(.borderedProminent)
                .disabled(chat.isStreaming)
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.orange.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.35), lineWidth: 1)
        )
    }

    private func deliverableTitle(_ item: AIGuidedWorkflowDeliverableIO.Item) -> String {
        switch item {
        case .outcomeText:
            return L10n.AI.Workflow.deliverableOutcomeText
        case .file(let path):
            return (path as NSString).lastPathComponent
        }
    }

    @ViewBuilder
    private func failureBanner(run: AIGuidedWorkflowRun) -> some View {
        if let nodeID = run.definition?.nodes.first(where: { run.nodeStatuses[$0.id] == .failed })?.id {
            let reason = run.traces[nodeID]?.lastJudgeReason
                ?? run.traces[nodeID]?.lastCheckResults.first(where: { $0.verdict == "failed" })?.detail
                ?? nodeID
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .font(.system(size: 10))
                Text(L10n.AI.Workflow.failureBanner(reason))
                    .font(.system(size: 10))
                    .foregroundStyle(.red)
                    .lineLimit(3)
                Spacer(minLength: 0)
                Button(L10n.AI.Workflow.forcePass) {
                    chat.forcePassGuidedWorkflowNode(nodeID: nodeID, cwd: cwd, selectedPaths: selectedPaths)
                }
                .controlSize(.mini)
            }
            .padding(6)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.red.opacity(0.08))
            )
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
                    Button {
                        selectNode(node.id, status: run.nodeStatuses[node.id] ?? .pending)
                    } label: {
                        Text(node.title)
                            .font(.system(size: 11))
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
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
        let selected = selectedNodeID == node.id
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                statusDot(status)
                Text(node.title)
                    .font(.system(size: 10, weight: status == .running || status == .verifying ? .semibold : .regular))
                    .lineLimit(1)
            }
            if node.kind == .humanGate || node.verify.type == .human,
               status == .verifying || status == .ready {
                Button(L10n.AI.Workflow.confirmHumanGate) {
                    chat.confirmGuidedWorkflowHumanGate(
                        nodeID: node.id,
                        cwd: cwd,
                        selectedPaths: selectedPaths
                    )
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
                .strokeBorder(
                    chipBorderColor(nodeID: node.id, status: status, selected: selected, run: run),
                    lineWidth: selected
                        || run.currentNodeID == node.id
                        || run.awaitingAdvanceNodeID == node.id
                        ? 1.5 : 0.5
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            selectNode(node.id, status: status)
        }
        .help(nodeHoverHelp(node: node, status: status, trace: run.traces[node.id]))
    }

    private func selectNode(_ id: String, status: AIWorkflowNodeStatus) {
        if selectedNodeID == id {
            selectedNodeID = nil
        } else {
            selectedNodeID = id
            detailTab = status == .failed ? .result : .about
        }
    }

    private func nodeHoverHelp(node: AIWorkflowNode, status: AIWorkflowNodeStatus, trace: AIWorkflowNodeTrace?) -> String {
        var parts = [
            "\(node.kind.rawValue) · \(status.rawValue)",
            L10n.AI.Workflow.verifyTypeLabel(node.verify.type),
        ]
        if let rubric = node.verify.rubric, !rubric.isEmpty {
            parts.append(rubric)
        }
        if let reason = trace?.lastJudgeReason, !reason.isEmpty {
            parts.append(reason)
        }
        return parts.joined(separator: "\n")
    }

    private func nodeDetailCard(
        node: AIWorkflowNode,
        status: AIWorkflowNodeStatus,
        trace: AIWorkflowNodeTrace?,
        run: AIGuidedWorkflowRun
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(node.title)
                    .font(.system(size: 12, weight: .semibold))
                Spacer(minLength: 0)
                Button {
                    selectedNodeID = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            Picker("", selection: $detailTab) {
                ForEach(DetailTab.allCases) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Group {
                switch detailTab {
                case .about:
                    aboutSection(node: node, trace: trace)
                case .status:
                    statusSection(node: node, status: status, run: run, trace: trace)
                case .result:
                    resultSection(node: node, status: status, trace: trace, run: run)
                }
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
    }

    private func aboutSection(node: AIWorkflowNode, trace: AIWorkflowNodeTrace?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            labeled(L10n.AI.Workflow.nodeKindLabel, node.kind.rawValue)
            labeled(
                L10n.AI.Workflow.detailVerifyType,
                L10n.AI.Workflow.verifyTypeLabel(node.verify.type)
            )
            labeled(
                L10n.AI.Workflow.detailRubric,
                nonempty(trace?.rubric ?? node.verify.rubric)
            )
            labeled(
                L10n.AI.Workflow.detailCheckIds,
                nonempty((trace?.checkIds ?? node.verify.checkIds).joined(separator: ", "))
            )
            labeled(
                L10n.AI.Workflow.detailActionsHint,
                nonempty((trace?.actionsHint ?? node.actionsHint).joined(separator: ", "))
            )
            labeled(
                L10n.AI.Workflow.detailDependsOn,
                nonempty(node.dependsOn.joined(separator: ", "))
            )
            if let wire = trace?.lastWirePrompt, !wire.isEmpty {
                disclosure(L10n.AI.Workflow.detailWirePrompt, wire)
            }
        }
    }

    private func statusSection(
        node: AIWorkflowNode,
        status: AIWorkflowNodeStatus,
        run: AIGuidedWorkflowRun,
        trace: AIWorkflowNodeTrace?
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                statusDot(status)
                Text(status.rawValue)
                    .font(.system(size: 11, weight: .semibold))
            }
            labeled(L10n.AI.Workflow.phaseLabel, run.phase.rawValue)
            if run.currentNodeID == node.id {
                Text("● current")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            if let reason = trace?.lastJudgeReason, !reason.isEmpty {
                labeled(L10n.AI.Workflow.detailJudge, "\(trace?.lastJudgeStatus ?? "") · \(reason)")
            }
            if trace?.forcePassed == true {
                Text(L10n.AI.Workflow.forcePass)
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
            }
        }
    }

    private func resultSection(
        node: AIWorkflowNode,
        status: AIWorkflowNodeStatus,
        trace: AIWorkflowNodeTrace?,
        run: AIGuidedWorkflowRun
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let checks = trace?.lastCheckResults, !checks.isEmpty {
                Text(L10n.AI.Workflow.detailChecks)
                    .font(.system(size: 10, weight: .semibold))
                ForEach(Array(checks.enumerated()), id: \.offset) { _, item in
                    Text("· \(item.checkId): \(item.verdict)\(item.detail.map { " (\($0))" } ?? "")")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
            if let evidence = trace?.lastEvidenceExcerpt, !evidence.isEmpty {
                disclosure(L10n.AI.Workflow.detailEvidence, evidence)
            }
            if let reply = trace?.lastAssistantExcerpt, !reply.isEmpty {
                disclosure(L10n.AI.Workflow.detailAssistantReply, reply)
            }
            if let judge = trace?.lastJudgeReason, !judge.isEmpty {
                labeled(
                    L10n.AI.Workflow.detailJudge,
                    "\(trace?.lastJudgeStatus ?? "") · \(judge)"
                )
            }
            if let raw = trace?.lastJudgeRawJSON, !raw.isEmpty {
                disclosure("Judge JSON", raw)
            }

            HStack(spacing: 8) {
                Button(L10n.AI.Workflow.detailCopyEvidence) {
                    copyEvidence(node: node, status: status, trace: trace, run: run)
                }
                .controlSize(.mini)
                .buttonStyle(.bordered)

                if status == .failed || status == .verifying || status == .blocked {
                    Button(L10n.AI.Workflow.forcePass) {
                        chat.forcePassGuidedWorkflowNode(
                            nodeID: node.id,
                            cwd: cwd,
                            selectedPaths: selectedPaths
                        )
                    }
                    .controlSize(.mini)
                    .buttonStyle(.borderedProminent)
                }

                if status == .failed {
                    Button(L10n.AI.Workflow.rerunNode) {
                        chat.rerunGuidedWorkflowNode(
                            nodeID: node.id,
                            cwd: cwd,
                            selectedPaths: selectedPaths
                        )
                    }
                    .controlSize(.mini)
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private func labeled(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 11))
                .textSelection(.enabled)
        }
    }

    private func disclosure(_ title: String, _ body: String) -> some View {
        DisclosureGroup {
            Text(body)
                .font(.system(size: 10, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
        }
    }

    private func nonempty(_ value: String?) -> String {
        let trimmed = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? L10n.AI.Workflow.detailNone : trimmed
    }

    private func copyEvidence(
        node: AIWorkflowNode,
        status: AIWorkflowNodeStatus,
        trace: AIWorkflowNodeTrace?,
        run: AIGuidedWorkflowRun
    ) {
        var lines: [String] = [
            "# \(node.title) (\(node.id))",
            "status: \(status.rawValue)",
            "phase: \(run.phase.rawValue)",
            "verify: \(node.verify.type.rawValue)",
            "rubric: \(node.verify.rubric ?? "")",
            "checkIds: \(node.verify.checkIds.joined(separator: ", "))",
        ]
        if let trace {
            if !trace.lastCheckResults.isEmpty {
                lines.append("checks:")
                for c in trace.lastCheckResults {
                    lines.append("- \(c.checkId): \(c.verdict) \(c.detail ?? "")")
                }
            }
            if let e = trace.lastEvidenceExcerpt { lines.append("evidence:\n\(e)") }
            if let j = trace.lastJudgeReason {
                lines.append("judge: \(trace.lastJudgeStatus ?? "") · \(j)")
            }
            if let w = trace.lastWirePrompt { lines.append("wire:\n\(w)") }
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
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

    private func chipBorderColor(
        nodeID: String,
        status: AIWorkflowNodeStatus,
        selected: Bool,
        run: AIGuidedWorkflowRun
    ) -> Color {
        if selected { return Color.accentColor }
        if run.awaitingAdvanceNodeID == nodeID || (run.phase == .awaitingAdvance && run.lastPassedNodeID == nodeID) {
            return Color.orange
        }
        return statusBorder(status)
    }

    private func saveRulePrompt(run: AIGuidedWorkflowRun) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if run.traces.values.contains(where: \.forcePassed) {
                Text(L10n.AI.Workflow.saveRuleForcePassWarning)
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
            }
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
