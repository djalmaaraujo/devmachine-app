import XCTest
@testable import DevmachineCore

final class SidebarProjectsTests: XCTestCase {
    private func two() -> SidebarProjects {
        var projects = SidebarProjects()
        projects.add(name: "Storefront", id: "one")
        projects.add(name: "Docs", id: "two")
        return projects
    }

    func testAddKeepsTheOrderAndTrimsTheName() {
        var projects = SidebarProjects()
        XCTAssertEqual(projects.add(name: "  Storefront \n", id: "one"), "one")
        XCTAssertEqual(projects.add(name: "Docs", id: "two"), "two")
        XCTAssertEqual(projects.projects.map(\.name), ["Storefront", "Docs"])
        XCTAssertFalse(projects.isEmpty)
    }

    func testAnEmptyNameAddsNothing() {
        var projects = SidebarProjects()
        XCTAssertNil(projects.add(name: "   "))
        XCTAssertTrue(projects.isEmpty)
    }

    func testANameAnotherProjectHasIsRefusedWhateverItsCase() {
        var projects = two()
        XCTAssertNil(projects.add(name: " storefront "))
        XCTAssertEqual(projects.projects.count, 2)
        XCTAssertFalse(projects.rename("two", to: "STOREFRONT"))
        XCTAssertEqual(projects.projects[1].name, "Docs")
    }

    func testRenameTrimsAndLetsAProjectKeepItsOwnName() {
        var projects = two()
        XCTAssertTrue(projects.rename("one", to: " storefront "))
        XCTAssertEqual(projects.projects[0].name, "storefront")
        XCTAssertFalse(projects.rename("one", to: " "))
        XCTAssertFalse(projects.rename("gone", to: "Other"))
        XCTAssertEqual(projects.projects.map(\.name), ["storefront", "Docs"])
    }

    func testMovePutsSessionsAtTheEndInTheOrderGiven() {
        var projects = two()
        projects.move(["acme/web"], to: "one")
        projects.move(["beta/api", "local/claude"], to: "one")
        XCTAssertEqual(projects.sessions(of: "one"), ["acme/web", "beta/api", "local/claude"])
        XCTAssertEqual(projects.project(of: "beta/api")?.id, "one")
        XCTAssertNil(projects.project(of: "gamma/api"))
    }

    func testASessionIsInOneProjectAtMost() {
        var projects = two()
        projects.move(["acme/web", "beta/api"], to: "one")
        projects.move(["acme/web"], to: "two")
        XCTAssertEqual(projects.sessions(of: "one"), ["beta/api"])
        XCTAssertEqual(projects.sessions(of: "two"), ["acme/web"])
    }

    func testMovingASessionAlreadyThereKeepsItsPlace() {
        var projects = two()
        projects.move(["acme/web", "beta/api"], to: "one")
        projects.move(["acme/web"], to: "one")
        XCTAssertEqual(projects.sessions(of: "one"), ["acme/web", "beta/api"])
    }

    func testMovingToAProjectThatIsGoneChangesNothing() {
        var projects = two()
        projects.move(["acme/web"], to: "one")
        projects.move(["acme/web"], to: "gone")
        projects.moveWorkspaces(["acme"], to: "gone")
        XCTAssertEqual(projects.sessions(of: "one"), ["acme/web"])
        XCTAssertNil(projects.project(ofWorkspace: "acme"))
    }

    func testRemoveTakesSessionsOutOfTheirProject() {
        var projects = two()
        projects.move(["acme/web", "beta/api"], to: "one")
        projects.remove(["acme/web", "gamma/none"])
        XCTAssertEqual(projects.sessions(of: "one"), ["beta/api"])
    }

    func testARenamedSessionKeepsItsProjectAndPlace() {
        var projects = two()
        projects.move(["acme/web", "acme/api", "beta/api"], to: "one")
        projects.replace("acme/api", with: "acme/server")
        XCTAssertEqual(projects.sessions(of: "one"), ["acme/web", "acme/server", "beta/api"])
    }

