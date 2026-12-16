import Darwin
import Foundation
import Security

@main
struct MeoFindCLI {
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let command = args.first else {
            printUsage(to: .standardError)
            exit(2)
        }
        switch command {
        case "ai":
            exit(runAI(Array(args.dropFirst())))
        case "help", "-h", "--help":
            printUsage(to: .standardOutput)
            exit(0)
        case "version", "--version":
            fputs("meofind 0.1.0\n", stdout)
            exit(0)
        default:
            fputs("Unknown command: \(command)\n", stderr)
            printUsage(to: .standardError)
            exit(2)
        }
    }

    private static func printUsage(to handle: FileHandle) {
        let text = """
        Usage:
          meofind ai [options] [prompt]
          meofind version

        Options:
          --file <path>       Attach file/directory (repeatable)
          --session <name>    Continue or create named session
          --model <id>        Override default model id
          --json              Print {"reply","sessionId"} JSON
          --new               Force a new session
          --source <tag>      Source tag (default: cli)
          --no-launch         Do not launch MeoFind if socket is missing

        Prompt may be omitted; stdin is read instead.

        """
        if let data = text.data(using: .utf8) {
            try? handle.write(contentsOf: data)
        }
    }

    private static func runAI(_ args: [String]) -> Int32 {
        var files: [String] = []
        var session: String?
        var model: String?
        var jsonOutput = false
        var newSession = false
        var sourceTag = "cli"
        var launchApp = true
        var promptParts: [String] = []

        var i = 0
        while i < args.count {
            let arg = args[i]
            switch arg {
            case "--file":
                i += 1
                guard i < args.count else {
                    fputs("--file requires a path\n", stderr)
                    return 2
                }
                files.append((args[i] as NSString).standardizingPath)
            case "--session":
                i += 1
                guard i < args.count else {
                    fputs("--session requires a name\n", stderr)
                    return 2
                }
                session = args[i]
            case "--model":
                i += 1
                guard i < args.count else {
                    fputs("--model requires an id\n", stderr)
                    return 2
                }
                model = args[i]
            case "--json":
                jsonOutput = true
            case "--new":
                newSession = true
            case "--source":
                i += 1
                guard i < args.count else {
                    fputs("--source requires a tag\n", stderr)
                    return 2
                }
                sourceTag = args[i]
            case "--no-launch":
                launchApp = false
            case "-h", "--help":
                printUsage(to: .standardOutput)
                return 0
            default:
                if arg.hasPrefix("-") {
                    fputs("Unknown option: \(arg)\n", stderr)
                    return 2
                }
                promptParts.append(arg)
            }
            i += 1
        }

        var prompt = promptParts.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        if prompt.isEmpty, !isatty(STDIN_FILENO).boolValue {
            let data = FileHandle.standardInput.readDataToEndOfFile()
            prompt = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        if prompt.isEmpty && files.isEmpty {
            fputs("Prompt or --file is required.\n", stderr)
            return 2
        }

        let request = CLISocketRequest(
            id: UUID().uuidString,
            prompt: prompt,
            files: files,
            session: session,
            model: model,
            newSession: newSession,
            sourceTag: sourceTag,
            jsonOutput: jsonOutput
        )

        if let result = tryConnect(request: request) {
            return emit(result, jsonOutput: jsonOutput)
        }

        if launchApp {
            launchMeoFind()
            let deadline = Date().addingTimeInterval(3.5)
            while Date() < deadline {
                Thread.sleep(forTimeInterval: 0.15)
                if let result = tryConnect(request: request) {
                    return emit(result, jsonOutput: jsonOutput)
                }
            }
        }

        // 兜底：直连 API 并写入会话文件
        do {
            let fallback = try CLIFallback.run(request: request)
            return emit(fallback, jsonOutput: jsonOutput)
        } catch {
            fputs("meofind: \(error.localizedDescription)\n", stderr)
            return 1
        }
    }

    private static func emit(_ result: CLIResult, jsonOutput: Bool) -> Int32 {
        if let error = result.error {
            fputs("meofind: \(error)\n", stderr)
            return 1
        }
        let reply = result.reply ?? ""
        if jsonOutput {
            let payload: [String: String] = [
                "reply": reply,
                "sessionId": result.sessionId ?? "",
            ]
            if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
               let text = String(data: data, encoding: .utf8) {
                print(text)
            }
        } else {
            print(reply)
        }
        return 0
    }

    private static func tryConnect(request: CLISocketRequest) -> CLIResult? {
        CLISocketClient.send(request)
    }

    private static func launchMeoFind() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-g", "-b", "com.explorer.app"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
    }
}

