import XCTest
import SwiftUI
import DevmachineCore
@testable import DevmachineApp

@MainActor
final class HubSetupStoreTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("hub-setup-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    /// A stand-in CLI that records every call in calls.txt. `sentinel deploy
    /// off` fails, as a machine that is switched off would.
    private func fakeCLI(trusted: Bool = true, hubs: String = "[]") throws -> DevmachineCLI {
        let script = directory.appendingPathComponent("devmachine")
        let calls = directory.appendingPathComponent("calls.txt").path
        let role = trusted ? "principal" : "sentinel"
        let body = """
        #!/bin/sh
        echo "$*" >> '\(calls)'
        case "$*" in
          "hub --help") printf 'Available Commands:\\n  deploy      Run a hub\\n' ;;
          "--format json machines list") printf '[{"name":"alice-mac","self":true},{"name":"main"},{"name":"off"},{"name":"lab"}]' ;;
          "device show --format json") printf '{"name":"alice-mac","fingerprint":"SHA256:me"}' ;;
          "auth list --format json") printf '{"devices":[{"name":"alice-mac","role":"\(role)","fingerprint":"SHA256:me"}]}' ;;
          "hub status --format json") printf '{"hubs":\(hubs)}' ;;
          "sentinel deploy off") echo "machine off does not answer" >&2; exit 1 ;;
          *) echo "done: $*" ;;
        esac
        """
        try body.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        return DevmachineCLI(executable: script.path, processEnvironment: ["PATH": "/usr/bin:/bin"])
    }

    private func calls() -> [String] {
        let text = (try? String(contentsOf: directory.appendingPathComponent("calls.txt"), encoding: .utf8)) ?? ""
        return text.split(separator: "\n").map(String.init)
    }

    private func waitFor(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<200 where !condition() {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    func testLoadReadsTheMacTheHubsAndTheMachines() async throws {
        let cli = try fakeCLI(hubs: #"[{"name":"main-hub","address":"http://100.64.0.1:7533","answers":true}]"#)
        let store = HubSetupStore(cli: { cli })
        store.load()
        await waitFor { !store.isLoading && store.cliHasHubs != nil }
        XCTAssertEqual(store.cliHasHubs, true)
        XCTAssertEqual(store.identity?.name, "alice-mac")
        XCTAssertEqual(store.hubs.map(\.name), ["main-hub"])
        let progress = store.progress(sentinels: ["main": true])
        XCTAssertEqual(progress.machines, ["main", "off", "lab"], "this Mac is never a machine to put a sentinel on")
        XCTAssertEqual(progress.next, .sentinels)
    }

    func testTrustingTheMacNamesItThenJoins() async throws {
        let cli = try fakeCLI(trusted: false)
        let store = HubSetupStore(cli: { cli })
        var followed = false
        store.afterRun = { followed = true }
        store.trustMac(name: "  alice-mac ")
        await waitFor { store.running == nil && followed }
        XCTAssertEqual(calls().filter { !$0.contains("json") && $0 != "hub --help" }, ["device name alice-mac", "auth join"])
        XCTAssertFalse(store.lastFailed)
        XCTAssertTrue(store.log.contains("$ devmachine auth join"))
    }

    func testSentinelsGoOnPastAMachineThatIsOff() async throws {
        let cli = try fakeCLI()
        let store = HubSetupStore(cli: { cli })
        var followed = false
        store.afterRun = { followed = true }
        store.deploySentinels(on: ["main", "off", "lab"])
        await waitFor { store.running == nil && followed }
        XCTAssertEqual(calls().filter { $0.hasPrefix("sentinel deploy") },
                       ["sentinel deploy main", "sentinel deploy off", "sentinel deploy lab"])
        XCTAssertTrue(store.lastFailed)
        XCTAssertTrue(store.log.contains { $0.contains("does not answer") })
    }

    func testAFailedHubDeployStopsThere() async throws {
        let cli = try fakeCLI()
        let store = HubSetupStore(cli: { cli })
        var followed = false
        store.afterRun = { followed = true }
        store.deployHub(on: "main")
        await waitFor { store.running == nil && followed }
        XCTAssertEqual(calls().filter { $0.hasPrefix("hub deploy") }, ["hub deploy main"])
        XCTAssertFalse(store.lastFailed)
    }

    /// `DEVMACHINE_RENDER=1` writes /tmp/devmachine-hub-settings.png.
    func testTheHubSettingsRender() async throws {
        let cli = try fakeCLI(hubs: #"[{"name":"main-hub","address":"http://100.64.0.1:7533","answers":true},{"name":"lab-hub","address":"http://100.64.0.2:7533","answers":false,"error":"timeout"}]"#)
        let store = HubSetupStore.shared
        let seeded = HubSetupStore(cli: { cli })
        seeded.load()
        await waitFor { !seeded.isLoading && seeded.cliHasHubs != nil }
        store.adopt(seeded)
        defer { store.adopt(HubSetupStore(cli: { cli })) }
        let hub = HubStore.shared
        hub.apply(.hub(connected: true, error: nil))
        hub.apply(.machine(name: "main", online: true))
        hub.apply(.machine(name: "lab", online: false))
        defer { hub.apply(.hub(connected: false, error: nil)) }
        let view = HubSettingsView()
            .frame(width: 720)
            .padding(24)
            .background(Color.dmContentBg)
            .dmThemed()
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.nsImage)
        XCTAssertGreaterThan(image.size.height, 300)
        if ProcessInfo.processInfo.environment["DEVMACHINE_RENDER"] != nil,
           let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
           let png = bitmap.representation(using: .png, properties: [:]) {
            try png.write(to: URL(fileURLWithPath: "/tmp/devmachine-hub-settings.png"))
        }
    }
}
