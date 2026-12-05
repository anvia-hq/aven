import Foundation
import Testing

@testable import AvenKit

@Suite struct BotsTests {
    @Test func botPatchEncodesExplicitNullsAndOmitsUnsetFields() throws {
        let patch = BotPatch(
            hasComputer: true,
            runtimeId: .null,
            providerId: .value("prov-1"),
            modelId: .value("gpt-5"),
            compactAfterTokens: .null
        )
        let data = try JSONEncoder().encode(patch)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]

        #expect(json?["hasComputer"] as? Bool == true)
        #expect(json?["providerId"] as? String == "prov-1")
        #expect(json?["modelId"] as? String == "gpt-5")
        #expect(json?.keys.contains("runtimeId") == true)
        #expect(json?["runtimeId"] is NSNull)
        #expect(json?.keys.contains("compactAfterTokens") == true)
        #expect(json?["compactAfterTokens"] is NSNull)
        #expect(json?.keys.contains("name") == false)
        #expect(json?.keys.contains("reasoningEffort") == false)
    }
}
