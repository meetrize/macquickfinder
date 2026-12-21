import Combine
import Foundation

/// 联网检索设置与会话默认模式（UserDefaults + 运行时 JSON）。
@MainActor
final class WebResearchStore: ObservableObject {
    static let shared = WebResearchStore()

    /// 设置级门控。
    @Published var gate: WebResearchGate {
        didSet {
            UserDefaults.standard.set(gate.rawValue, forKey: AppPreferences.AI.webResearchGate)
        }
    }

    /// 新会话 / 芯片默认模式（`off` 时仍可被门控关掉出站）。
    @Published var defaultMode: WebResearchMode {
        didSet {
            UserDefaults.standard.set(defaultMode.rawValue, forKey: AppPreferences.AI.webResearchDefaultMode)
        }
    }

    @Published var runtime: WebSearchRuntimeConfig {
        didSet { persistRuntime() }
    }

    /// Doctor 最近一次结果（设置页展示；发消息前可再 refresh）。
    @Published private(set) var doctorReport: WebResearchDoctorReport = .unknown

    private let defaults = UserDefaults.standard
    private let runtimeURL: URL

    init(supportDirectory: URL? = nil) {
        let dir = supportDirectory ?? AISupportPaths.applicationSupportDirectory
        self.runtimeURL = dir
            .appendingPathComponent("AI", isDirectory: true)
            .appendingPathComponent("web-research-runtime.json")

        if let raw = defaults.string(forKey: AppPreferences.AI.webResearchGate),
           let gate = WebResearchGate(rawValue: raw) {
            self.gate = gate
        } else {
            self.gate = .off
        }

        if let raw = defaults.string(forKey: AppPreferences.AI.webResearchDefaultMode),
           let mode = WebResearchMode(rawValue: raw) {
            self.defaultMode = mode
        } else {
            self.defaultMode = .light
        }

        var loaded = Self.loadRuntime(from: runtimeURL) ?? .default
        loaded = Self.applyingSpeedDefaultsIfLegacy(loaded)
        self.runtime = loaded
    }

    /// 将仍停留在旧默认预算的配置软迁移到更快默认值（不覆盖用户刻意改大的值以外的历史默认）。
    private static func applyingSpeedDefaultsIfLegacy(_ config: WebSearchRuntimeConfig) -> WebSearchRuntimeConfig {
        var next = config
        if next.lightTimeoutSeconds == 45 { next.lightTimeoutSeconds = 25 }
        if next.maxToolRounds == 2 { next.maxToolRounds = 3 }
        if next.maxSearchResults == 5 { next.maxSearchResults = 3 }
        if next.maxFetchURLs == 3 { next.maxFetchURLs = 2 }
        if next.maxFetchChars == 12_000 { next.maxFetchChars = 6_000 }
        return next
    }

    /// 是否允许向 Registry 暴露联网工具。
    /// 元宝已配置 / open-websearch 可用 / TinySearch Doctor 绿黄 → 任一即可，避免单后端红灯整链封死。
    var toolsAllowed: Bool {
        guard gate != .off else { return false }
        if cascadeBackendReady { return true }
        switch doctorReport.status {
        case .green, .yellow:
            return true
        case .red, .unknown:
            return false
        }
    }

    /// 级联层是否已具备可出站后端（不依赖 TinySearch Doctor）。
    var cascadeBackendReady: Bool {
        if runtime.yuanbaoEnabled, YuanbaoCredentialsStore.hasCredentials() {
            return true
        }
        if runtime.openWebSearchEnabled, OpenWebSearchAdapter.resolveNpxPath() != nil {
            return true
        }
        return false
    }

    /// 有效会话模式：门控 off → 强制 off。
    func effectiveMode(_ sessionMode: WebResearchMode) -> WebResearchMode {
        guard gate != .off else { return .off }
        return sessionMode
    }

    func refreshDoctor() async {
        doctorReport = await WebResearchRuntimeDoctor.probe(runtime: runtime, gate: gate)
    }

    /// 测试或启动缓存注入。
    func applyDoctorReport(_ report: WebResearchDoctorReport) {
        doctorReport = report
    }

    func resetRuntimeToDefaults() {
        runtime = .default
    }

    private func persistRuntime() {
        AISupportPaths.ensureSupportDirectory()
        let dir = runtimeURL.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(runtime) else { return }
        try? data.write(to: runtimeURL, options: .atomic)
        WebResearchBootstrap.invalidateLightRuntimeIfNeeded()
    }

    private static func loadRuntime(from url: URL) -> WebSearchRuntimeConfig? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WebSearchRuntimeConfig.self, from: data)
    }
}
