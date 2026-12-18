import SwiftUI
import AppKit
import FileList

private enum PropertiesFocusField: Hashable {
    case tagEditor
    case commentEditor
    case tagRename(String)
}

struct FilePropertiesWindowView: View {
    @ObservedObject var viewModel: FilePropertiesWindowViewModel

    @State private var newTagText: String = ""
    @State private var editingTag: String?
    @State private var editingTagText: String = ""
    @FocusState private var focusedField: PropertiesFocusField?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PropertyHeaderView(viewModel: viewModel)

            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 16) {
                    TagEditorView(
                        viewModel: viewModel,
                        newTagText: $newTagText,
                        editingTag: $editingTag,
                        editingTagText: $editingTagText,
                        focusedField: $focusedField
                    )
                    CommentEditorView(
                        viewModel: viewModel,
                        focusedField: $focusedField
                    )
                }
                .frame(maxWidth: 380, alignment: .leading)

                BasicInfoView(viewModel: viewModel)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }

            PropertyStatusBar(viewModel: viewModel)
        }
        .padding(20)
        .frame(minWidth: 700, minHeight: 500)
        .background(FieldEditorTextEditingKeyMonitor())
    }
}

// MARK: - Header

private struct PropertyHeaderView: View {
    @ObservedObject var viewModel: FilePropertiesWindowViewModel

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(nsImage: icon)
                .resizable()
                .scaledToFit()
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(viewModel.displayName)
                    .font(.title3.weight(.semibold))
                    .lineLimit(1)

                Text(viewModel.pathSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(viewModel.copyablePath)
                    .onTapGesture { viewModel.copyPathToPasteboard() }
            }

            Spacer(minLength: 8)

            Button {
                viewModel.copyPathToPasteboard()
            } label: {
                Image(systemName: viewModel.pathCopiedFlash ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(viewModel.pathCopiedFlash ? Color.accentColor : .secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L10n.Properties.copyPath)
            .accessibilityLabel(L10n.Properties.copyPath)
        }
    }

    private var icon: NSImage {
        guard let item = viewModel.primaryItem else {
            return NSWorkspace.shared.icon(forFile: NSHomeDirectory())
        }
        return NSWorkspace.shared.icon(forFile: item.url.path)
    }
}

// MARK: - Tag editor

private struct TagEditorView: View {
    @ObservedObject var viewModel: FilePropertiesWindowViewModel
    @Binding var newTagText: String
    @Binding var editingTag: String?
    @Binding var editingTagText: String
    var focusedField: FocusState<PropertiesFocusField?>.Binding

