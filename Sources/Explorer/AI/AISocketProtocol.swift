import Foundation

/// CLI ↔ App Unix Domain Socket 协议（每行一条 JSON）。
enum AISocketMessageType: String, Codable, Sendable {
    case request
    case delta
    case done
    case error
}

struct AISocketAIRequest: Codable, Equatable, Sendable {
    var id: String
    var prompt: String
    var files: [String]
    var session: String?
    var model: String?
    var newSession: Bool
    var sourceTag: String
    var jsonOutput: Bool

    init(
        id: String = UUID().uuidString,
        prompt: String,
        files: [String] = [],
        session: String? = nil,
        model: String? = nil,
        newSession: Bool = false,
        sourceTag: String = "cli",
        jsonOutput: Bool = false
    ) {
        self.id = id
        self.prompt = prompt
        self.files = files
        self.session = session
        self.model = model
        self.newSession = newSession
        self.sourceTag = sourceTag
        self.jsonOutput = jsonOutput
    }
}

struct AISocketEnvelope: Codable, Equatable, Sendable {
    var type: AISocketMessageType
    var id: String
    var request: AISocketAIRequest?
    var text: String?
    var reply: String?
    var sessionId: String?
    var message: String?

    static func request(_ request: AISocketAIRequest) -> AISocketEnvelope {
        AISocketEnvelope(type: .request, id: request.id, request: request)
    }

    static func delta(id: String, text: String) -> AISocketEnvelope {
        AISocketEnvelope(type: .delta, id: id, text: text)
    }

    static func done(id: String, reply: String, sessionId: String) -> AISocketEnvelope {
        AISocketEnvelope(type: .done, id: id, reply: reply, sessionId: sessionId)
    }

    static func error(id: String, message: String) -> AISocketEnvelope {
        AISocketEnvelope(type: .error, id: id, message: message)
    }
}

enum AISocketJSON {
    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    private static let decoder = JSONDecoder()

    static func encodeLine<T: Encodable>(_ value: T) throws -> Data {
        var data = try encoder.encode(value)
        data.append(contentsOf: [0x0A]) // \n
        return data
    }

    static func decodeLine<T: Decodable>(_ data: Data, as type: T.Type = T.self) throws -> T {
        try decoder.decode(type, from: data)
    }
}
