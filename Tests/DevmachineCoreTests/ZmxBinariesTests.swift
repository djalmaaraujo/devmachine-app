import XCTest
@testable import DevmachineCore

final class ZmxBinariesTests: XCTestCase {
    // What each version prints for one socket directory holding a session of
    // each: its own with a pid, the other's as unreachable.
    private let lists = [
        "/zmx": "  name=new\tpid=20\tclients=1\tcwd=/tmp\n  name=old\terr=Unexpected\tstatus=unreachable\n",
        "/zmx-legacy": "  name=old\tpid=10\tclients=0\tcwd=/tmp\n  name=new\terr=Unexpected\tstatus=unreachable\n",
    ]

    func testTheListingHoldsTheSessionsOfBothVersions() {
        let both = ZmxBinaries(current: "/zmx", legacy: "/zmx-legacy")
        let names = ZmxListParser.parse(both.listing { self.lists[$0] } ?? "").map(\.name).sorted()
        XCTAssertEqual(names, ["new", "old"])
    }

    func testASessionIsReachedThroughTheVersionThatHoldsIt() {
        let both = ZmxBinaries(current: "/zmx", legacy: "/zmx-legacy")
        XCTAssertEqual(both.holder(of: "old") { self.lists[$0] }, "/zmx-legacy")
        XCTAssertEqual(both.holder(of: "new") { self.lists[$0] }, "/zmx")
    }

    func testANewSessionStartsInTheCurrentVersion() {
        let both = ZmxBinaries(current: "/zmx", legacy: "/zmx-legacy")
        XCTAssertEqual(both.holder(of: "fresh") { self.lists[$0] }, "/zmx")
        XCTAssertEqual(both.holder(of: "fresh") { _ in nil }, "/zmx")
    }

    func testTheLegacyVersionIsNotAskedWhenNoSessionNeedsIt() {
        let both = ZmxBinaries(current: "/zmx", legacy: "/zmx-legacy")
        var asked: [String] = []
        _ = both.listing { asked.append($0); return $0 == "/zmx" ? "  name=new\tpid=20\tclients=1\n" : nil }
        XCTAssertEqual(asked, ["/zmx"])
        asked = []
        XCTAssertEqual(both.holder(of: "fresh") { asked.append($0); return $0 == "/zmx" ? "" : nil }, "/zmx")
        XCTAssertEqual(asked, ["/zmx"])
    }

    func testUnreachableNamesTheSessionsWithoutAPid() {
        XCTAssertEqual(ZmxListParser.unreachable(lists["/zmx"]!), ["old"])
        XCTAssertEqual(ZmxListParser.unreachable("\u{2192} name=a\tpid=1\n"), [])
    }

    func testAListingTheLegacyVersionCannotGiveIsUnknownNotEmpty() {
        let both = ZmxBinaries(current: "/zmx", legacy: "/zmx-legacy")
        XCTAssertNil(both.listing { $0 == "/zmx" ? self.lists["/zmx"] : nil })
        XCTAssertNil(both.listing { _ in nil })
    }

    func testWithoutTheCurrentListingASessionGoesToTheCurrentVersion() {
        let both = ZmxBinaries(current: "/zmx", legacy: "/zmx-legacy")
        XCTAssertEqual(both.holder(of: "old") { $0 == "/zmx" ? nil : self.lists["/zmx-legacy"] }, "/zmx")
    }

    func testAnUnreachableSessionGoesToTheLegacyVersionWithoutAskingIt() {
        let both = ZmxBinaries(current: "/zmx", legacy: "/zmx-legacy")
        var asked: [String] = []
        XCTAssertEqual(both.holder(of: "old") { asked.append($0); return self.lists[$0] }, "/zmx-legacy")
        XCTAssertEqual(asked, ["/zmx"])
    }

    func testWithoutALegacyVersionEverySessionGoesToTheCurrentOne() {
        let current = ZmxBinaries(current: "/zmx", legacy: nil)
        XCTAssertEqual(current.holder(of: "old") { self.lists[$0] }, "/zmx")
        XCTAssertEqual(ZmxListParser.parse(current.listing { self.lists[$0] } ?? "").map(\.name), ["new"])
    }
}
