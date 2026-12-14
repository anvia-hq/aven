import Foundation
import Testing

@testable import AvenIOS

@MainActor
@Suite("SettingsViewModel")
struct SettingsViewModelTests {
    @Test func loadsRunnersFromTheService() async {
        let model = SettingsViewModel(service: makeMock(.happy), remote: nil)
        await model.load()
        #expect(model.runners.count == 3)
        #expect(model.account == MockFixtures.account)
        #expect(model.error == nil)
        #expect(!model.isLoading)
    }

    @Test func showsTheErrorWhenTheServerIsUnreachable() async {
        let model = SettingsViewModel(service: makeMock(.offline), remote: nil)
        await model.load()
        #expect(model.runners.isEmpty)
        #expect(model.error == AvenError.hostUnreachable.message)
    }

    @Test func onlyARealServerCanSignOut() {
        #expect(!SettingsViewModel(service: makeMock(.happy), remote: nil).canSignOut)
        let remote = RemoteAvenService(store: InMemoryCredentialStore(), session: StubServer.session)
        #expect(SettingsViewModel(service: remote, remote: remote).canSignOut)
    }

    @Test func switchingWorkspacesClearsThePreviousRunnersAndScopesTheNewData() async throws {
        let service = makeMock(.happy)
        let model = SettingsViewModel(service: service, remote: nil)
        await model.load()
        await model.loadWorkspaces()
        #expect(model.workspaceNameInHeader == "Personal")
        #expect(await model.switchWorkspace(to: MockFixtures.studioWorkspace))
        #expect(model.workspaceNameInHeader == "Studio")
        #expect(model.runners.isEmpty)
        #expect(try await service.sessions().sessions.map(\.id) == ["s-studio-release", "s-studio-onboarding"])
        #expect(try await service.projects() == [MockFixtures.studioProject])
        #expect(try await service.mentionsInbox().mentions.isEmpty)

        await model.load()
        #expect(model.runners == [MockFixtures.studioRunner])
        #expect(await model.switchWorkspace(to: MockFixtures.personalWorkspace))
        #expect(try await service.sessions().sessions.contains { $0.id == MockFixtures.SessionID.authRefresh })
    }

    @Test func signingOutForgetsTheAccount() async {
        let remote = RemoteAvenService(store: InMemoryCredentialStore(), session: StubServer.session)
        let model = SettingsViewModel(service: makeMock(.happy), remote: remote)
        await model.load()
        #expect(model.account != nil)
        await model.signOut()
        #expect(model.account == nil)
        #expect(model.runners.isEmpty)
    }
}

@Suite("Runner load")
struct RunnerLoadTests {
    private let now = referenceDate
    private let load = HostMetrics(cpu: 0.42, memory: 0.5, disk: 0.25)

    @Test func loadOlderThanAMinuteIsStale() {
        let fresh = Runner(id: "a", name: "mac", isOnline: true, metrics: load, metricsReportedAt: now.addingTimeInterval(-30))
        let old = Runner(id: "b", name: "box", isOnline: true, metrics: load, metricsReportedAt: now.addingTimeInterval(-61))
        let undated = Runner(id: "c", name: "vm", isOnline: true, metrics: load)

        #expect(!fresh.hasStaleMetrics(now: now))
        #expect(old.hasStaleMetrics(now: now))
        #expect(!undated.hasStaleMetrics(now: now))
        #expect(old.currentMetrics(now: now) == nil, "The header never shows stale load as current")
        #expect(fresh.currentMetrics(now: now) == load)
    }

    @Test func voiceOverReadsTheLoadAsPercentages() {
        let runner = Runner(id: "a", name: "build-box", isOnline: true, metrics: load, metricsReportedAt: now.addingTimeInterval(-300))
        let text = RunnerRow.spokenText(for: runner, now: now)
        #expect(text.hasPrefix("build-box, online, CPU 42 percent, memory 50 percent, disk 25 percent, stale"))

        let cloud = Runner(id: "c", name: "sandbox", isOnline: true, isCloud: true)
        #expect(RunnerRow.spokenText(for: cloud, now: now) == "sandbox, Aven Cloud, online")
    }
}
