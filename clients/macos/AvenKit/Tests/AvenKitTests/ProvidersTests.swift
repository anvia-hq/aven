import Foundation
import Testing

@testable import AvenKit

@Suite struct ProvidersTests {
    @Test func decodesProviderSummaryWithNewFields() throws {
        let json = """
            {
              "id": "prov-1",
              "kind": "openai-compatible",
              "name": "OpenRouter",
              "baseUrl": "https://openrouter.ai/api/v1",
              "modelId": "anthropic/claude-sonnet-4",
              "hasKey": true,
              "keyHint": "9abc",
              "isDefault": true,
              "managed": false
            }
            """
        let provider = try JSONDecoder().decode(ProviderSummary.self, from: Data(json.utf8))
        #expect(provider.id == "prov-1")
        #expect(provider.baseUrl == "https://openrouter.ai/api/v1")
        #expect(provider.hasKey == true)
        #expect(provider.keyHint == "9abc")
        #expect(provider.isDefault == true)
        #expect(provider.managed == false)
        #expect(ProviderCatalog.preset(of: provider)?.id == "openrouter")
    }

    @Test func bedrockAndVertexUrlRoundTrip() {
        let bedrockUrl = ProviderCatalog.bedrockBaseUrl(region: "us-east-1")
        #expect(bedrockUrl == "https://bedrock-mantle.us-east-1.api.aws/v1")
        #expect(ProviderCatalog.bedrockRegion(of: bedrockUrl) == "us-east-1")

        let globalVertex = ProviderCatalog.vertexBaseUrl(project: "my-project-123", location: "global")
        #expect(
            globalVertex
                == "https://aiplatform.googleapis.com/v1/projects/my-project-123/locations/global/endpoints/openapi"
        )
        let parsedGlobal = ProviderCatalog.vertexParts(of: globalVertex)
        #expect(parsedGlobal?.project == "my-project-123")
        #expect(parsedGlobal?.location == "global")

        let regionalVertex = ProviderCatalog.vertexBaseUrl(
            project: "my-project-123", location: "us-central1")
        let parsedRegional = ProviderCatalog.vertexParts(of: regionalVertex)
        #expect(parsedRegional?.project == "my-project-123")
        #expect(parsedRegional?.location == "us-central1")
    }

    @Test func decodesPlatformConfigDefaults() throws {
        let config = try JSONDecoder().decode(PlatformConfig.self, from: Data("{}".utf8))
        #expect(config.claudeBackend == true)
        #expect(config.codexBackend == true)
    }

    @Test func decodesProviderModelsWithEfforts() throws {
        let json = """
            {
              "models": ["gpt-5", "gpt-5-mini"],
              "labels": { "gpt-5": "GPT-5" },
              "efforts": {
                "gpt-5": { "options": ["low", "medium", "high"], "defaultValue": "medium" }
              }
            }
            """
        let decoded = try JSONDecoder().decode(ProviderModels.self, from: Data(json.utf8))
        #expect(decoded.models == ["gpt-5", "gpt-5-mini"])
        #expect(decoded.labels?["gpt-5"] == "GPT-5")
        #expect(decoded.efforts?["gpt-5"]?.options == ["low", "medium", "high"])
        #expect(decoded.efforts?["gpt-5"]?.defaultValue == "medium")
    }
}
