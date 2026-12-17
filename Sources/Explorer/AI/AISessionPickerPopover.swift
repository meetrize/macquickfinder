import SwiftUI

/// 会话切换下拉：单一箭头触发，避免系统 Menu 再叠一层 disclosure。
struct AISessionPickerPopover: View {
    @ObservedObject var chat: AIChatController
    @ObservedObject var sessions: AISessionStore
    @Binding var isPresented: Bool
    var onRename: () -> Void
    var onOpenHistory: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Button {
                chat.newSession()
                isPresented = false
            } label: {
                Label(L10n.AI.Chat.newSession, systemImage: "plus")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)

            Button {
                isPresented = false
                onOpenHistory()
            } label: {
                Label(L10n.AI.History.open, systemImage: "clock")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)

            if chat.activeSession != nil {
                Divider().padding(.vertical, 2)
                Button {
                    isPresented = false
                    onRename()
                } label: {
                    Label(L10n.AI.History.rename, systemImage: "pencil")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)

                Button {
                    chat.togglePinActiveSession()
                } label: {
                    Label(
                        chat.activeSession?.pinned == true ? L10n.AI.History.unpin : L10n.AI.History.pin,
                        systemImage: chat.activeSession?.pinned == true ? "pin.slash" : "pin"
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
            }

            if !sessions.sessions.isEmpty {
                Divider().padding(.vertical, 2)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(sessions.sessions.prefix(16)) { session in
                            sessionRow(session)
                        }
                    }
                }
                .frame(maxHeight: 240)
            }
        }
        .padding(6)
        .frame(width: 260)
    }

    private func sessionRow(_ session: AIChatSession) -> some View {
        let selected = session.id == chat.activeSessionID
        return Button {
            chat.selectSession(id: session.id)
            isPresented = false
        } label: {
            HStack(spacing: 8) {
                if session.pinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
                Text(session.displayTitle)
                    .font(.system(size: 12, weight: selected ? .semibold : .regular))
                    .lineLimit(1)
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(0.12) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
