import Foundation
import Testing
@testable import AvenKit

struct McpTests {
    @Test func headerInputEncodesExplicitNullForKeptSecret() throws {
        let input = McpServerInput(
            name: "Team notes",
            url: "https://mcp.example.com/mcp",
            target: .all,
            allowLocal: false,
            headers: [
                McpHeaderInput(name: "Authorization", value: nil),
                McpHeaderInput(name: "X-Custom", value: "abc"),
            ]
        )
        let data = try JSONEncoder().encode(input)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let headers = try #require(json?["headers"] as? [[String: Any]])
        #expect(headers.count == 2)
        #expect(headers[0]["name"] as? String == "Authorization")
        #expect(headers[0]["value"] is NSNull)
        #expect(headers[1]["value"] as? String == "abc")
    }

    @Test func decodesServerAndAccessTokenModels() throws {
        let serverJSON = """
        {
          "id": "m1",
          "name": "Team notes",
          "slug": "team_notes",
          "url": "https://mcp.example.com/mcp",
          "headerNames": ["Authorization"],
          "target": "bots",
          "enabled": true,
          "allowLocal": false,
          "lastError": null,
          "lastUsedAt": "2026-01-01T00:00:00Z",
          "createdAt": "2026-01-01T00:00:00Z",
          "updatedAt": "2026-01-01T00:00:00Z"
        }
        """
        let server = try JSONDecoder().decode(McpServer.self, from: Data(serverJSON.utf8))
        #expect(server.target == .bots)
        #expect(server.target.label == "Bots only")
        #expect(server.headerNames == ["Authorization"])

        let createdJSON = """
        {
          "id": "t1",
          "name": "Grokbot",
          "hint": "abcd",
          "token": "avn_secret_abcd",
          "permissions": ["read", "change"],
          "lastUsedAt": null,
          "createdAt": "2026-01-01T00:00:00Z"
        }
        """
        let created = try JSONDecoder().decode(AccessTokenCreated.self, from: Data(createdJSON.utf8))
        #expect(created.token == "avn_secret_abcd")
        #expect(created.permissions == [.read, .change])
    }

    @Test func formatsConnectSnippets() {
        let cmd = McpConnectSnippets.claudeCodeCommand(
            endpointURL: "https://aven.example.com/mcp",
            token: "avn_tok"
        )
        #expect(cmd == "claude mcp add --transport http aven https://aven.example.com/mcp --header \"Authorization: Bearer avn_tok\"")

        let json = McpConnectSnippets.jsonConfig(
            endpointURL: "https://aven.example.com/mcp",
            token: "avn_tok"
        )
        #expect(json.contains("\"url\" : \"https://aven.example.com/mcp\""))
        #expect(json.contains("\"Authorization\" : \"Bearer avn_tok\""))
    }
}
