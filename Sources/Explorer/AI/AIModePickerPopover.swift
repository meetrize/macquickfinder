import SwiftUI

/// 任务模式下拉：加宽列表、勾号靠右、选中行高亮背景。
struct AIModePickerPopover: View {
    @ObservedObject var chat: AIChatController
    @Binding var isPresented: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(AIChatMode.allCases) { mode in
                modeRow(mode)
            }
        }
        .padding(6)
        .frame(width: 220)
    }

    private func modeRow(_ mode: AIChatMode) -> some View {
        let selected = mode == chat.chatMode
        return Button {
            chat.setChatMode(mode)
            isPresented = false
        } label: {
            HStack(spacing: 10) {
                Image(systemName: mode.systemImage)
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 16, alignment: .center)
                    .foregroundStyle(selected ? Color.accentColor : Color.primary)

                Text(mode.title)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer(minLength: 12)

                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(0.14) : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(mode.subtitle)
    }
}