private extension Int32 {
    var boolValue: Bool { self != 0 }
}

// MARK: - Shared path / protocol (CLI 独立编译，与 App 侧字段对齐)

private enum SupportPaths {
    static var directory: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return support.appendingPathComponent("Explorer", isDirectory: true)
    }

    static var socketPath: String {
        directory.appendingPathComponent("ai.sock").path
    }

    static var sessionsURL: URL {
        directory.appendingPathComponent("ai-sessions.json")
    }

    static var providersURL: URL {
        directory.appendingPathComponent("ai-providers.json")
    }
}

private struct CLISocketRequest: Codable {
    var id: String
    var prompt: String
    var files: [String]
    var session: String?
    var model: String?
    var newSession: Bool
    var sourceTag: String
    var jsonOutput: Bool
}

private struct CLIEnvelope: Codable {
    var type: String
    var id: String
    var request: CLISocketRequest?
    var text: String?
    var reply: String?
    var sessionId: String?
    var message: String?
}

private struct CLIResult {
    var reply: String?
    var sessionId: String?
    var error: String?
}

private enum CLISocketClient {
    static func send(_ request: CLISocketRequest) -> CLIResult? {
        let path = SupportPaths.socketPath
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(path.utf8CString)
        guard pathBytes.count <= MemoryLayout.size(ofValue: addr.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &addr.sun_path) { dest in
            pathBytes.withUnsafeBytes { src in
                dest.copyMemory(from: src)
            }
        }

        let connected = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                connect(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connected == 0 else { return nil }

        let outbound = CLIEnvelope(
            type: "request",
            id: request.id,
            request: request,
            text: nil,
            reply: nil,
            sessionId: nil,
            message: nil
        )
        guard let payload = try? JSONEncoder().encode(outbound) else { return nil }
        var line = payload
        line.append(0x0A)
        guard writeAll(line, to: fd) else { return nil }

        var assembled = ""
        while let data = readLine(from: fd) {
            guard let env = try? JSONDecoder().decode(CLIEnvelope.self, from: data) else { continue }
            switch env.type {
            case "delta":
                assembled += env.text ?? ""
            case "done":
                return CLIResult(reply: env.reply ?? assembled, sessionId: env.sessionId, error: nil)
            case "error":
                return CLIResult(reply: nil, sessionId: nil, error: env.message ?? "unknown error")
            default:
                continue
            }
        }
        if assembled.isEmpty { return nil }
        return CLIResult(reply: assembled, sessionId: nil, error: nil)
    }

    private static func readLine(from fd: Int32) -> Data? {
        var buffer = Data()
        var byte: UInt8 = 0
        while true {
            let n = read(fd, &byte, 1)
            if n <= 0 { return buffer.isEmpty ? nil : buffer }
            if byte == 0x0A { break }
            buffer.append(byte)
        }
        return buffer
    }

    private static func writeAll(_ data: Data, to fd: Int32) -> Bool {
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return false }
            var written = 0
            while written < data.count {
                let n = write(fd, base.advanced(by: written), data.count - written)
                if n <= 0 { return false }
                written += n
            }
            return true
        }
    }
}

