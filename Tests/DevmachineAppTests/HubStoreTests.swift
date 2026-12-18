import XCTest
import SwiftUI
import DevmachineCore
@testable import DevmachineApp

@MainActor
final class HubStoreTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("hub-store-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    /// A stand-in CLI: `config path` names the test folder, `hub events`
    /// prints the lines given and then waits, as the real one does.
    private func fakeCLI(events: [String]) throws -> DevmachineCLI {
        let script = directory.appendingPathComponent("devmachine")
        let lines = events.map { "printf '%s\\n' '\($0)'" }.joined(separator: "\n")
        let body = """
        #!/bin/sh
        case "$*" in
          *"config path"*) printf '{"path":"\(directory.path)","source":"test"}\\n' ;;
          "hub events")
            echo started >> '\(directory.path)/events-started'
        \(lines)
            exec sleep 30 ;;
        esac
        """
        try body.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        return DevmachineCLI(executable: script.path, processEnvironment: ["PATH": "/usr/bin:/bin"])
    }

    private func waitFor(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<100 where !condition() {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    func testFollowsTheHubsEventsWhenTheConfigurationNamesAHub() async throws {
        try "active: alice-mac\n".write(to: directory.appendingPathComponent("hub.yml"), atomically: true, encoding: .utf8)
        let cli = try fakeCLI(events: [
            #"{"data":{"connected":true},"type":"hub"}"#,
            #"{"data":{"name":"main","online":true},"type":"machine"}"#,
            #"{"data":{"name":"lab","online":false},"type":"machine"}"#,
        ])
        let store = HubStore(cli: { cli })
        var cameOnline: [String] = []
        store.onSentinelOnline = { cameOnline.append($0) }
        store.start()
        defer { store.stop() }
        await waitFor { store.presence.sentinelOnline("lab") != nil }
        XCTAssertEqual(store.presence.connected, true)
        XCTAssertEqual(store.presence.sentinelOnline("main"), true)
        XCTAssertEqual(store.presence.sentinelOnline("lab"), false)
        XCTAssertEqual(cameOnline, ["main"])
    }

    func testStartingAgainWhileLookingRunsOneFollower() async throws {
        try "hubs: []\n".write(to: directory.appendingPathComponent("hub.yml"), atomically: true, encoding: .utf8)
        let cli = try fakeCLI(events: [#"{"data":{"connected":true},"type":"hub"}"#])
        let store = HubStore(cli: { cli })
        store.start()
        store.start()
        store.start()
        defer { store.stop() }
        await waitFor { store.presence.connected == true }
        try await Task.sleep(nanoseconds: 300_000_000)
        let started = try String(contentsOf: directory.appendingPathComponent("events-started"), encoding: .utf8)
        XCTAssertEqual(started.split(separator: "\n").count, 1)
    }

    func testDoesNothingWithoutAHub() async throws {
        let cli = try fakeCLI(events: [#"{"data":{"connected":true},"type":"hub"}"#])
        let store = HubStore(cli: { cli })
        store.start()
        defer { store.stop() }
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertNil(store.presence.connected)
    }

    /// `DEVMACHINE_RENDER=1` writes /tmp/devmachine-hub-cards.png: a machine
    /// with its sentinel online, one with it silent, one with none.
    func testTheMachineCardShowsTheSentinelOnlyWhenTheHubKnowsOne() throws {
        let hub = HubStore.shared
        hub.apply(.hub(connected: true, error: nil))
        hub.apply(.machine(name: "main", online: true))
        hub.apply(.machine(name: "lab", online: false))
        defer { hub.apply(.hub(connected: false, error: nil)) }
        let view = HStack(spacing: 12) {
            ForEach(["main", "lab", "spare"], id: \.self) { name in
                MachineStatsCard(
                    machine: StatsMachine(name: name, firstAddress: "100.64.0.2"),
                    state: MachineStatsState(errorText: nil), containerCount: { _ in 0 }, action: {})
            }
        }
        .padding(14)
        .background(Color.dmContentBg)
        .dmThemed()
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.nsImage)
        XCTAssertGreaterThan(image.size.width, 0)
        if ProcessInfo.processInfo.environment["DEVMACHINE_RENDER"] != nil,
           let tiff = image.tiffRepresentation,
           let bitmap = NSBitmapImageRep(data: tiff),
           let png = bitmap.representation(using: .png, properties: [:]) {
            try png.write(to: URL(fileURLWithPath: "/tmp/devmachine-hub-cards.png"))
        }
    }
}
