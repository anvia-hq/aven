import Foundation
import Testing
@testable import AvenKit

struct WebhooksTests {
    @Test func decodesWebhookAndWebhookCreated() throws {
        let listJSON = """
        [
          {
            "id": "w1",
            "name": "GitHub issues",
            "hint": "1234",
            "path": "/webhooks/w1",
            "enabled": true,
            "lastDeliveryAt": "2026-01-01T00:00:00Z",
            "lastStatus": "delivered",
            "createdAt": "2026-01-01T00:00:00Z"
          }
        ]
        """
        let list = try JSONDecoder().decode([Webhook].self, from: Data(listJSON.utf8))
        #expect(list.count == 1)
        #expect(list[0].lastStatus == .delivered)
        #expect(list[0].path == "/webhooks/w1")

        let createdJSON = """
        {
          "id": "w2",
          "name": "Sentry alerts",
          "hint": "5678",
          "path": "/webhooks/w2",
          "enabled": true,
          "lastDeliveryAt": null,
          "lastStatus": null,
          "createdAt": "2026-01-01T00:00:00Z",
          "token": "avnwh_secret_5678",
          "urlPath": "/webhooks/w2/avnwh_secret_5678"
        }
        """
        let created = try JSONDecoder().decode(WebhookCreated.self, from: Data(createdJSON.utf8))
        #expect(created.token == "avnwh_secret_5678")
        #expect(created.urlPath == "/webhooks/w2/avnwh_secret_5678")
    }

    @Test func buildsWebhookAddressFromBaseURL() throws {
        let remote = try APIClient(baseURL: APIClient.normalize(server: "https://aven.example.com"))
        #expect(
            remote.webhookAddress(for: "/webhooks/w1/avnwh_tok")
                == "https://aven.example.com/api/webhooks/w1/avnwh_tok"
        )

        let local = try APIClient(baseURL: APIClient.normalize(server: "localhost:8000"))
        #expect(
            local.webhookAddress(for: "/webhooks/w1/avnwh_tok")
                == "http://localhost:8000/webhooks/w1/avnwh_tok"
        )
    }
}
