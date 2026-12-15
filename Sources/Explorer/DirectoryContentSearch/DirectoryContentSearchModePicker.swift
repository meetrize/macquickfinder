import SwiftUI

enum DirectoryContentSearchToolbarMetrics {
    /// 顶栏搜索框与模式开关统一高度。
    static let controlHeight: CGFloat = 22
}

/// 顶栏搜索模式开关：开=文件（绿底+右侧圆钮，左侧「文件」）；关=内容（描边+左侧圆钮，右侧「内容」）。
struct DirectoryContentSearchModePicker: View {
    @Binding var selection: DirectorySearchMode

    private let trackWidth: CGFloat = 48
    private let trackHeight: CGFloat = DirectoryContentSearchToolbarMetrics.controlHeight
    private let thumbSize: CGFloat = 14
    /// 圆钮相对轨道边缘的内边距；略大可使开态圆钮偏左、关态偏右，更贴近文字。
    private let thumbPadding: CGFloat = 4
    private let labelPadding: CGFloat = 5

    private var isFilename: Bool {
        selection == .filename
    }

    private var onFill: Color {
        Color(red: 0.29, green: 0.87, blue: 0.50)
    }

    var body: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                selection = isFilename ? .content : .filename
            }
        } label: {
            ZStack {
                Capsule(style: .continuous)
                    .fill(isFilename ? onFill : Color.clear)
                    .overlay {
                        Capsule(style: .continuous)
                            .strokeBorder(
                                isFilename ? Color.clear : Color.primary.opacity(0.88),
                                lineWidth: 1.5
                            )
                    }

                // 文案在圆钮对侧：开→左「文件」，关→右「内容」
                HStack(spacing: 0) {
                    if isFilename {
                        Text(L10n.Search.modeFile)
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Color(white: 0.22))
                            .padding(.leading, labelPadding)
                        Spacer(minLength: 0)
                    } else {
                        Spacer(minLength: 0)
                        Text(L10n.Search.modeContent)
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Color.primary)
                            .padding(.trailing, labelPadding)
                    }
                }
                // 给圆钮侧留出固定槽位，避免文字与圆钮之间空隙过大
                .padding(.trailing, isFilename ? thumbSize + thumbPadding : 0)
                .padding(.leading, isFilename ? 0 : thumbSize + thumbPadding)

                HStack(spacing: 0) {
                    if isFilename {
                        Spacer(minLength: 0)
                        thumb
                            .padding(.trailing, thumbPadding)
                    } else {
                        thumb
                            .padding(.leading, thumbPadding)
                        Spacer(minLength: 0)
                    }
                }
            }
            .frame(width: trackWidth, height: trackHeight)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.Search.modeToggleAccessibility)
        .accessibilityValue(isFilename ? L10n.Search.modeFilename : L10n.Search.modeContent)
        .accessibilityAddTraits(.isButton)
        .help(isFilename ? L10n.Search.modeFilename : L10n.Search.modeContent)
    }

    private var thumb: some View {
        Circle()
            .fill(Color.white)
            .frame(width: thumbSize, height: thumbSize)
            .shadow(color: .black.opacity(isFilename ? 0.12 : 0.22), radius: 0.8, y: 0.5)
    }
}
