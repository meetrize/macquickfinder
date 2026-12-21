import Foundation

enum WebResearchDoctorStatus: String, Sendable {
    case green
    case yellow
    case red
    case unknown
}

struct WebResearchDoctorReport: Equatable, Sendable {
    var status: WebResearchDoctorStatus
    var summary: String
    var detail: String

    static let unknown = WebResearchDoctorReport(
        status: .unknown,
        summary: "",
        detail: ""
    )
}

/// 探测 Light/Deep 运行时是否可用（不发起真实搜索）。
enum WebResearchRuntimeDoctor {
    static func probe(runtime: WebSearchRuntimeConfig, gate: WebResearchGate) async -> WebResearchDoctorReport {
        if gate == .off {
            return WebResearchDoctorReport(
                status: .yellow,
                summary: L10n.Settings.AI.WebResearch.doctorGateOff,
                detail: L10n.Settings.AI.WebResearch.doctorGateOffDetail
            )
        }

        // 级联优先：元宝 / open-websearch 任一就绪 → 绿/黄，不因 TinySearch 红灯封死。
        var cascadeNotes: [String] = []
        if runtime.yuanbaoEnabled {
            if YuanbaoCredentialsStore.hasCredentials() {
                cascadeNotes.append(L10n.Settings.AI.WebResearch.doctorYuanbaoReady)
            } else {
                cascadeNotes.append(L10n.Settings.AI.WebResearch.doctorYuanbaoMissing)
            }
        }
        if runtime.openWebSearchEnabled {
            if OpenWebSearchAdapter.resolveNpxPath() != nil {
                cascadeNotes.append(L10n.Settings.AI.WebResearch.doctorOpenWebReady)
            } else {
                cascadeNotes.append(L10n.Settings.AI.WebResearch.doctorOpenWebMissing)
            }
        }

        let yuanbaoOK = runtime.yuanbaoEnabled && YuanbaoCredentialsStore.hasCredentials()
        let openOK = runtime.openWebSearchEnabled && OpenWebSearchAdapter.resolveNpxPath() != nil
        if yuanbaoOK || openOK {
            let tinyNote: String
            switch runtime.lightBackend {
            case .none:
                tinyNote = L10n.Settings.AI.WebResearch.doctorTinySkipped
            case .tinysearchMCP, .tinysearchHTTP:
                let tiny = await probeTinyOrHTTP(runtime: runtime)
                tinyNote = "TinySearch: \(tiny.summary)"
            }
            let detail = (cascadeNotes + [tinyNote]).joined(separator: "\n")
            return WebResearchDoctorReport(
                status: .green,
                summary: L10n.Settings.AI.WebResearch.doctorCascadeOK,
                detail: detail
            )
        }

        switch runtime.lightBackend {
        case .none:
            return WebResearchDoctorReport(
                status: .red,
                summary: L10n.Settings.AI.WebResearch.doctorNoBackend,
                detail: (cascadeNotes + [L10n.Settings.AI.WebResearch.doctorNoBackendDetail])
                    .joined(separator: "\n")
            )
        case .tinysearchMCP, .tinysearchHTTP:
            return await probeTinyOrHTTP(runtime: runtime)
        }
    }

    private static func probeTinyOrHTTP(runtime: WebSearchRuntimeConfig) async -> WebResearchDoctorReport {
        switch runtime.lightBackend {
        case .tinysearchMCP:
            return await probeTinySearchMCP(runtime: runtime)
        case .tinysearchHTTP:
            return await probeHTTP(baseURL: runtime.lightBaseURL)
        case .none:
            return WebResearchDoctorReport(
                status: .red,
                summary: L10n.Settings.AI.WebResearch.doctorNoBackend,
                detail: L10n.Settings.AI.WebResearch.doctorNoBackendDetail
            )
        }
    }

