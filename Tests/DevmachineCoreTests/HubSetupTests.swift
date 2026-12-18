import XCTest
@testable import DevmachineCore

final class HubSetupTests: XCTestCase {
    func testHubStatusListsEachHubAndWhetherItAnswers() throws {
        let json = """
        {"hubs":[{"name":"main-hub","address":"http://100.64.0.1:7533","key":"ssh-ed25519 AAAA","since":"2026-01-01T00:00:00Z","answers":true},
        {"name":"office-hub","address":"http://100.64.0.2:7533","key":"ssh-ed25519 AAAA","since":"2026-01-01T00:00:00Z","answers":false,"error":"timeout"}]}
        """
        let hubs = try HubListing.parse(Data(json.utf8))
        XCTAssertEqual(hubs, [
            HubListing(name: "main-hub", address: "http://100.64.0.1:7533", answers: true),
            HubListing(name: "office-hub", address: "http://100.64.0.2:7533", answers: false, error: "timeout"),
        ])
        XCTAssertEqual(try HubListing.parse(Data(#"{"hubs":[]}"#.utf8)), [])
    }

    func testIdentityIsTrustedOnlyAsAPrincipalWithItsOwnFingerprint() throws {
        let device = Data(#"{"name":"alice-mac","public_key":"ssh-ed25519 AAAA","fingerprint":"SHA256:me"}"#.utf8)
        let principal = Data(#"{"devices":[{"name":"alice-mac","role":"principal","fingerprint":"SHA256:me"}]}"#.utf8)
        let sentinelOnly = Data(#"{"devices":[{"name":"alice-mac","role":"sentinel","fingerprint":"SHA256:me"}]}"#.utf8)
        let someoneElse = Data(#"{"devices":[{"name":"bob","role":"principal","fingerprint":"SHA256:bob"}]}"#.utf8)
        XCTAssertTrue(try HubIdentity.parse(device: device, auth: principal).trusted)
        XCTAssertFalse(try HubIdentity.parse(device: device, auth: sentinelOnly).trusted)
        XCTAssertFalse(try HubIdentity.parse(device: device, auth: someoneElse).trusted)
        XCTAssertFalse(try HubIdentity.parse(device: device, auth: Data(#"{"devices":[]}"#.utf8)).trusted)
        let unnamed = try HubIdentity.parse(device: Data(#"{"name":"","fingerprint":"SHA256:me"}"#.utf8), auth: principal)
        XCTAssertNil(unnamed.name)
    }

    func testProgressOffersTheFirstStepNotDone() {
        let trusted = HubIdentity(name: "alice-mac", fingerprint: "SHA256:me", trusted: true)
        let hub = HubListing(name: "main-hub", address: "http://100.64.0.1:7533", answers: true)
        XCTAssertEqual(HubSetupProgress(identity: nil, hubs: [], machines: ["main"], sentinels: [:]).next, .trustMac)
        XCTAssertEqual(HubSetupProgress(
            identity: HubIdentity(name: nil, fingerprint: "SHA256:me", trusted: true),
            hubs: [], machines: ["main"], sentinels: [:]).next, .trustMac)
        XCTAssertEqual(HubSetupProgress(identity: trusted, hubs: [], machines: ["main"], sentinels: [:]).next, .runHub)
        let partial = HubSetupProgress(identity: trusted, hubs: [hub], machines: ["main", "office"], sentinels: ["main": true])
        XCTAssertEqual(partial.next, .sentinels)
        XCTAssertEqual(partial.machinesWithoutSentinel, ["office"])
        // An offline sentinel is still a sentinel: it needs no deploy.
        XCTAssertEqual(HubSetupProgress(
            identity: trusted, hubs: [hub], machines: ["main", "office"], sentinels: ["main": true, "office": false]).next, .done)
    }

    func testTheOfferShowsOnceToAnOldNetworkWithANewCLI() {
        XCTAssertTrue(HubOffer.shouldOffer(hubConfigured: false, dismissed: false, cliHasHubs: true, demo: false))
        XCTAssertFalse(HubOffer.shouldOffer(hubConfigured: true, dismissed: false, cliHasHubs: true, demo: false))
        XCTAssertFalse(HubOffer.shouldOffer(hubConfigured: false, dismissed: true, cliHasHubs: true, demo: false))
        XCTAssertFalse(HubOffer.shouldOffer(hubConfigured: false, dismissed: false, cliHasHubs: false, demo: false))
        XCTAssertFalse(HubOffer.shouldOffer(hubConfigured: false, dismissed: false, cliHasHubs: true, demo: true))
    }

    func testTheCLIHasHubsWhenItsHelpListsDeploy() {
        let new = "Available Commands:\n  deploy      Run a hub on a machine\n  events      Follow the hub's events\n"
        let old = "Available Commands:\n  events      Follow the hub's events\n  takeover    Make this device the hub\n"
        XCTAssertTrue(HubOffer.cliHasHubs(helpOutput: new))
        XCTAssertFalse(HubOffer.cliHasHubs(helpOutput: old))
        XCTAssertFalse(HubOffer.cliHasHubs(helpOutput: "Error: unknown command \"hub\""))
    }
}
