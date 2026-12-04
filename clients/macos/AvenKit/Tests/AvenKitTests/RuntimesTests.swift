import Foundation
import Testing
@testable import AvenKit

struct RuntimesTests {
    @Test func decodesFullRuntimePayload() throws {
        let json = """
        {
          "id": "rt-1",
          "name": "mac-studio",
          "ownerId": "user-1",
          "host": true,
          "shared": false,
          "githubMode": "person",
          "github": { "login": "randy" },
          "tokenHint": "avnr_...1234",
          "online": true,
          "build": "1.2.3",
          "outdated": false,
          "updateTo": "1.2.4",
          "isControlPlane": false,
          "isCloud": false,
          "parentRuntimeId": null,
          "canUpdate": true,
          "stats": {
            "cores": 8,
            "cpuPercent": 42,
            "memoryUsedBytes": 8589934592,
            "memoryTotalBytes": 17179869184,
            "diskUsedBytes": 107374182400,
            "diskTotalBytes": 536870912000,
            "sandboxes": 2,
            "reportedAt": "2026-12-04T03:00:00.000Z"
          },
          "lastSeenAt": "2026-12-04T03:00:00.000Z",
          "createdAt": "2026-12-01T00:00:00.000Z"
        }
        """
        let runtime = try JSONDecoder().decode(Runtime.self, from: Data(json.utf8))
        #expect(runtime.id == "rt-1")
        #expect(runtime.host == true)
        #expect(runtime.githubMode == "person")
        #expect(runtime.github?.login == "randy")
        #expect(runtime.build == "1.2.3")
        #expect(runtime.updateTo == "1.2.4")
        #expect(runtime.canUpdate == true)
        #expect(runtime.stats?.cores == 8)
        #expect(runtime.stats?.sandboxes == 2)
    }

    @Test func machineMetricsAndLevels() {
        let stats = RuntimeStats(
            cores: 4,
            cpuPercent: 65,
            memoryUsedBytes: 8 * 1024 * 1024 * 1024,
            memoryTotalBytes: 16 * 1024 * 1024 * 1024,
            diskUsedBytes: 950 * 1024 * 1024 * 1024,
            diskTotalBytes: 1000 * 1024 * 1024 * 1024,
            sandboxes: 1,
            reportedAt: "2026-12-04T03:00:00Z"
        )
        let metrics = RuntimesFormatting.machineMetrics(for: stats)
        #expect(metrics.count == 3)
        #expect(metrics[0].short == "CPU")
        #expect(metrics[0].percent == 65)
        #expect(metrics[0].level == .busy)
        #expect(metrics[0].detail == "4 cores")
        #expect(metrics[1].short == "MEM")
        #expect(metrics[1].percent == 50)
        #expect(metrics[1].level == .low)
        #expect(metrics[1].detail == "8.0 of 16.0 GB")
        #expect(metrics[2].short == "DSK")
        #expect(metrics[2].percent == 95)
        #expect(metrics[2].level == .high)
    }

    @Test func staleStatsDetection() {
        let now = Date(timeIntervalSince1970: 1_700_000_100)
        let fresh = RuntimeStats(
            cores: 2,
            cpuPercent: 10,
            memoryUsedBytes: 1,
            memoryTotalBytes: 2,
            diskUsedBytes: 1,
            diskTotalBytes: 2,
            reportedAt: ISO8601DateFormatter().string(from: now.addingTimeInterval(-30))
        )
        let stale = RuntimeStats(
            cores: 2,
            cpuPercent: 10,
            memoryUsedBytes: 1,
            memoryTotalBytes: 2,
            diskUsedBytes: 1,
            diskTotalBytes: 2,
            reportedAt: ISO8601DateFormatter().string(from: now.addingTimeInterval(-90))
        )
        #expect(!RuntimesFormatting.isStatsStale(fresh, now: now))
        #expect(RuntimesFormatting.isStatsStale(stale, now: now))
    }

    @Test func githubModeNotes() {
        #expect(RuntimesFormatting.githubModeNote(mode: "person", machine: nil).contains("connected"))
        #expect(RuntimesFormatting.githubModeNote(mode: "machine", machine: nil).contains("has not said"))
        #expect(
            RuntimesFormatting.githubModeNote(
                mode: "machine",
                machine: RunnerGithub(login: "octocat")
            ).contains("@octocat")
        )
    }

    @Test func installCommandUsesApiBaseWithoutDuplicatingSuffix() {
        #expect(
            RuntimesFormatting.installCommand(
                serverURL: "https://aven.example.com/api/",
                token: "avnr_secret"
            )
                == "curl -fsSL \(RuntimesFormatting.installScriptURL) | bash -s -- --runner --url https://aven.example.com/api --token avnr_secret"
        )
        #expect(
            RuntimesFormatting.installCommand(
                serverURL: "http://localhost:8000",
                token: "avnr_local"
            )
                == "curl -fsSL \(RuntimesFormatting.installScriptURL) | bash -s -- --runner --url http://localhost:8000 --token avnr_local"
        )
    }
}
