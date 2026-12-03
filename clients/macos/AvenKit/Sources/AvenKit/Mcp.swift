import Foundation

public enum McpLimits {
    public static let maxHeaders = 10
    public static let maxServerName = 40
    public static let maxAccessTokenName = 60
}

public enum McpConnectSnippets {
    public static func claudeCodeCommand(endpointURL: String, token: String) -> String {
        "claude mcp add --transport http aven \(endpointURL) --header \"Authorization: Bearer \(token)\""
    }

    public static func jsonConfig(endpointURL: String, token: String) -> String {
        let payload: [String: Any] = [
            "mcpServers": [
                "aven": [
                    "url": endpointURL,
                    "headers": [
                        "Authorization": "Bearer \(token)",
                    ],
                ],
            ],
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8)
        else {
            return "{}"
        }
        return text.replacingOccurrences(of: "\\/", with: "/")
    }
}