    func testRenamingASessionThatIsInNoProjectChangesNothing() {
        var projects = two()
        projects.move(["acme/web"], to: "one")
        let before = projects
        projects.replace("acme/api", with: "acme/web")
        XCTAssertEqual(projects, before)
    }

    func testARenameOntoAKeyAnotherProjectHoldsLeavesOneOwner() {
        var projects = two()
        projects.move(["acme/api"], to: "one")
        projects.move(["acme/server"], to: "two")
        projects.replace("acme/api", with: "acme/server")
        XCTAssertEqual(projects.sessions(of: "one"), ["acme/server"])
        XCTAssertEqual(projects.sessions(of: "two"), [])
    }

    func testAWholeWorkspaceIsInOneProjectAtMost() {
        var projects = two()
        projects.moveWorkspaces(["acme", "local"], to: "one")
        projects.moveWorkspaces(["acme"], to: "two")
        XCTAssertEqual(projects.workspaces(of: "one"), ["local"])
        XCTAssertEqual(projects.workspaces(of: "two"), ["acme"])
        XCTAssertEqual(projects.project(ofWorkspace: "acme")?.id, "two")
        projects.removeWorkspaces(["acme"])
        XCTAssertNil(projects.project(ofWorkspace: "acme"))
    }

    func testASessionOfItsOwnIsAskedApartFromItsWorkspace() {
        var projects = two()
        projects.moveWorkspaces(["acme"], to: "one")
        projects.move(["acme/web"], to: "two")
        XCTAssertEqual(projects.project(of: "acme/web")?.id, "two")
        XCTAssertNil(projects.project(of: "acme/api"))
        XCTAssertEqual(projects.project(ofWorkspace: "acme")?.id, "one")
    }

    func testDeleteSendsItsMembersBackToNoProject() {
        var projects = two()
        projects.move(["acme/web"], to: "one")
        projects.moveWorkspaces(["beta"], to: "one")
        projects.delete("one")
        XCTAssertEqual(projects.projects.map(\.id), ["two"])
        XCTAssertNil(projects.project(of: "acme/web"))
        XCTAssertNil(projects.project(ofWorkspace: "beta"))
    }

    func testTheCommonProjectIsTheOneEveryMemberIsIn() {
        var projects = two()
        projects.move(["acme/web", "beta/api"], to: "one")
        projects.move(["gamma/api"], to: "two")
        projects.moveWorkspaces(["acme"], to: "one")
        XCTAssertEqual(projects.commonProject(sessions: ["acme/web", "beta/api"]), "one")
        XCTAssertEqual(projects.commonProject(sessions: ["acme/web"], workspaces: ["acme"]), "one")
        XCTAssertNil(projects.commonProject(sessions: ["acme/web", "gamma/api"]))
        XCTAssertNil(projects.commonProject(sessions: ["acme/web", "acme/none"]))
        XCTAssertNil(projects.commonProject())
    }

    func testItSurvivesASave() throws {
        var projects = two()
        projects.move(["acme/web", "local/claude"], to: "two")
        projects.moveWorkspaces(["beta"], to: "one")
        let decoded = try JSONDecoder().decode(SidebarProjects.self, from: JSONEncoder().encode(projects))
        XCTAssertEqual(decoded, projects)
    }

    func testProjectsSavedBeforeWorkspacesCouldBeInOneStillDecode() throws {
        let saved = #"{"projects":[{"id":"one","name":"Storefront","sessions":["acme/web"]}]}"#
        let decoded = try JSONDecoder().decode(SidebarProjects.self, from: Data(saved.utf8))
        XCTAssertEqual(decoded.sessions(of: "one"), ["acme/web"])
        XCTAssertEqual(decoded.workspaces(of: "one"), [])
    }

