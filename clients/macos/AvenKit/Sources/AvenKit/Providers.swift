import Foundation

public enum ProviderCatalog {
    public struct Preset: Identifiable, Equatable, Sendable {
        public let id: String
        public let name: String
        public let description: String
        public let baseUrl: String
        public let needsKey: Bool
        public let keyPlaceholder: String

        public init(
            id: String,
            name: String,
            description: String,
            baseUrl: String,
            needsKey: Bool,
            keyPlaceholder: String
        ) {
            self.id = id
            self.name = name
            self.description = description
            self.baseUrl = baseUrl
            self.needsKey = needsKey
            self.keyPlaceholder = keyPlaceholder
        }
    }

    public static let allKinds: [String] = [
        "openai",
        "anthropic",
        "gemini",
        "bedrock",
        "vertex",
        "azure",
        "openai-compatible",
        "claude-subscription",
        "codex-subscription",
    ]

    public static let featuredKinds: [String] = [
        "claude-subscription",
        "codex-subscription",
    ]

    public static let manyKinds: Set<String> = [
        "openai-compatible",
        "bedrock",
        "vertex",
    ]

    public static let labels: [String: String] = [
        "openai": "OpenAI",
        "anthropic": "Anthropic",
        "gemini": "Google Gemini",
        "bedrock": "Amazon Bedrock",
        "vertex": "Google Vertex AI",
        "azure": "Azure OpenAI",
        "openai-compatible": "OpenAI-compatible",
        "claude-subscription": "Claude subscription",
        "codex-subscription": "Codex subscription",
    ]

    public static let descriptions: [String: String] = [
        "openai": "GPT models through the OpenAI API.",
        "anthropic": "Claude models through the Anthropic API.",
        "gemini": "Gemini models through the Google AI Studio API.",
        "bedrock": "Models served by Amazon Bedrock, with a Bedrock API key.",
        "vertex": "Gemini and other models in a Google Cloud project, through a service account.",
        "azure": "Models you have deployed in an Azure OpenAI resource.",
        "openai-compatible": "Any server that speaks the OpenAI API, such as Ollama or vLLM.",
        "claude-subscription":
            "Claude Pro or Max, through the Claude Agent SDK, with a setup token from claude setup-token.",
        "codex-subscription":
            "GPT models on the Codex SDK, on your ChatGPT subscription, instead of Aven's own agent.",
    ]

    public static let keyPlaceholders: [String: String] = [
        "openai": "sk-…",
        "anthropic": "sk-ant-…",
        "gemini": "AIza…",
        "bedrock": "Amazon Bedrock API key",
        "vertex": "Service account JSON key, or an access token",
        "azure": "Key 1 or Key 2 from the resource",
        "openai-compatible": "sk-…",
        "claude-subscription": "sk-ant-oat01-…",
        "codex-subscription": "",
    ]

    public static let modelWaiting: [String: String] = [
        "openai": "Enter your API key to load models",
        "anthropic": "Enter your API key to load models",
        "gemini": "Enter your API key to load models",
        "bedrock": "Enter the region and key to load models",
        "vertex": "Enter the project, location and credential to load models",
        "azure": "Enter the resource URL and key to load deployments",
        "openai-compatible": "Enter the base URL to load models",
        "claude-subscription": "The models your subscription runs",
        "codex-subscription": "The models your ChatGPT plan runs",
    ]