// MARK: - Fallback（App 未运行时直连）

private enum CLIFallback {
    enum Error: LocalizedError {
        case noProvider
        case missingKey
        case http(Int, String)
        case empty

        var errorDescription: String? {
            switch self {
            case .noProvider: return "No AI provider configured. Open MeoFind → Settings → AI."
            case .missingKey: return "API key missing for the default provider."
            case .http(let code, let body): return "HTTP \(code): \(String(body.prefix(160)))"
            case .empty: return "Empty model response."
            }
        }
    }

    static func run(request: CLISocketRequest) throws -> CLIResult {
        let config = try loadProviderConfig()
        let reply = try complete(config: config, prompt: buildPrompt(request: request))
        let sessionId = try appendSession(request: request, reply: reply)
        return CLIResult(reply: reply, sessionId: sessionId, error: nil)
    }

    private static func buildPrompt(request: CLISocketRequest) -> String {
        var parts: [String] = []
        for path in request.files {
            if let body = try? String(contentsOfFile: path, encoding: .utf8) {
                let clipped = body.count > 48_000 ? String(body.prefix(48_000)) + "\n...(truncated)" : body
                parts.append("### File: \(path)\n\(clipped)")
            } else {
                parts.append("### Path: \(path)\n(binary or unreadable)")
            }
        }
        let prompt = request.prompt
        if parts.isEmpty { return prompt }
        return parts.joined(separator: "\n\n") + "\n\n" + prompt
    }

    private struct ProvidersFile: Codable {
        var providers: [Provider]
    }

    private struct Provider: Codable {
        var id: UUID
        var kind: String
        var displayName: String
        var baseURL: String
        var apiKeyRef: String?
        var models: [Model]
        var enabled: Bool
    }

    private struct Model: Codable {
        var id: UUID
        var modelID: String
        var displayName: String
    }

    private struct Resolved {
        var provider: Provider
        var model: Model
        var apiKey: String?
    }

    private static func loadProviderConfig() throws -> Resolved {
        let url = SupportPaths.providersURL
        let data = try Data(contentsOf: url)
        let file = try JSONDecoder().decode(ProvidersFile.self, from: data)
        let enabled = file.providers.filter(\.enabled)
        guard let provider = enabled.first, let model = provider.models.first else {
            throw Error.noProvider
        }
        let key: String?
        if let account = provider.apiKeyRef {
            key = try loadKeychain(account: account)
        } else {
            key = nil
        }
        if provider.kind != "ollama", (key ?? "").isEmpty {
            throw Error.missingKey
        }
        return Resolved(provider: provider, model: model, apiKey: key)
    }

    private static func loadKeychain(account: String) throws -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.explorer.app.ai",
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func complete(config: Resolved, prompt: String) throws -> String {
        if config.provider.kind == "anthropic" {
            return try completeAnthropic(config: config, prompt: prompt)
        }
        return try completeOpenAICompatible(config: config, prompt: prompt)
    }