    private static func probeTinySearchMCP(runtime: WebSearchRuntimeConfig) async -> WebResearchDoctorReport {
        let exe = runtime.resolvedLightExecutable()
        let resolved = resolveExecutablePath(exe)
        guard let path = resolved else {
            return WebResearchDoctorReport(
                status: .red,
                summary: L10n.Settings.AI.WebResearch.doctorMissingUVX,
                detail: L10n.Settings.AI.WebResearch.doctorMissingUVXDetail
            )
        }

        // `tinysearch doctor`：检查已有安装，不强制下载。
        var args = runtime.resolvedLightArguments()
        if args.last == "tinysearch" {
            args.append("doctor")
        } else if !args.contains("doctor") {
            args.append("doctor")
        }

        let result = await runProcess(
            executable: path,
            arguments: args,
            timeoutSeconds: 25,
            environment: TinySearchRuntimeSupport.processEnvironment(runtime: runtime)
        )
        if result.timedOut {
            return WebResearchDoctorReport(
                status: .yellow,
                summary: L10n.Settings.AI.WebResearch.doctorTimeout,
                detail: L10n.Settings.AI.WebResearch.doctorTimeoutDetail
            )
        }
        if result.exitCode == 0 {
            return WebResearchDoctorReport(
                status: .green,
                summary: L10n.Settings.AI.WebResearch.doctorOK,
                detail: String(result.stdout.prefix(400))
            )
        }

        // uvx 存在但 doctor 失败：黄（可试安装），仍允许用户尝试 search。
        let combined = (result.stderr + "\n" + result.stdout).trimmingCharacters(in: .whitespacesAndNewlines)
        return WebResearchDoctorReport(
            status: .yellow,
            summary: L10n.Settings.AI.WebResearch.doctorNeedsSetup,
            detail: combined.isEmpty
                ? L10n.Settings.AI.WebResearch.doctorNeedsSetupDetail
                : String(combined.prefix(600))
        )
    }

    private static func probeHTTP(baseURL: String) async -> WebResearchDoctorReport {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return WebResearchDoctorReport(
                status: .red,
                summary: L10n.Settings.AI.WebResearch.doctorBadURL,
                detail: trimmed
            )
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 8
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<500).contains(code) {
                return WebResearchDoctorReport(
                    status: .green,
                    summary: L10n.Settings.AI.WebResearch.doctorHTTPOK,
                    detail: "HTTP \(code)"
                )
            }
            return WebResearchDoctorReport(
                status: .red,
                summary: L10n.Settings.AI.WebResearch.doctorHTTPFail,
                detail: "HTTP \(code)"
            )
        } catch {
            return WebResearchDoctorReport(
                status: .red,
                summary: L10n.Settings.AI.WebResearch.doctorHTTPFail,
                detail: error.localizedDescription
            )
        }
    }

    static func resolveExecutablePath(_ nameOrPath: String) -> String? {
        let trimmed = nameOrPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.contains("/") {
            return FileManager.default.isExecutableFile(atPath: trimmed) ? trimmed : nil
        }
        let pathEnv = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        let extras = [
            "\(NSHomeDirectory())/.local/bin",
            "/opt/homebrew/bin",
            "/usr/local/bin",
        ]
        let dirs = extras + pathEnv.split(separator: ":").map(String.init)
        for dir in dirs {
            let candidate = (dir as NSString).appendingPathComponent(trimmed)
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    private struct ProcessResult {
        var exitCode: Int32
        var stdout: String
        var stderr: String
        var timedOut: Bool
    }

    private static func runProcess(
        executable: String,
        arguments: [String],
        timeoutSeconds: TimeInterval,
        environment: [String: String]? = nil
    ) async -> ProcessResult {
        await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            let outPipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe
            process.standardInput = FileHandle.nullDevice

            if let environment {
                process.environment = environment
            } else {
                var env = ProcessInfo.processInfo.environment
                let path = env["PATH"] ?? ""
                let extras = "\(NSHomeDirectory())/.local/bin:/opt/homebrew/bin:/usr/local/bin"
                env["PATH"] = path.isEmpty ? extras : "\(extras):\(path)"
                process.environment = env
            }

            let lock = NSLock()
            var resumed = false
            func finish(_ result: ProcessResult) {
                lock.lock()
                defer { lock.unlock() }
                guard !resumed else { return }
                resumed = true
                continuation.resume(returning: result)
            }

            let timer = DispatchSource.makeTimerSource(queue: .global())
            timer.schedule(deadline: .now() + timeoutSeconds)
            timer.setEventHandler {
                if process.isRunning {
                    process.terminate()
                    finish(ProcessResult(exitCode: -1, stdout: "", stderr: "", timedOut: true))
                }
            }
            timer.resume()

            process.terminationHandler = { proc in
                timer.cancel()
                let out = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                let err = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                finish(ProcessResult(
                    exitCode: proc.terminationStatus,
                    stdout: out,
                    stderr: err,
                    timedOut: false
                ))
            }

            do {
                try process.run()
            } catch {
                timer.cancel()
                finish(ProcessResult(
                    exitCode: -1,
                    stdout: "",
                    stderr: error.localizedDescription,
                    timedOut: false
                ))
            }
        }
    }
}
