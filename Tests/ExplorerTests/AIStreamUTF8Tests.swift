import Foundation
import Testing
@testable import Explorer

struct AIStreamUTF8Tests {
    @Test func byteLinesDecodeChineseUTF8() {
        // 模拟旧实现会把每个字节当成 Latin-1 导致乱码的 SSE 行。
        let payload = #"data: {"choices":[{"delta":{"content":"你好！😊"}}]}"# + "\n"
        let data = Data(payload.utf8)
        let lines = AIStreamByteLineReader.lines(from: data)
        #expect(lines.count == 1)
        #expect(lines[0].contains("你好！😊"))

        let jsonPart = String(lines[0].dropFirst(5)).trimmingCharacters(in: .whitespaces)
        let content = AIOpenAIStreamParser.contentDelta(fromSSEData: jsonPart)
        #expect(content == "你好！😊")
    }

    @Test func splitAcrossChunkBoundaryStillDecodes() {
        let full = #"data: {"choices":[{"delta":{"content":"很高兴"}}]}"# + "\n"
        let bytes = Array(full.utf8)
        // 故意在多字节字符中间切开再拼接成完整 Data（行缓冲应在凑齐 \n 后一次解码）。
        let mid = 40
        var combined = Data(bytes[..<mid])
        combined.append(contentsOf: bytes[mid...])
        let lines = AIStreamByteLineReader.lines(from: combined)
        let jsonPart = String(lines[0].dropFirst(5)).trimmingCharacters(in: .whitespaces)
        #expect(AIOpenAIStreamParser.contentDelta(fromSSEData: jsonPart) == "很高兴")
    }
}