    public static let presets: [Preset] = [
        Preset(
            id: "openrouter",
            name: "OpenRouter",
            description: "Many vendors' models through one OpenRouter key.",
            baseUrl: "https://openrouter.ai/api/v1",
            needsKey: true,
            keyPlaceholder: "sk-or-…"
        ),
        Preset(
            id: "groq",
            name: "Groq",
            description: "Fast open models on Groq's hardware.",
            baseUrl: "https://api.groq.com/openai/v1",
            needsKey: true,
            keyPlaceholder: "gsk_…"
        ),
        Preset(
            id: "deepseek",
            name: "DeepSeek",
            description: "DeepSeek chat and reasoning models.",
            baseUrl: "https://api.deepseek.com",
            needsKey: true,
            keyPlaceholder: "sk-…"
        ),
        Preset(
            id: "mistral",
            name: "Mistral",
            description: "Mistral and Codestral models through La Plateforme.",
            baseUrl: "https://api.mistral.ai/v1",
            needsKey: true,
            keyPlaceholder: "Mistral API key"
        ),
        Preset(
            id: "xai",
            name: "xAI",
            description: "Grok models through the xAI API.",
            baseUrl: "https://api.x.ai/v1",
            needsKey: true,
            keyPlaceholder: "xai-…"
        ),
        Preset(
            id: "alibaba",
            name: "Alibaba",
            description: "Qwen and other models through Alibaba Cloud Model Studio (international).",
            baseUrl: "https://dashscope-intl.aliyuncs.com/compatible-mode/v1",
            needsKey: true,
            keyPlaceholder: "sk-…"
        ),
        Preset(
            id: "opencode-go",
            name: "OpenCode Go",
            description: "Open coding models on the OpenCode Go subscription.",
            baseUrl: "https://opencode.ai/inference/go/openai/v1",
            needsKey: true,
            keyPlaceholder: "OpenCode API key"
        ),
        Preset(
            id: "moonshot",
            name: "Moonshot",
            description: "Kimi models through the Moonshot AI platform.",
            baseUrl: "https://api.moonshot.ai/v1",
            needsKey: true,
            keyPlaceholder: "sk-…"
        ),
        Preset(
            id: "zai",
            name: "Z.ai",
            description: "GLM models through the Z.ai API.",
            baseUrl: "https://api.z.ai/api/paas/v4",
            needsKey: true,
            keyPlaceholder: "Z.ai API key"
        ),
        Preset(
            id: "ollama",
            name: "Ollama",
            description: "Models running on this machine with Ollama, no key needed.",
            baseUrl: "http://localhost:11434/v1",
            needsKey: false,
            keyPlaceholder: "Not needed"
        ),
    ]

    public static func label(for kind: String) -> String {
        labels[kind] ?? kind
    }

    public static func description(for kind: String) -> String {
        descriptions[kind] ?? ""
    }

    public static func isSubscription(_ kind: String) -> Bool {
        kind == "claude-subscription" || kind == "codex-subscription"
    }

    public static func preset(of provider: ProviderSummary) -> Preset? {
        preset(kind: provider.kind, baseUrl: provider.baseUrl)
    }

    public static func preset(kind: String, baseUrl: String?) -> Preset? {
        guard kind == "openai-compatible", let baseUrl else {
            return nil
        }
        let normalized = baseUrl.replacingOccurrences(of: "/+$", with: "", options: .regularExpression)
        return presets.first { $0.baseUrl == normalized }
    }

    public static func bedrockBaseUrl(region: String) -> String {
        "https://bedrock-mantle.\(region).api.aws/v1"
    }

    public static func bedrockRegion(of baseUrl: String?) -> String? {
        guard let baseUrl else { return nil }
        let pattern = #"^https://bedrock-mantle\.([a-z]{2}(?:-[a-z]+)+-\d+)\.api\.aws/v1/?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
            let match = regex.firstMatch(in: baseUrl, range: NSRange(baseUrl.startIndex..., in: baseUrl)),
            let range = Range(match.range(at: 1), in: baseUrl)
        else { return nil }
        return String(baseUrl[range])
    }

    public static func vertexBaseUrl(project: String, location: String) -> String {
        let host = location == "global" ? "aiplatform" : "\(location)-aiplatform"
        return "https://\(host).googleapis.com/v1/projects/\(project)/locations/\(location)/endpoints/openapi"
    }

    public static func vertexParts(of baseUrl: String?) -> (project: String, location: String)? {
        guard let baseUrl else { return nil }
        let pattern =
            #"^https://(?:aiplatform|([a-z]+(?:-[a-z0-9]+)+)-aiplatform)\.googleapis\.com/v1/projects/([a-z][a-z0-9-]{4,28}[a-z0-9])/locations/(global|[a-z]+(?:-[a-z0-9]+)+)/endpoints/openapi/?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
            let match = regex.firstMatch(in: baseUrl, range: NSRange(baseUrl.startIndex..., in: baseUrl)),
            let projectRange = Range(match.range(at: 2), in: baseUrl),
            let locationRange = Range(match.range(at: 3), in: baseUrl)
        else { return nil }
        let hostRegion: String? =
            Range(match.range(at: 1), in: baseUrl).map { String(baseUrl[$0]) }
        let project = String(baseUrl[projectRange])
        let location = String(baseUrl[locationRange])
        guard (hostRegion ?? "global") == location else { return nil }
        return (project, location)
    }
}