    var body: some View {
        PropertyCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(L10n.Properties.Section.tags)
                        .font(.subheadline.weight(.semibold))
                    if viewModel.isMixedTags && viewModel.isMultiSelect {
                        Text(L10n.Properties.mixedValues)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }

                if viewModel.isMultiSelect {
                    Text(L10n.Properties.multiSelectHint)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }

                tagsArea

                HStack(spacing: 0) {
                    TextField(
                        L10n.Properties.tagPlaceholder,
                        text: $newTagText
                    )
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .focused(focusedField, equals: .tagEditor)
                    .onSubmit { commitNewTag() }
                    .onChange(of: newTagText) { value in
                        if value.contains(",") {
                            let remainder = viewModel.addTagsFromInput(value)
                            newTagText = remainder
                        }
                    }

                    Divider()
                        .frame(height: 18)

                    Button {
                        commitNewTag()
                        focusedField.wrappedValue = .tagEditor
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 32, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(newTagText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(nsColor: .textBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                )
            }
        }
    }

    @ViewBuilder
    private var tagsArea: some View {
        if viewModel.tags.isEmpty && editingTag == nil {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                .foregroundStyle(Color.primary.opacity(0.18))
                .frame(height: 44)
                .overlay(
                    Text(L10n.Properties.tagEmptyHint)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                )
                .contentShape(Rectangle())
                .onTapGesture { focusedField.wrappedValue = .tagEditor }
        } else {
            FlowLayout(spacing: 8) {
                ForEach(viewModel.tags, id: \.self) { tag in
                    if editingTag == tag {
                        TextField(
                            "",
                            text: $editingTagText,
                            onCommit: { commitRename(of: tag) }
                        )
                        .textFieldStyle(.roundedBorder)
                        .frame(minWidth: 72, maxWidth: 160)
                        .focused(focusedField, equals: .tagRename(tag))
                        .onExitCommand {
                            editingTag = nil
                            editingTagText = ""
                        }
                    } else {
                        TagChip(
                            tag: tag,
                            tint: viewModel.tagTintColor(for: tag),
                            onRemove: { viewModel.removeTag(tag) },
                            onBeginRename: {
                                editingTag = tag
                                editingTagText = tag
                                focusedField.wrappedValue = .tagRename(tag)
                            }
                        )
                    }
                }
            }
        }
    }

    private func commitNewTag() {
        let remainder = viewModel.addTagsFromInput(newTagText)
        let cleaned = remainder.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleaned.isEmpty {
            viewModel.addTag(cleaned)
        }
        newTagText = ""
    }

    private func commitRename(of old: String) {
        viewModel.renameTag(from: old, to: editingTagText)
        editingTag = nil
        editingTagText = ""
    }
}

// MARK: - Comment editor

private struct CommentEditorView: View {
    @ObservedObject var viewModel: FilePropertiesWindowViewModel
    var focusedField: FocusState<PropertiesFocusField?>.Binding

    var body: some View {
        PropertyCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(L10n.Properties.Section.comment)
                        .font(.subheadline.weight(.semibold))
                    if viewModel.isMixedComment && viewModel.isMultiSelect {
                        Text(L10n.Properties.mixedValues)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }

                ZStack(alignment: .topLeading) {
                    if viewModel.comment.isEmpty {
                        Text(L10n.Properties.commentPlaceholder)
                            .font(.body)
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 10)
                            .allowsHitTesting(false)
                    }

                    TextEditor(text: $viewModel.comment)
                        .font(.body)
                        .focused(focusedField, equals: .commentEditor)
                        .scrollContentBackground(.hidden)
                        .padding(6)
                        .frame(minHeight: 132, maxHeight: 200)
                        .onChange(of: viewModel.comment) { _ in
                            viewModel.didChangeCommentFromUser()
                        }
                }
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(nsColor: .textBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(
                            focusedField.wrappedValue == .commentEditor
                                ? Color.accentColor.opacity(0.55)
                                : Color.primary.opacity(0.12),
                            lineWidth: focusedField.wrappedValue == .commentEditor ? 1.5 : 1
                        )
                )
            }
        }
    }
}

// MARK: - Basic info

private struct BasicInfoView: View {
    @ObservedObject var viewModel: FilePropertiesWindowViewModel

    var body: some View {
        PropertyCard {
            VStack(alignment: .leading, spacing: 12) {
                Text(L10n.Properties.Section.info)
                    .font(.subheadline.weight(.semibold))

                if let item = viewModel.primaryItem {
                    VStack(alignment: .leading, spacing: 10) {
                        KeyValueRow(
                            key: L10n.Properties.Info.type,
                            value: item.isDirectory
                                ? L10n.Properties.Info.folder
                                : (item.url.pathExtension.isEmpty
                                    ? L10n.Properties.Info.file
                                    : item.fileType)
                        )
                        KeyValueRow(
                            key: L10n.Properties.Info.size,
                            value: item.isDirectory ? "—" : item.sizeDisplay
                        )
                        KeyValueRow(
                            key: L10n.Properties.Info.created,
                            value: item.creationDateDisplay
                        )
                        KeyValueRow(
                            key: L10n.Properties.Info.modified,
                            value: item.dateDisplay
                        )
                        KeyValueRow(
                            key: L10n.Properties.Info.location,
                            value: item.url.deletingLastPathComponent().path,
                            copyable: true,
                            onCopy: {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(
                                    item.url.deletingLastPathComponent().path,
                                    forType: .string
                                )
                            }
                        )
                        KeyValueRow(
                            key: L10n.Properties.Info.path,
                            value: item.url.path,
                            copyable: true,
                            onCopy: {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(item.url.path, forType: .string)
                            }
                        )
                    }

                    Button {
                        viewModel.revealInFinder()
                    } label: {
                        Label(L10n.Action.revealInFinder, systemImage: "arrow.up.right.square")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.borderless)
                    .padding(.top, 4)
                } else {
                    Text(L10n.Properties.empty)
                        .foregroundStyle(.secondary)
                }

                if viewModel.isMultiSelect {
                    Text(L10n.Properties.multiSelectHint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)
                }
            }
        }
    }
}