    func testSavedDataThatNamesAMemberTwiceKeepsTheFirst() throws {
        let saved = #"""
        {"projects":[
          {"id":"one","name":"Storefront","workspaces":["acme"],"sessions":["acme/web","acme/web"]},
          {"id":"two","name":"Docs","workspaces":["acme","beta"],"sessions":["acme/web","beta/api"]},
          {"id":"one","name":"Again","sessions":["gamma/api"]}
        ]}
        """#
        let decoded = try JSONDecoder().decode(SidebarProjects.self, from: Data(saved.utf8))
        XCTAssertEqual(decoded.projects.map(\.id), ["one", "two"])
        XCTAssertEqual(decoded.sessions(of: "one"), ["acme/web"])
        XCTAssertEqual(decoded.sessions(of: "two"), ["beta/api"])
        XCTAssertEqual(decoded.workspaces(of: "two"), ["beta"])
    }
}

final class SidebarGroupsTests: XCTestCase {
    private struct Item: Equatable {
        let name: String
        var machine: String?
        var local = false
    }

    private func sections(_ items: [Item]) -> [SidebarMachineSection<Item>] {
        SidebarGroups.byMachine(items, isLocal: \.local, machine: \.machine)
    }

    func testMachinesComeInTheOrderTheyFirstAppear() {
        let items = [
            Item(name: "acme", machine: "main"), Item(name: "beta", machine: "backup"),
            Item(name: "gamma", machine: "main"),
        ]
        let result = sections(items)
        XCTAssertEqual(result.map(\.group), [.machine("main"), .machine("backup")])
        XCTAssertEqual(result[0].items.map(\.name), ["acme", "gamma"])
        XCTAssertEqual(result[1].items.map(\.name), ["beta"])
    }

    func testTheLocalWorkspaceSitsUnderThisMacWhereItAppears() {
        let items = [Item(name: "Local", local: true), Item(name: "acme", machine: "main")]
        XCTAssertEqual(sections(items).map(\.group), [.thisMac, .machine("main")])
    }

    func testAWorkspaceWithNoKnownMachineComesLast() {
        let items = [
            Item(name: "beta"), Item(name: "acme", machine: "main"), Item(name: "Local", local: true),
            Item(name: "gamma"),
        ]
        let result = sections(items)
        XCTAssertEqual(result.map(\.group), [.machine("main"), .thisMac, .other])
        XCTAssertEqual(result[2].items.map(\.name), ["beta", "gamma"])
    }

    func testNothingListedIsNoSection() {
        XCTAssertTrue(sections([]).isEmpty)
    }

    private func projects() -> SidebarProjects {
        var projects = SidebarProjects()
        projects.add(name: "Storefront", id: "one")
        projects.add(name: "Docs", id: "two")
        projects.move(["beta/api", "acme/web", "local/claude"], to: "one")
        projects.moveWorkspaces(["gamma", "acme"], to: "two")
        return projects
    }

    private let listed = [
        SidebarWorkspaceSessions(alias: "acme", keys: ["acme/web", "acme/api"]),
        SidebarWorkspaceSessions(alias: "beta", keys: ["beta/api", "beta/web"]),
        SidebarWorkspaceSessions(alias: "gamma", keys: ["gamma/api"]),
        SidebarWorkspaceSessions(alias: "local", keys: ["local/Operator", "local/claude"]),
    ]

    func testWithNoProjectEverySessionIsUnderAllInWorkspaceThenSessionOrder() {
        let flat = SidebarGroups.flat(SidebarProjects(), workspaces: listed)
        XCTAssertEqual(flat.all, [
            "acme/web", "acme/api", "beta/api", "beta/web", "gamma/api", "local/Operator", "local/claude",
        ])
        XCTAssertTrue(flat.projects.isEmpty)
    }

    func testAProjectListsItsOwnSessionsInItsOrderThenItsWorkspacesSessions() {
        let flat = SidebarGroups.flat(projects(), workspaces: listed)
        XCTAssertEqual(flat.projects.map(\.project.id), ["one", "two"])
        XCTAssertEqual(flat.projects[0].keys, ["beta/api", "acme/web", "local/claude"])
        // gamma before acme: the project's order of workspaces.
        XCTAssertEqual(flat.projects[1].keys, ["gamma/api", "acme/api"])
    }

    func testAllHoldsOnlyWhatIsInNoProject() {
        XCTAssertEqual(SidebarGroups.flat(projects(), workspaces: listed).all, ["beta/web", "local/Operator"])
    }

    func testASessionOfItsOwnWinsOverItsWorkspacesProject() {
        // acme is in "two" as a whole; acme/web went to "one" by itself.
        let flat = SidebarGroups.flat(projects(), workspaces: listed)
        XCTAssertTrue(flat.projects[0].keys.contains("acme/web"))
        XCTAssertFalse(flat.projects[1].keys.contains("acme/web"))
    }

    func testEverySessionIsDrawnExactlyOnce() {
        let flat = SidebarGroups.flat(projects(), workspaces: listed)
        let drawn = flat.all + flat.projects.flatMap(\.keys)
        XCTAssertEqual(drawn.sorted(), listed.flatMap(\.keys).sorted())
    }

    func testANewSessionInAProjectsWorkspaceLandsInTheProject() {
        var more = listed
        more[2] = SidebarWorkspaceSessions(alias: "gamma", keys: ["gamma/api", "gamma/new"])
        XCTAssertEqual(SidebarGroups.flat(projects(), workspaces: more).projects[1].keys, ["gamma/api", "gamma/new", "acme/api"])
    }

    func testWhatIsNotListedIsNotDrawnAndStaysAssigned() {
        let all = projects()
        // Only beta is listed: the focus, or the others offline.
        let flat = SidebarGroups.flat(all, workspaces: [listed[1]])
        XCTAssertEqual(flat.all, ["beta/web"])
        XCTAssertEqual(flat.projects[0].keys, ["beta/api"])
        XCTAssertEqual(flat.projects[1].keys, [])
        XCTAssertEqual(all.sessions(of: "one"), ["beta/api", "acme/web", "local/claude"])
        XCTAssertEqual(all.workspaces(of: "two"), ["gamma", "acme"])
    }

    func testAProjectWithNothingToDrawIsStillASection() {
        var empty = SidebarProjects()
        empty.add(name: "Storefront", id: "one")
        let flat = SidebarGroups.flat(empty, workspaces: listed)
        XCTAssertEqual(flat.projects.map(\.keys), [[]])
    }

    func testAllIsEmptyWhenEverythingIsInAProject() {
        var all = SidebarProjects()
        all.add(name: "Storefront", id: "one")
        all.moveWorkspaces(["acme", "beta", "gamma", "local"], to: "one")
        let flat = SidebarGroups.flat(all, workspaces: listed)
        XCTAssertEqual(flat.all, [])
        XCTAssertEqual(flat.projects[0].keys.count, 7)
    }
}

final class SidebarGroupingSettingTests: XCTestCase {
    private let saved = #"{"opsRepoPath":"/Users/alice/.config/devmachine","hostAlias":"devmachine","publicIP":"203.0.113.7","baseDomain":"example.com""#

    func testTheSidebarGroupsByWorkspaceByDefault() {
        XCTAssertEqual(AppSettings.empty.sidebarGrouping, .workspaces)
    }

    func testSettingsSavedBeforeItExistedReadAsWorkspaces() throws {
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data((saved + "}").utf8))
        XCTAssertEqual(decoded.sidebarGrouping, .workspaces)
    }

    func testAnUnknownGroupingReadsAsWorkspacesAndKeepsTheRest() throws {
        let decoded = try JSONDecoder().decode(
            AppSettings.self, from: Data((saved + #","sidebarGrouping":"teams"}"#).utf8))
        XCTAssertEqual(decoded.sidebarGrouping, .workspaces)
        XCTAssertEqual(decoded.baseDomain, "example.com")
    }

    func testEveryGroupingSurvivesASave() throws {
        for grouping in SidebarGrouping.allCases {
            var settings = AppSettings.empty
            settings.sidebarGrouping = grouping
            let decoded = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
            XCTAssertEqual(decoded.sidebarGrouping, grouping)
        }
    }

    func testEveryGroupingHasATitleAndItsOwnHelp() {
        XCTAssertEqual(SidebarGrouping.allCases.map(\.title), ["Workspaces", "Projects", "Machines"])
        XCTAssertEqual(Set(SidebarGrouping.allCases.map(\.help)).count, 3)
    }
}
