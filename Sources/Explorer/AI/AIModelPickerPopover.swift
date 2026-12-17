import SwiftUI

/// Cursor 风格模型选择：搜索 + 全量列表（无 Auto）。
struct AIModelPickerPopover: View {
    @ObservedObject var chat: AIChatController
    @Binding var isPresented: Bool
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    private var options: [(provider: AIProviderConfig, model: AIModelConfig)] {
        chat.providers.allModelOptions()
    }

    private var filtered: [(provider: AIProviderConfig, model: AIModelConfig)] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return options }
        return options.filter { pair in
            AIModelPickerMatcher.matches(
                providerName: pair.provider.displayName,
                modelName: pair.model.displayName,
                modelID: pair.model.modelID,
                query: q
            )
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            searchField
                .padding(.horizontal, 10)
                .padding(.top, 10)
                .padding(.bottom, 8)

            Divider()

            if filtered.isEmpty {
                Text(L10n.AI.ModelPicker.empty)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(filtered, id: \.model.id) { pair in
                            modelRow(pair.provider, pair.model)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .frame(maxHeight: 280)
            }
        }
        .frame(width: 300)
        .background(TextEditingKeyMonitor(isActive: searchFocused))
        .onAppear {
            query = ""
            searchFocused = true
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            TextField(L10n.AI.ModelPicker.searchPlaceholder, text: $query)
                .textFieldStyle(.plain)
                .focused($searchFocused)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
    }

    private func modelRow(_ provider: AIProviderConfig, _ model: AIModelConfig) -> some View {
        let selected = chat.effectiveModelRef
            == AIModelRef(providerID: provider.id, modelConfigID: model.id)
        return Button {
            chat.selectModel(providerID: provider.id, modelConfigID: model.id)
            isPresented = false
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.displayName)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(provider.displayName)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
            .background(selected ? Color.accentColor.opacity(0.08) : Color.clear)
        }
        .buttonStyle(.plain)
    }
}

enum AIModelPickerMatcher {
    /// 空白分词均需命中；单段支持子序列模糊（字符按序出现）。
    static func matches(
        providerName: String,
        modelName: String,
        modelID: String,
        query: String
    ) -> Bool {
        let haystack = "\(providerName) \(modelName) \(modelID)".lowercased()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return true }
        let tokens = trimmed.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        return tokens.allSatisfy { token in
            haystack.contains(token) || isSubsequence(token, of: haystack)
        }
    }

    private static func isSubsequence(_ needle: String, of haystack: String) -> Bool {
        guard !needle.isEmpty else { return true }
        var index = haystack.startIndex
        for char in needle {
            guard let found = haystack[index...].firstIndex(of: char) else { return false }
            index = haystack.index(after: found)
        }
        return true
    }
}