// MARK: - Status bar

private struct PropertyStatusBar: View {
    @ObservedObject var viewModel: FilePropertiesWindowViewModel

    var body: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)

            switch viewModel.saveState {
            case .idle:
                Text(viewModel.saveMessage)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            case .pending:
                ProgressView()
                    .controlSize(.mini)
                Text(viewModel.saveMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .saving:
                ProgressView()
                    .controlSize(.mini)
                Text(viewModel.saveMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .success:
                Image(systemName: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.green)
                Text(viewModel.saveMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .error:
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                Text(viewModel.saveMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                Button(L10n.Properties.Status.retry) {
                    viewModel.retryLastFailedSave()
                }
                .buttonStyle(.borderless)
                .font(.caption.weight(.medium))
            }
        }
        .frame(height: 22)
        .animation(.easeInOut(duration: 0.18), value: viewModel.saveState)
    }
}

// MARK: - Shared chrome

private struct PropertyCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
    }
}

private struct KeyValueRow: View {
    let key: String
    let value: String
    var copyable: Bool = false
    var onCopy: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(key)
                .foregroundStyle(.secondary)
                .font(.caption)
                .frame(width: 72, alignment: .leading)

            Text(value)
                .font(.callout)
                .foregroundStyle(.primary)
                .lineLimit(2)
                .truncationMode(.middle)
                .multilineTextAlignment(.leading)
                .help(value)
                .onTapGesture {
                    if copyable {
                        onCopy?()
                    }
                }

            Spacer(minLength: 0)
        }
    }
}

private struct TagChip: View {
    let tag: String
    let tint: Color
    let onRemove: () -> Void
    let onBeginRename: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 6) {
            Capsule()
                .fill(tint)
                .frame(width: 3, height: 14)

            Text(tag)
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(1)

            if isHovered {
                Button(action: onRemove) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 14, height: 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L10n.Properties.removeTag(tag))
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, isHovered ? 6 : 10)
        .padding(.vertical, 5)
        .background(
            Capsule(style: .continuous)
                .fill(tint.opacity(0.16))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(tint.opacity(0.28), lineWidth: 1)
        )
        .contentShape(Capsule())
        .onHover { isHovered = $0 }
        .onTapGesture(count: 2, perform: onBeginRename)
        .help(L10n.Properties.renameTagHint)
    }
}

// 简易 FlowLayout：让标签胶囊在可用宽度内自动换行。
private struct FlowLayout: Layout {
    let spacing: CGFloat

    init(spacing: CGFloat) {
        self.spacing = spacing
    }

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout Void
    ) -> CGSize {
        let width = proposal.width ?? 360

        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX + size.width > width, currentX > 0 {
                currentX = 0
                currentY += rowHeight + spacing
                rowHeight = 0
            }
            currentX += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }

        return CGSize(width: width, height: currentY + rowHeight)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout Void
    ) {
        var currentX = bounds.minX
        var currentY = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX + size.width > bounds.maxX, currentX > bounds.minX {
                currentX = bounds.minX
                currentY += rowHeight + spacing
                rowHeight = 0
            }

            subview.place(
                at: CGPoint(x: currentX, y: currentY),
                proposal: ProposedViewSize(size)
            )

            currentX += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
