import XCTest
@testable import DevmachineCore

final class HubEventsTests: XCTestCase {
    func testParsesEveryKindTheCLIPrints() {
        XCTAssertEqual(HubEvent.parse(#"{"data":{"connected":true},"type":"hub"}"#), .hub(connected: true, error: nil))
        XCTAssertEqual(
            HubEvent.parse(#"{"data":{"connected":false,"error":"dial tcp: refused"},"type":"hub"}"#),
            .hub(connected: false, error: "dial tcp: refused"))
        XCTAssertEqual(
            HubEvent.parse(#"{"data":{"last_seen":"2026-01-01T00:00:00Z","name":"main","online":false},"type":"machine"}"#),
            .machine(name: "main", online: false))
        XCTAssertEqual(HubEvent.parse(#"{"data":{"name":"main","stats":{"mem_total_bytes":1}},"type":"stats"}"#), .stats(name: "main"))
    }

    func testSkipsWhatItDoesNotKnow() {
        XCTAssertNil(HubEvent.parse("not json"))
        XCTAssertNil(HubEvent.parse(#"{"data":{},"type":"something-newer"}"#))
        XCTAssertNil(HubEvent.parse(#"{"data":{"online":true},"type":"machine"}"#))
    }

    func testPresenceFollowsTheSentinelsAndForgetsThemWhenTheHubGoes() {
        var presence = HubPresence()
        XCTAssertNil(presence.connected)
        presence.apply(.hub(connected: true, error: nil))
        XCTAssertEqual(presence.apply(.machine(name: "main", online: true)), ["main"])
        XCTAssertEqual(presence.apply(.stats(name: "main")), [], "a beat from a machine already online is no news")
        XCTAssertEqual(presence.sentinelOnline("main"), true)
        XCTAssertNil(presence.sentinelOnline("lab"), "a machine with no sentinel")
        presence.apply(.machine(name: "main", online: false))
        XCTAssertEqual(presence.sentinelOnline("main"), false)
        presence.apply(.hub(connected: false, error: "refused"))
        XCTAssertEqual(presence.connected, false)
        XCTAssertEqual(presence.error, "refused")
        XCTAssertNil(presence.sentinelOnline("main"))
        presence.apply(.hub(connected: true, error: nil))
        XCTAssertNil(presence.error)
    }

    func testTheHubIsFollowedOnlyWhenTheConfigurationNamesOne() {
        XCTAssertTrue(HubConfig.isConfigured(configDirectory: "/Users/alice/.config/devmachine") {
            $0 == "/Users/alice/.config/devmachine/hub.yml"
        })
        XCTAssertFalse(HubConfig.isConfigured(configDirectory: "/Users/alice/.config/devmachine") { _ in false })
    }
}
