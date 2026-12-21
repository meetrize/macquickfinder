import Foundation

/// 最小 MCP stdio 客户端（JSONL JSON-RPC）：仅 initialize + tools/call。
/// 不是通用 MCP Host；供 TinySearch / research 等固定后端复用。
actor MinimalMCPStdioClient {
    struct Config: Sendable {
        var executable: String
        var arguments: [String]
        var timeoutSeconds: TimeInterval
        /// 覆盖/追加到子进程环境（代理、TINYSEARCH_CONFIG_PATH 等）。
        var environment: [String: String] = [:]
    }

        enum ClientError: Error, LocalizedError {
        case executableNotFound(String)
        case launchFailed(String)
        case timedOut
        case cancelled
        case invalidResponse(String)
        case remoteError(String)

        var errorDescription: String? {
            switch self {
            case .executableNotFound(let p): return "Executable not found: \(p)"
            case .launchFailed(let m): return m
            case .timedOut: return "MCP call timed out"
            case .cancelled: return "MCP call cancelled"
            case .invalidResponse(let m): return m
            case .remoteError(let m): return m
            }
        }
    }

    private let config: Config
    private var process: Process?
    private var stdinHandle: FileHandle?
    private var stdoutBuffer = Data()
    private var nextID: Int = 1
    private var initialized = false

    init(config: Config) {
        self.config = config
    }

    /// 仅完成 initialize，不发起业务工具调用（用于后台预热）。
    func warmup() async throws {
        try await ensureSession()
    }

    func callTool(name: String, arguments: [String: Any]) async throws -> String {
        try await ensureSession()
        let id = nextID
        nextID += 1
        let payload: [String: Any] = [
            "jsonrpc": "2.0",
            "id": id,
            "method": "tools/call",
            "params": [
                "name": name,
                "arguments": arguments,
            ],
        ]
        try writeJSON(payload)
        let response = try await readResponse(matchingID: id)
        if let error = response["error"] as? [String: Any] {
            let message = (error["message"] as? String) ?? String(describing: error)
            throw ClientError.remoteError(message)
        }
        guard let result = response["result"] as? [String: Any] else {
            throw ClientError.invalidResponse("missing result")
        }
        return extractTextContent(from: result)
    }

    func shutdown() {
        initialized = false
        stdinHandle = nil
        if let process, process.isRunning {
            process.terminate()
        }
        self.process = nil
        stdoutBuffer = Data()
    }

    private func ensureSession() async throws {
        if initialized, let process, process.isRunning { return }
        shutdown()
        try startProcess()
        let initID = nextID
        nextID += 1
        try writeJSON([
            "jsonrpc": "2.0",
            "id": initID,
            "method": "initialize",
            "params": [
                "protocolVersion": "2024-11-05",
                "capabilities": [:] as [String: Any],
                "clientInfo": [
                    "name": "MeoFind",
                    "version": "1.0",
                ],
            ],
        ])
        _ = try await readResponse(matchingID: initID)
        try writeJSON([
            "jsonrpc": "2.0",
            "method": "notifications/initialized",
        ])
        initialized = true
    }

    private func startProcess() throws {
        let resolved = WebResearchRuntimeDoctor.resolveExecutablePath(config.executable)
            ?? config.executable
        guard FileManager.default.isExecutableFile(atPath: resolved)
            || WebResearchRuntimeDoctor.resolveExecutablePath(config.executable) != nil else {
            throw ClientError.executableNotFound(config.executable)
        }
        let path = WebResearchRuntimeDoctor.resolveExecutablePath(config.executable) ?? resolved

        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = config.arguments
        let inPipe = Pipe()
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardInput = inPipe
        process.standardOutput = outPipe
        process.standardError = errPipe
        var env: [String: String]
        if config.environment.isEmpty {
            env = ProcessInfo.processInfo.environment
            let extras = "\(NSHomeDirectory())/.local/bin:/opt/homebrew/bin:/usr/local/bin"
            let pathEnv = env["PATH"] ?? ""
            env["PATH"] = pathEnv.isEmpty ? extras : "\(extras):\(pathEnv)"
        } else {
            env = config.environment
        }
        process.environment = env

        outPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else { return }
            Task { await self.appendStdout(chunk) }
        }

        do {
            try process.run()
        } catch {
            throw ClientError.launchFailed(error.localizedDescription)
        }
        self.process = process
        self.stdinHandle = inPipe.fileHandleForWriting
    }

    private func appendStdout(_ data: Data) {
        stdoutBuffer.append(data)
    }

    private func writeJSON(_ object: [String: Any]) throws {
        guard let handle = stdinHandle else {
            throw ClientError.launchFailed("stdin closed")
        }
        let data = try JSONSerialization.data(withJSONObject: object, options: [])
        var line = data
        line.append(contentsOf: [0x0A]) // \n
        try handle.write(contentsOf: line)
    }

    private func readResponse(matchingID: Int) async throws -> [String: Any] {
        let deadline = Date().addingTimeInterval(config.timeoutSeconds)
        while Date() < deadline {
            if Task.isCancelled {
                shutdown()
                throw ClientError.cancelled
            }
            if let (json, rest) = Self.popJSONLine(from: stdoutBuffer) {
                stdoutBuffer = rest
                if let id = json["id"] as? Int, id == matchingID {
                    return json
                }
                if let id = json["id"] as? NSNumber, id.intValue == matchingID {
                    return json
                }
                // 跳过通知或其它 id
                continue
            }
            try await Task.sleep(nanoseconds: 40_000_000)
        }
        // 超时后必须拆掉会话，避免后续调用在僵尸进程上再空等一整段 timeout。
        shutdown()
        throw ClientError.timedOut
    }

    private static func popJSONLine(from buffer: Data) -> ([String: Any], Data)? {
        guard let nl = buffer.firstIndex(of: 0x0A) else { return nil }
        let line = buffer.subdata(in: buffer.startIndex..<nl)
        let rest = buffer.subdata(in: buffer.index(after: nl)..<buffer.endIndex)
        guard !line.isEmpty,
              let obj = try? JSONSerialization.jsonObject(with: line),
              let dict = obj as? [String: Any] else {
            return popJSONLine(from: rest).map { ($0.0, $0.1) } ?? nil
        }
        return (dict, rest)
    }

    private func extractTextContent(from result: [String: Any]) -> String {
        if let content = result["content"] as? [[String: Any]] {
            let texts = content.compactMap { item -> String? in
                if let t = item["text"] as? String { return t }
                return nil
            }
            if !texts.isEmpty {
                return texts.joined(separator: "\n")
            }
        }
        if let structured = result["structuredContent"] {
            if let data = try? JSONSerialization.data(withJSONObject: structured, options: [.prettyPrinted]),
               let s = String(data: data, encoding: .utf8) {
                return s
            }
        }
        if let data = try? JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted]),
           let s = String(data: data, encoding: .utf8) {
            return s
        }
        return String(describing: result)
    }
}
