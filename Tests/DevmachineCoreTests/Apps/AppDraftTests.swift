import XCTest
@testable import DevmachineCore

final class AppDraftTests: XCTestCase {
    private func web(_ id: String = "chat", icon: String = "", rail: Bool = true, package: String = "") -> AppEntry {
        AppEntry(
            id: id, package: package, title: "Chat", icon: icon, rail: rail,
            screen: .web(url: URL(string: "https://chat.example.com")!, profile: UUID()))
    }

    func testABrowserAppIsAddedThroughTheCLIWithItsNameMadeFromTheTitle() {
        let draft = AppDraft(title: " Team Notes ", address: "notes.example.com")
        XCTAssertEqual(draft.addArguments(taken: []), [
            "apps", "add", "team-notes", "--title", "Team Notes", "--url", "https://notes.example.com",
        ])
    }

    func testAPickedSymbolAndAHiddenAppAreSaid() {
        let draft = AppDraft(title: "Docs", address: "http://docs.example.com/start", icon: "book", rail: false)
        XCTAssertEqual(draft.addArguments(taken: []), [
            "apps", "add", "docs", "--title", "Docs", "--url", "http://docs.example.com/start", "--icon", "book",
            "--sidebar=false",
        ])
    }

    func testANameAlreadyTakenGetsANumber() {
        XCTAssertEqual(AppDraft.name(from: "Chat", taken: ["chat", "chat-2"]), "chat-3")
        XCTAssertEqual(AppDraft.name(from: "123 Go!", taken: []), "go")
        XCTAssertEqual(AppDraft.name(from: "!!!", taken: []), "app")
        XCTAssertLessThanOrEqual(AppDraft.name(from: String(repeating: "long name ", count: 10), taken: []).count, 32)
    }

    func testTheFormSaysWhatKeepsItFromBeingSaved() {
        XCTAssertEqual(AppDraft(title: "", address: "x.example.com").problem(), .noTitle)
        XCTAssertEqual(AppDraft(title: "Chat", address: " ").problem(), .noAddress)
        XCTAssertEqual(AppDraft(title: "Chat", address: "not an address").problem(), .notAnAddress)
        XCTAssertEqual(AppDraft(title: "Chat", address: "ftp://files.example.com").problem(), .notAnAddress)
        XCTAssertEqual(AppDraft(title: "Chat", address: "https://alice:secret@chat.example.com").problem(), .notAnAddress)
        XCTAssertEqual(AppDraft(title: "Chat", address: "chat.example.com", icon: "Not A Symbol").problem(), .notASymbol)
        XCTAssertNil(AppDraft(title: "Chat", address: "chat.example.com").problem())
        XCTAssertNil(AppDraft(title: "", address: "chat.example.com").addArguments(taken: []))
    }

    func testAnEditWritesOnlyWhatChanged() {
        let app = web(icon: "globe")
        var draft = AppDraft(app)
        XCTAssertNil(draft.editArguments(for: app))
        draft.title = "Talk"
        draft.icon = ""
        draft.rail = false
        XCTAssertEqual(draft.editArguments(for: app), ["apps", "edit", "chat", "--title", "Talk", "--icon", "", "--sidebar=false"])
        draft = AppDraft(app)
        draft.address = "talk.example.com"
        XCTAssertEqual(draft.editArguments(for: app), ["apps", "edit", "chat", "--url", "https://talk.example.com"])
    }

    func testABoardAppIsEditedWithoutAnAddress() {
        let board = AppEntry(
            id: "monitoring", title: "Monitoring", icon: "",
            screen: .board(page: "monitoring", board: "/config/boards/home/monitoring.yml", defaultBoard: nil))
        var draft = AppDraft(board)
        draft.icon = "chart.bar"
        XCTAssertEqual(draft.editArguments(for: board), ["apps", "edit", "monitoring", "--icon", "chart.bar"])
    }

    func testAPackagesAppIsNeitherEditedNorRemoved() {
        let app = web("acme-desk/console", package: "acme-desk")
        var draft = AppDraft(app)
        draft.title = "Other"
        XCTAssertNil(draft.editArguments(for: app))
        XCTAssertNil(AppDraft.removeArguments(for: app))
        XCTAssertEqual(AppDraft.removeArguments(for: web()), ["apps", "remove", "chat"])
    }

    func testInitialsComeFromTheTitle() {
        XCTAssertEqual(AppInitials.of("Team Notes"), "TN")
        XCTAssertEqual(AppInitials.of("chat"), "Ch")
        XCTAssertEqual(AppInitials.of("x"), "X")
        XCTAssertEqual(AppInitials.of("on-call rota"), "OC")
        XCTAssertEqual(AppInitials.of("  "), "?")
    }

    func testThePageSaysWhereItsIconIsBestFirst() {
        let page = URL(string: "https://chat.example.com/app/")!
        let html = """
        <html><head>
        <link rel="stylesheet" href="/site.css">
        <link rel="icon" type="image/svg+xml" href="/icon.svg">
        <link rel="shortcut icon" href="favicon-16.png" sizes="16x16">
        <LINK REL='icon' HREF='/favicon-96.png' SIZES='96x96'>
        <link href="https://cdn.example.net/touch.png" rel="apple-touch-icon">
        <link rel="icon" href="data:image/png;base64,AAAA">
        </head></html>
        """
        XCTAssertEqual(AppFavicon.candidates(html: html, page: page).map(\.absoluteString), [
            "https://cdn.example.net/touch.png",
            "https://chat.example.com/favicon-96.png",
            "https://chat.example.com/app/favicon-16.png",
            "https://chat.example.com/icon.svg",
            "https://chat.example.com/favicon.ico",
        ])
    }

    func testAPageThatNamesNoIconStillHasTheUsualPlace() {
        let page = URL(string: "http://127.0.0.1:8080/x?y=1")!
        XCTAssertEqual(AppFavicon.candidates(html: "", page: page).map(\.absoluteString), ["http://127.0.0.1:8080/favicon.ico"])
        XCTAssertEqual(AppFavicon.key(for: page), "http://127.0.0.1:8080")
        XCTAssertEqual(AppFavicon.key(for: URL(string: "HTTPS://Chat.Example.com/a")!), "https://chat.example.com")
    }

    func testTheOperatorIsAskedTheWayItCanTakeIt() {
        XCTAssertEqual(OperatorAsk.plan(isRunning: true, saved: nil, installed: []), .type)
        XCTAssertEqual(OperatorAsk.plan(isRunning: false, saved: .harness(.claude), installed: [.claude]), .start(.harness(.claude)))
        XCTAssertEqual(OperatorAsk.plan(isRunning: false, saved: .harness(.claude), installed: []), .copy)
        XCTAssertEqual(OperatorAsk.plan(isRunning: false, saved: .terminal, installed: [.claude]), .copy)
        XCTAssertEqual(OperatorAsk.plan(isRunning: false, saved: nil, installed: [.claude]), .copy)
    }

    func testTheRequestTellsTheOperatorToUseTheCLI() {
        let prompt = HarnessPrompt.newApp("  a board with my builds \n")
        XCTAssertTrue(prompt.contains("devmachine apps schema"))
        XCTAssertTrue(prompt.hasSuffix("What I want: a board with my builds"))
        XCTAssertFalse(HarnessPrompt.newApp("a board\nwith my builds\n\nand logs").contains("\n"))
        XCTAssertTrue(HarnessPrompt.newApp("a board\nwith  my builds").hasSuffix("a board with my builds"))
    }
}
