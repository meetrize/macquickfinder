import Foundation

/// 从助手流式正文中剥离常见「思考」围栏（如 `<think>`），并限制预览长度以降低内存占用。
enum AIThinkingExtractor {
    /// 思考预览最大字符数（超出保留尾部，便于看到最新推理）。
    static let maxPreviewCharacters = 2_400

    private static let openTags = ["<think>", "<thinking>", "<reasoning>"]
    private static let closeTags = ["</think>", "</thinking>", "</reasoning>"]

    struct Split: Equatable, Sendable {
        var thinking: String
        var answer: String
        /// 是否识别到思考围栏（含尚未闭合）。
        var hasThinkingFence: Bool
    }

    /// 拆分正文中的思考围栏；无围栏时 `thinking` 为空、`answer` 为原文。
    static func split(_ text: String) -> Split {
        guard let open = firstMatch(in: text, candidates: openTags) else {
            return Split(thinking: "", answer: text, hasThinkingFence: false)
        }

        let remainder = String(text[open.upperBound...])

        if let close = firstMatch(in: remainder, candidates: closeTags) {
            let thinking = String(remainder[..<close.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let answer = String(remainder[close.upperBound...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return Split(thinking: thinking, answer: answer, hasThinkingFence: true)
        }

        // 围栏未闭合：整段视为思考中。
        return Split(
            thinking: remainder.trimmingCharacters(in: .whitespacesAndNewlines),
            answer: "",
            hasThinkingFence: true
        )
    }

    /// 去掉思考围栏，仅保留最终回答（用于落盘）。
    static func answerOnly(_ text: String) -> String {
        let split = split(text)
        return split.hasThinkingFence ? split.answer : text
    }

    /// 追加后截断到尾部上限。
    static func cappedPreview(existing: String, appending chunk: String) -> String {
        guard !chunk.isEmpty else { return existing }
        var next = existing
        next.append(chunk)
        return clippedTail(next, maxCharacters: maxPreviewCharacters)
    }

    static func clippedTail(_ text: String, maxCharacters: Int = maxPreviewCharacters) -> String {
        guard text.count > maxCharacters else { return text }
        return String(text.suffix(maxCharacters))
    }

    private static func firstMatch(
        in text: String,
        candidates: [String]
    ) -> Range<String.Index>? {
        var best: Range<String.Index>?
        for tag in candidates {
            guard let range = text.range(of: tag, options: .caseInsensitive) else { continue }
            if best == nil || range.lowerBound < best!.lowerBound {
                best = range
            }
        }
        return best
    }
}

/// OpenAI 兼容流里的单次增量（正文与推理可并存）。
struct AIStreamDelta: Equatable, Sendable {
    var content: String = ""
    var reasoning: String = ""

    var isEmpty: Bool { content.isEmpty && reasoning.isEmpty }
}

/// 线程安全的流式累积（回调可能在后台线程）。
final class AIStreamTextBuffer: @unchecked Sendable {
    struct Snapshot: Sendable {
        var content: String
        var reasoning: String
    }

    private let lock = NSLock()
    private var content = ""
    private var reasoning = ""

    func append(_ delta: AIStreamDelta) {
        guard !delta.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        if !delta.content.isEmpty { content += delta.content }
        if !delta.reasoning.isEmpty {
            reasoning = AIThinkingExtractor.cappedPreview(existing: reasoning, appending: delta.reasoning)
        }
    }

    func snapshot() -> Snapshot {
        lock.lock()
        defer { lock.unlock() }
        return Snapshot(content: content, reasoning: reasoning)
    }
}

/// 将高频流式增量合并为约 25fps 的 MainActor 刷新，避免界面卡住到结束才显示。
final class AIStreamPublishCoalescer: @unchecked Sendable {
    private let lock = NSLock()
    private var scheduled = false
    private var pending: (@MainActor () -> Void)?

    func schedule(_ work: @escaping @MainActor () -> Void) {
        lock.lock()
        pending = work
        let shouldStart = !scheduled
        if shouldStart { scheduled = true }
        lock.unlock()
        guard shouldStart else { return }

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 40_000_000)
            let job: (@MainActor () -> Void)?
            self.lock.lock()
            job = self.pending
            self.pending = nil
            self.scheduled = false
            self.lock.unlock()
            job?()
        }
    }

    func flushNow(_ work: @escaping @MainActor () -> Void) {
        lock.lock()
        pending = nil
        scheduled = false
        lock.unlock()
        Task { @MainActor in
            work()
        }
    }
}
