import Foundation

enum AIProviderKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case openAI
    case anthropic
    case deepSeek
    case qwen
    case kimi
    case zhipu
    case ollama
    case openAICompatible

    var id: String { rawValue }

    var requiresAPIKey: Bool {
        switch self {
        case .ollama: return false
        default: return true
        }
    }

    var defaultDisplayName: String {
        switch self {
        case .openAI: return "OpenAI"
        case .anthropic: return "Anthropic"
        case .deepSeek: return "DeepSeek"
        case .qwen: return "Qwen"
        case .kimi: return "Kimi"
        case .zhipu: return "Zhipu GLM"
        case .ollama: return "Ollama"
        case .openAICompatible: return "OpenAI Compatible"
        }
    }

    var defaultBaseURL: String {
        switch self {
        case .openAI: return "https://api.openai.com/v1"
        case .anthropic: return "https://api.anthropic.com"
        case .deepSeek: return "https://api.deepseek.com/v1"
        case .qwen: return "https://dashscope.aliyuncs.com/compatible-mode/v1"
        case .kimi: return "https://api.moonshot.cn/v1"
        case .zhipu: return "https://open.bigmodel.cn/api/paas/v4"
        case .ollama: return "http://localhost:11434"
        case .openAICompatible: return "http://localhost:8080/v1"
        }
    }
}

enum AIModelCapability: String, Codable, CaseIterable, Identifiable, Sendable {
    case text
    case vision
    case code
    case longContext

    var id: String { rawValue }
}

struct AIModelConfig: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var modelID: String
    var displayName: String
    var capabilities: [AIModelCapability]
    var contextWindowTokens: Int?

    init(
        id: UUID = UUID(),
        modelID: String,
        displayName: String,
        capabilities: [AIModelCapability] = [.text],
        contextWindowTokens: Int? = nil
    ) {
        self.id = id
        self.modelID = modelID
        self.displayName = displayName
        self.capabilities = capabilities
        self.contextWindowTokens = contextWindowTokens
    }
}

struct AIProviderConfig: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var kind: AIProviderKind
    var displayName: String
    var baseURL: String
    /// API Key 文件中的条目 id；无 Key 时为 nil（如 Ollama）。
    var apiKeyRef: String?
    var models: [AIModelConfig]
    var enabled: Bool

    init(
        id: UUID = UUID(),
        kind: AIProviderKind,
        displayName: String? = nil,
        baseURL: String? = nil,
        apiKeyRef: String? = nil,
        models: [AIModelConfig] = [],
        enabled: Bool = true
    ) {
        self.id = id
        self.kind = kind
        self.displayName = displayName ?? kind.defaultDisplayName
        self.baseURL = baseURL ?? kind.defaultBaseURL
        self.apiKeyRef = apiKeyRef
        self.models = models.isEmpty ? AIProviderPresets.models(for: kind) : models
        self.enabled = enabled
    }
}

/// 引用「某供应商下的某模型配置」。
struct AIModelRef: Codable, Equatable, Hashable, Sendable {
    var providerID: UUID
    var modelConfigID: UUID
}

struct AIDefaultModelSelection: Codable, Equatable, Sendable {
    var global: AIModelRef?
    var vision: AIModelRef?
    var code: AIModelRef?
    var longContext: AIModelRef?

    static let empty = AIDefaultModelSelection()
}

enum AIProviderPresets {
    static func makeProvider(kind: AIProviderKind) -> AIProviderConfig {
        AIProviderConfig(kind: kind, models: models(for: kind))
    }

    static func models(for kind: AIProviderKind) -> [AIModelConfig] {
        switch kind {
        case .openAI:
            return [
                AIModelConfig(modelID: "gpt-4.1", displayName: "GPT-4.1", capabilities: [.text, .code, .vision]),
                AIModelConfig(modelID: "gpt-4.1-mini", displayName: "GPT-4.1 mini", capabilities: [.text, .code]),
                AIModelConfig(modelID: "gpt-4o", displayName: "GPT-4o", capabilities: [.text, .vision, .code]),
            ]
        case .anthropic:
            return [
                AIModelConfig(
                    modelID: "claude-sonnet-4-5",
                    displayName: "Claude Sonnet 4.5",
                    capabilities: [.text, .code, .vision, .longContext],
                    contextWindowTokens: 200_000
                ),
                AIModelConfig(
                    modelID: "claude-haiku-4-5",
                    displayName: "Claude Haiku 4.5",
                    capabilities: [.text, .code]
                ),
            ]
        case .deepSeek:
            return [
                AIModelConfig(modelID: "deepseek-chat", displayName: "DeepSeek Chat", capabilities: [.text, .code]),
                AIModelConfig(modelID: "deepseek-reasoner", displayName: "DeepSeek Reasoner", capabilities: [.text, .code]),
            ]
        case .qwen:
            return [
                AIModelConfig(modelID: "qwen-plus", displayName: "Qwen Plus", capabilities: [.text, .code]),
                AIModelConfig(modelID: "qwen-vl-plus", displayName: "Qwen VL Plus", capabilities: [.text, .vision]),
                AIModelConfig(
                    modelID: "qwen-long",
                    displayName: "Qwen Long",
                    capabilities: [.text, .longContext],
                    contextWindowTokens: 1_000_000
                ),
            ]
        case .kimi:
            return [
                AIModelConfig(
                    modelID: "moonshot-v1-128k",
                    displayName: "Moonshot 128k",
                    capabilities: [.text, .longContext],
                    contextWindowTokens: 128_000
                ),
                AIModelConfig(modelID: "moonshot-v1-32k", displayName: "Moonshot 32k", capabilities: [.text]),
            ]
        case .zhipu:
            return [
                AIModelConfig(modelID: "glm-4-plus", displayName: "GLM-4 Plus", capabilities: [.text, .code]),
                AIModelConfig(modelID: "glm-4v-plus", displayName: "GLM-4V Plus", capabilities: [.text, .vision]),
            ]
        case .ollama:
            return [
                AIModelConfig(modelID: "llama3.2", displayName: "Llama 3.2", capabilities: [.text]),
                AIModelConfig(modelID: "llava", displayName: "LLaVA", capabilities: [.text, .vision]),
            ]
        case .openAICompatible:
            return [
                AIModelConfig(modelID: "default", displayName: "Default", capabilities: [.text]),
            ]
        }
    }
}
