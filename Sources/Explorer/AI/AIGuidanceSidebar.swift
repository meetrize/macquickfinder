import AppKit
import SwiftUI

/// AI 对话内「引导 / 验收」统一侧栏：可拖宽、可折叠、内容溢出竖向滚动。
///
/// 侧栏承载形态（与输入区上方横幅区分）：
/// 1. 引导式流程 `AIGuidedWorkflowProgressView`（`activeGuidedWorkflowRun`）
/// 2. 任务验收 TAP `AITaskAcceptanceProgressView`（被动挂载，无流程 Run 时）
/// 3. 空态（工具栏强制打开、当前会话尚无流程/验收）
///
/// 不进侧栏：模式建议、技能建议、深度检索建议、错误/警告、Toast、联网检索、actions、进程管理器。
struct AIGuidanceSidebar: View {
    @EnvironmentObject private var chat: AIChatController
    var cwd: String = ""
    var selectedPaths: [String] = []

    @AppStorage(AppPreferences.AI.guidanceSidebarCollapsed)
    private var isCollapsed: Bool = false
    @AppStorage(AppPreferences.AI.guidanceSidebarWidth)
    private var storedWidth: Double = AIGuidanceSidebarMetrics.defaultWidth
    @AppStorage(AppPreferences.AI.guidanceSidebarForceVisible)
    private var forceVisible: Bool = false

    @State private var dragStartWidth: CGFloat?
    @State private var lastAutoExpandedSignature: String?

    private var contentKind: AIGuidanceSidebarContentKind? {
        if chat.activeGuidedWorkflowRun != nil {
            return .workflow
        }
        if chat.isTaskAcceptanceEffectivelyEnabled, chat.activeAcceptancePlan != nil {
            return .acceptance
        }
        return nil
    }

    private var shouldShowHost: Bool {
        forceVisible || contentKind != nil
    }

    private var contentSignature: String? {
        if let run = chat.activeGuidedWorkflowRun {
            return "workflow:\(run.id.uuidString)"
        }
        if let plan = chat.activeAcceptancePlan {
            return "acceptance:\(plan.kind.rawValue):\(plan.goal)"
        }
        return nil
    }

    private var panelWidth: CGFloat {
        min(
            AIGuidanceSidebarMetrics.maxWidth,
            max(AIGuidanceSidebarMetrics.minWidth, CGFloat(storedWidth))
        )
    }

    var body: some View {
        if shouldShowHost {
            HStack(spacing: 0) {
                resizeHandle
                Group {
                    if isCollapsed {
                        collapsedStrip(kind: contentKind ?? .empty)
                    } else {
                        expandedPanel(kind: contentKind ?? .empty)
                    }
                }
            }
            .onAppear {
                autoExpandIfNewContent()
            }
            .onChange(of: contentSignature ?? "") { _ in
                autoExpandIfNewContent()
            }
        }
    }

    private func autoExpandIfNewContent() {
        guard let signature = contentSignature else { return }
        if lastAutoExpandedSignature != signature {
            lastAutoExpandedSignature = signature
            isCollapsed = false
            forceVisible = true
        }
    }

    private var resizeHandle: some View {
        ZStack {
            Rectangle()
                .fill(Color.primary.opacity(0.06))
                .frame(width: AIGuidanceSidebarMetrics.handleHitWidth)
            Rectangle()
                .fill(Color.primary.opacity(0.18))
                .frame(width: 1)
                .padding(.vertical, 8)
        }
        .frame(width: AIGuidanceSidebarMetrics.handleHitWidth)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 1)
                .onChanged { value in
                    if dragStartWidth == nil {
                        dragStartWidth = panelWidth
                    }
                    let next = (dragStartWidth ?? panelWidth) - value.translation.width
                    storedWidth = Double(
                        min(
                            AIGuidanceSidebarMetrics.maxWidth,
                            max(AIGuidanceSidebarMetrics.minWidth, next)
                        )
                    )
                    if isCollapsed, next > AIGuidanceSidebarMetrics.minWidth + 8 {
                        isCollapsed = false
                    }
                }
                .onEnded { _ in
                    dragStartWidth = nil
                }
        )
        .onTapGesture(count: 2) {
            isCollapsed.toggle()
        }
        .help(L10n.AI.GuidanceSidebar.resizeHelp)
        .accessibilityLabel(L10n.AI.GuidanceSidebar.resizeHelp)
    }

    private func collapsedStrip(kind: AIGuidanceSidebarContentKind) -> some View {
        VStack(spacing: 8) {
            Button {
                isCollapsed = false
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: AIGuidanceSidebarMetrics.collapsedWidth - 4, height: 22)
            }
            .buttonStyle(.plain)
            .help(L10n.AI.GuidanceSidebar.expand)

            Image(systemName: kind.systemImage)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(kind.tint)
                .help(kind.title)

            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .frame(width: AIGuidanceSidebarMetrics.collapsedWidth)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
    }

    private func expandedPanel(kind: AIGuidanceSidebarContentKind) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: kind.systemImage)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(kind.tint)
                Text(kind.title)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
                Button {
                    isCollapsed = true
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .help(L10n.AI.GuidanceSidebar.collapse)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)

            Divider()

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 0) {
                    switch kind {
                    case .workflow:
                        AIGuidedWorkflowProgressView(cwd: cwd, selectedPaths: selectedPaths)
                    case .acceptance:
                        AITaskAcceptanceProgressView()
                    case .empty:
                        emptyPlaceholder
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: .infinity)
        }
        .frame(width: panelWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.72))
    }

    private var emptyPlaceholder: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.AI.GuidanceSidebar.emptyTitle)
                .font(.system(size: 12, weight: .semibold))
            Text(L10n.AI.GuidanceSidebar.emptyBody)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
    }
}

enum AIGuidanceSidebarContentKind: Equatable {
    case workflow
    case acceptance
    case empty

    var title: String {
        switch self {
        case .workflow: return L10n.AI.Workflow.progressTitle
        case .acceptance: return L10n.AI.Acceptance.progressTitle
        case .empty: return L10n.AI.GuidanceSidebar.emptyTitle
        }
    }

    var systemImage: String {
        switch self {
        case .workflow: return "point.3.connected.trianglepath.dotted"
        case .acceptance: return "checklist"
        case .empty: return "sidebar.right"
        }
    }

    var tint: Color {
        switch self {
        case .workflow: return .accentColor
        case .acceptance: return .orange.opacity(0.9)
        case .empty: return .secondary
        }
    }
}

enum AIGuidanceSidebarMetrics {
    static let minWidth: CGFloat = 220
    /// 交付物全文编辑需要更宽；仍保留上限以免完全挤死对话区。
    static let maxWidth: CGFloat = 900
    static let defaultWidth: Double = 320
    static let collapsedWidth: CGFloat = 28
    static let handleHitWidth: CGFloat = 6
}
