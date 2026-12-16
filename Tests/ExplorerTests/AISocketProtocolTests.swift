import Foundation
import Testing
@testable import Explorer

struct AISocketProtocolTests {
    @Test func roundTripRequestEnvelope() throws {
        let request = AISocketAIRequest(
            prompt: "hello",
            files: ["/tmp/a.txt"],
            session: "default",
            model: "gpt-test",
            newSession: false,
            sourceTag: "cli",
            jsonOutput: true
        )
        let envelope = AISocketEnvelope.request(request)
        let data = try AISocketJSON.encodeLine(envelope)
        // strip trailing newline for decode helper that expects raw JSON object
        let line = data.dropLast()
        let decoded = try AISocketJSON.decodeLine(Data(line), as: AISocketEnvelope.self)
        #expect(decoded.type == .request)
        #expect(decoded.request?.prompt == "hello")
        #expect(decoded.request?.files == ["/tmp/a.txt"])
        #expect(decoded.request?.jsonOutput == true)
    }

    @Test func supportPathsContainSocket() {
        #expect(AISupportPaths.socketPath.hasSuffix("ai.sock"))
        #expect(AISupportPaths.sessionsURL.lastPathComponent == "ai-sessions.json")
    }
}