    private static func completeOpenAICompatible(config: Resolved, prompt: String) throws -> String {
        var base = config.provider.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if config.provider.kind == "ollama", !base.hasSuffix("/v1") {
            base += "/v1"
        }
        guard let url = URL(string: base + "/chat/completions") else { throw Error.empty }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let key = config.apiKey, !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        let body: [String: Any] = [
            "model": config.model.modelID,
            "stream": false,
            "messages": [
                ["role": "user", "content": prompt],
            ],
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try syncData(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw Error.http(status, String(data: data, encoding: .utf8) ?? "")
        }
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let choices = json?["choices"] as? [[String: Any]]
        let message = choices?.first?["message"] as? [String: Any]
        let content = message?["content"] as? String
        guard let content, !content.isEmpty else { throw Error.empty }
        return content
    }

    private static func completeAnthropic(config: Resolved, prompt: String) throws -> String {
        let base = config.provider.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: base + "/v1/messages") else { throw Error.empty }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(config.apiKey ?? "", forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        let body: [String: Any] = [
            "model": config.model.modelID,
            "max_tokens": 4096,
            "messages": [
                ["role": "user", "content": prompt],
            ],
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try syncData(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw Error.http(status, String(data: data, encoding: .utf8) ?? "")
        }
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let content = json?["content"] as? [[String: Any]]
        let text = content?.compactMap { $0["text"] as? String }.joined()
        guard let text, !text.isEmpty else { throw Error.empty }
        return text
    }

    private static func syncData(for request: URLRequest) throws -> (Data, URLResponse) {
        let semaphore = DispatchSemaphore(value: 0)
        var result: Result<(Data, URLResponse), Swift.Error>!
        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error {
                result = .failure(error)
            } else if let data, let response {
                result = .success((data, response))
            } else {
                result = .failure(Error.empty)
            }
            semaphore.signal()
        }.resume()
        semaphore.wait()
        return try result.get()
    }

    private static func appendSession(request: CLISocketRequest, reply: String) throws -> String {
        try FileManager.default.createDirectory(at: SupportPaths.directory, withIntermediateDirectories: true)
        struct Payload: Codable {
            var sessions: [Session]
        }
        struct Session: Codable {
            var id: UUID
            var title: String
            var createdAt: TimeInterval
            var updatedAt: TimeInterval
            var sourceTag: String
            var pinned: Bool
            var messages: [Message]
        }
        struct Message: Codable {
            var id: UUID
            var role: String
            var content: String
            var createdAt: TimeInterval
            var modelID: String?
            var providerID: UUID?
            var tokenUsageJSON: String?
            var attachmentNames: [String]?
        }

        let decoder = JSONDecoder()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        var payload = Payload(sessions: [])
        if let data = try? Data(contentsOf: SupportPaths.sessionsURL),
           let existing = try? decoder.decode(Payload.self, from: data) {
            payload = existing
        }

        let now = Date().timeIntervalSince1970
        let sessionName = request.session?.trimmingCharacters(in: .whitespacesAndNewlines)
        let session: Session
        if request.newSession || sessionName == nil {
            session = Session(
                id: UUID(),
                title: (sessionName?.isEmpty == false) ? sessionName! : String(request.prompt.prefix(36)),
                createdAt: now,
                updatedAt: now,
                sourceTag: request.sourceTag.isEmpty ? "cli-fallback" : request.sourceTag + "-fallback",
                pinned: false,
                messages: []
            )
            payload.sessions.insert(session, at: 0)
        } else if let idx = payload.sessions.firstIndex(where: { $0.title == sessionName }) {
            session = payload.sessions[idx]
        } else {
            session = Session(
                id: UUID(),
                title: sessionName!,
                createdAt: now,
                updatedAt: now,
                sourceTag: request.sourceTag.isEmpty ? "cli-fallback" : request.sourceTag + "-fallback",
                pinned: false,
                messages: []
            )
            payload.sessions.insert(session, at: 0)
        }

        guard let index = payload.sessions.firstIndex(where: { $0.id == session.id }) else {
            throw Error.empty
        }
        let userPrompt: String
        if request.files.isEmpty {
            userPrompt = request.prompt
        } else {
            userPrompt = buildPrompt(request: request)
        }
        payload.sessions[index].messages.append(
            Message(id: UUID(), role: "user", content: userPrompt, createdAt: now, attachmentNames: request.files.map { URL(fileURLWithPath: $0).lastPathComponent })
        )
        payload.sessions[index].messages.append(
            Message(id: UUID(), role: "assistant", content: reply, createdAt: now)
        )
        payload.sessions[index].updatedAt = now
        let data = try encoder.encode(payload)
        try data.write(to: SupportPaths.sessionsURL, options: [.atomic])
        return payload.sessions[index].id.uuidString
    }
}
