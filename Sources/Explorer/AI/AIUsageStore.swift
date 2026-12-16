import Combine
import Foundation

struct AIUsageEntry: Codable, Identifiable, Equatable {
    var id: UUID
    var providerName: String
    var modelID: String
    var requestCount: Int
    var promptChars: Int
    var completionChars: Int
    var promptTokens: Int
    var completionTokens: Int
    var updatedAt: Date

    var estimatedTokens: Int {
        let fromAPI = promptTokens + completionTokens
        if fromAPI > 0 { return fromAPI }
        return max(1, (promptChars + completionChars) / 4)
    }
}

/// 简易用量统计（本机 JSON；非计费账单）。
@MainActor
final class AIUsageStore: ObservableObject {
    static let shared = AIUsageStore()

    @Published private(set) var entries: [AIUsageEntry] = []

    private let storageURL: URL

    init(storageURL: URL? = nil) {
        if let storageURL {
            self.storageURL = storageURL
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            let dir = support.appendingPathComponent("Explorer", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.storageURL = dir.appendingPathComponent("ai-usage.json")
        }
        load()
    }

    func record(
        providerName: String,
        modelID: String,
        promptChars: Int,
        completionChars: Int,
        promptTokens: Int = 0,
        completionTokens: Int = 0
    ) {
        if let index = entries.firstIndex(where: { $0.providerName == providerName && $0.modelID == modelID }) {
            entries[index].requestCount += 1
            entries[index].promptChars += promptChars
            entries[index].completionChars += completionChars
            entries[index].promptTokens += promptTokens
            entries[index].completionTokens += completionTokens
            entries[index].updatedAt = Date()
        } else {
            entries.append(
                AIUsageEntry(
                    id: UUID(),
                    providerName: providerName,
                    modelID: modelID,
                    requestCount: 1,
                    promptChars: promptChars,
                    completionChars: completionChars,
                    promptTokens: promptTokens,
                    completionTokens: completionTokens,
                    updatedAt: Date()
                )
            )
        }
        entries.sort { $0.updatedAt > $1.updatedAt }
        persist()
    }

    func reset() {
        entries = []
        persist()
    }

    var totalRequests: Int { entries.reduce(0) { $0 + $1.requestCount } }
    var totalEstimatedTokens: Int { entries.reduce(0) { $0 + $1.estimatedTokens } }

    private struct Payload: Codable { var entries: [AIUsageEntry] }

    private func load() {
        guard let data = try? Data(contentsOf: storageURL),
              let payload = try? JSONDecoder().decode(Payload.self, from: data)
        else {
            entries = []
            return
        }
        entries = payload.entries.sorted { $0.updatedAt > $1.updatedAt }
    }

    private func persist() {
        let payload = Payload(entries: entries)
        guard let data = try? JSONEncoder().encode(payload) else { return }
        try? data.write(to: storageURL, options: [.atomic])
    }
}
