import AppKit
import SwiftUI

/// AI 面板历史：搜索、重命名、置顶、删除。
struct AIHistorySheet: View {
    @ObservedObject var chat: AIChatController
    @ObservedObject var sessions: AISessionStore
    @Binding var isPresented: Bool
    @State private var query = ""

    private var filtered: [AIChatSession] {
        sessions.sessionsMatching(query)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(L10n.AI.History.title)
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button(L10n.Action.cancel) {
                    isPresented = false
                }
                .keyboardShortcut(.cancelAction)
            }
            .padding(12)

            TextField(L10n.AI.History.searchPlaceholder, text: $query)
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal, 12)
                .padding(.bottom, 8)

            Divider()

            if filtered.isEmpty {
                Text(L10n.AI.History.empty)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(filtered) { session in
                        historyRow(session)
                    }
                }
                .listStyle(.inset)
            }
        }
        .frame(minWidth: 420, minHeight: 360)
        .background(FieldEditorTextEditingKeyMonitor())
    }

    @ViewBuilder
    private func historyRow(_ session: AIChatSession) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Button {
                chat.selectSession(id: session.id)
                isPresented = false
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        if session.pinned {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                        }
                        Text(session.displayTitle)
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                        if session.id == chat.activeSessionID {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    HStack(spacing: 6) {
                        Label(
                            AISourceTagDisplay.label(for: session.sourceTag),
                            systemImage: AISourceTagDisplay.systemImage(for: session.sourceTag)
                        )
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text(session.updatedAt, style: .relative)
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Menu {
                Button(L10n.AI.History.rename) {
                    promptRename(session)
                }
                Button(session.pinned ? L10n.AI.History.unpin : L10n.AI.History.pin) {
                    sessions.setPinned(id: session.id, pinned: !session.pinned)
                }
                Divider()
                Button(L10n.AI.History.delete, role: .destructive) {
                    chat.deleteSession(id: session.id)
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(.vertical, 2)
    }

    private func promptRename(_ session: AIChatSession) {
        let alert = NSAlert()
        alert.messageText = L10n.AI.History.rename
        alert.informativeText = L10n.AI.History.renamePrompt
        alert.addButton(withTitle: L10n.Action.save)
        alert.addButton(withTitle: L10n.Action.cancel)
        let field = KeyEquivalentTextFields.plain(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = session.title.isEmpty ? session.displayTitle : session.title
        field.placeholderString = L10n.AI.History.renamePrompt
        alert.accessoryView = field
        DispatchQueue.main.async {
            alert.window.makeFirstResponder(field)
        }
        let response = alert.runModal()
        guard response == .alertFirstButtonReturn else { return }
        let title = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        sessions.renameSession(id: session.id, title: title)
    }
}
