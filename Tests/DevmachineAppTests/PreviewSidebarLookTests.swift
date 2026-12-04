import XCTest
import DevmachineCore
@testable import DevmachineApp

final class PreviewSidebarLookTests: XCTestCase {
    private let site = URL(string: "https://app.example.com")!

    func testAThumbnailLoadsTheSiteOnlyInTheRunningApp() {
        XCTAssertEqual(SiteThumbnailSource.of(site, demo: false, underTest: false), .site(site))
        XCTAssertEqual(SiteThumbnailSource.of(site, demo: false, underTest: true), .nothing)
        XCTAssertEqual(SiteThumbnailSource.current(for: site), .nothing)
    }

    func testTheDemoDrawsItsOwnPageAndNeverTheSite() {
        guard case let .page(html, baseURL) = SiteThumbnailSource.of(site, demo: true, underTest: false) else {
            return XCTFail("the demo must not load a site")
        }
        XCTAssertEqual(html, DemoData.previewPage)
        XCTAssertEqual(baseURL, DemoData.previewBaseURL)
    }

    func testAThumbnailFollowsOnlyWebAddresses() {
        let file = URL(fileURLWithPath: "/Users/alice/notes.html")

        XCTAssertEqual(SiteThumbnailSource.of(file, demo: false, underTest: false), .nothing)
    }

    func testTheHintKeepsItsWordsOnTheJoinedPanel() {
        XCTAssertEqual(
            PreviewHint.text(preference: .defaultBrowser, detailed: false), "⌥-click opens in Devmachine.")
        XCTAssertEqual(
            PreviewHint.text(preference: .inApp, detailed: false), "⌥-click opens in the default browser.")
    }

    func testTheFloatingHintSaysBothPlaces() {
        XCTAssertEqual(
            PreviewHint.text(preference: .inApp, detailed: true),
            "A click opens beside the terminal; ⌥-click opens in your default browser, once.")
    }
}
