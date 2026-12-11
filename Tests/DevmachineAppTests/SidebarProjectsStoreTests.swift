import XCTest
import DevmachineCore
@testable import DevmachineApp

private struct AnsweringRunner: CommandRunner {
    let exitCode: Int32

    func run(executable: String, args: [String], environment: [String: String]?) throws -> String { "" }

    func runCapturing(executable: String, args: [String], environment: [String: String]?) throws
        -> (stdout: String, stderr: String, exitCode: Int32) {
        ("", exitCode == 0 ? "" : "no such session", exitCode)
    }
}

@MainActor
final class SidebarProjectsStoreTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suiteName = "app.devmachine.mac.tests.projects.\(UUID().uuidString)"

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func store(persists: Bool = true) -> SidebarProjectsStore {
        SidebarProjectsStore(defaults: defaults, persists: persists)
    }

    private func model() -> (AppModel, SidebarProjectsStore) {
        let model = AppModel(store: SessionStore(runner: BlockingRunner(output: "")))
        let projects = store(persists: false)
        model.sidebarProjects = projects
        return (model, projects)
    }

    func testProjectsAreKeptBetweenRuns() throws {
        let first = store()
        let id = try XCTUnwrap(first.add(name: "Storefront", moving: ["acme-devmachine/web"], workspaces: ["beta-devmachine"]))
        let second = store()
        XCTAssertEqual(second.projects.projects.map(\.name), ["Storefront"])
        XCTAssertEqual(second.projects.sessions(of: id), ["acme-devmachine/web"])
        XCTAssertEqual(second.projects.workspaces(of: id), ["beta-devmachine"])
    }

    func testADemoOrATestNeverSavesThem() {
        store(persists: false).add(name: "Storefront")
        XCTAssertNil(defaults.data(forKey: SidebarProjectsStore.key))
        XCTAssertTrue(SidebarProjectsStore.shared.projects.isEmpty)
    }

    func testSavedDataThatCannotBeReadStartsEmpty() {
        defaults.set(Data("not json".utf8), forKey: SidebarProjectsStore.key)
        XCTAssertTrue(store().projects.isEmpty)
    }

    func testANameAlreadyTakenAddsNothing() {
        let projects = store()
        XCTAssertNotNil(projects.add(name: "Storefront"))
        XCTAssertNil(projects.add(name: "storefront", moving: ["acme-devmachine/web"]))
        XCTAssertEqual(projects.projects.projects.count, 1)
        XCTAssertNil(projects.projects.project(of: "acme-devmachine/web"))
    }

    func testTheSheetCreatesAProjectAndMovesTheMembersIn() {
        let (model, projects) = model()
        model.pendingProjectName = .new(sessions: ["acme-devmachine/web", "local/claude"], workspaces: ["beta-devmachine"])
        model.nameProject(model.pendingProjectName!, "  Storefront ")
        XCTAssertNil(model.pendingProjectName)
        let project = projects.projects.projects.first
        XCTAssertEqual(project?.name, "Storefront")
        XCTAssertEqual(project?.sessions, ["acme-devmachine/web", "local/claude"])
        XCTAssertEqual(project?.workspaces, ["beta-devmachine"])
    }

    func testAnEmptyNameCancelsTheSheet() {
        let (model, projects) = model()
        model.pendingProjectName = .new(sessions: ["acme-devmachine/web"])
        model.nameProject(.new(sessions: ["acme-devmachine/web"]), "   ")
        XCTAssertNil(model.pendingProjectName)
        XCTAssertTrue(projects.projects.isEmpty)
    }

    func testATakenNameKeepsTheSheetOpen() {
        let (model, projects) = model()
        projects.add(name: "Storefront")
        let request = ProjectNameRequest.new(sessions: ["acme-devmachine/web"])
        model.pendingProjectName = request
        model.nameProject(request, "storefront")
        XCTAssertEqual(model.pendingProjectName, request)
        XCTAssertEqual(projects.projects.projects.count, 1)
    }

    func testTheSheetRenamesAProject() throws {
        let (model, projects) = model()
        let id = try XCTUnwrap(projects.add(name: "Storefront"))
        model.pendingProjectName = .rename(id: id, current: "Storefront")
        model.nameProject(.rename(id: id, current: "Storefront"), "Shop")
        XCTAssertNil(model.pendingProjectName)
        XCTAssertEqual(projects.projects.projects.map(\.name), ["Shop"])
    }

    func testDeletingAProjectUnfoldsItAndFreesItsMembers() throws {
        let (model, projects) = model()
        let id = try XCTUnwrap(projects.add(name: "Storefront", moving: ["acme-devmachine/web"], workspaces: ["beta-devmachine"]))
        model.toggleWorkspaceCollapsed(SidebarProjectRow.collapseKey(id))
        model.deleteProject(id)
        XCTAssertTrue(projects.projects.isEmpty)
        XCTAssertFalse(model.workspaceCollapse.isCollapsed(SidebarProjectRow.collapseKey(id)))
    }

    func testEndingARemoteSessionTakesItOutOfItsProject() throws {
        let (model, projects) = model()
        let id = try XCTUnwrap(projects.add(name: "Storefront", moving: ["acme-devmachine/web", "acme-devmachine/api"]))
        model.forgetDeletedSession(SessionRef(alias: "acme-devmachine", name: "web"))
        XCTAssertEqual(projects.projects.sessions(of: id), ["acme-devmachine/api"])
    }

    func testRemovingALocalSessionTakesItOutOfItsProject() throws {
        let (model, projects) = model()
        model.addLocalSession(path: "/Users/alice/dev/acme")
        let key = SessionTurns.key(alias: Workspace.local.alias, session: "acme")
        let id = try XCTUnwrap(projects.add(name: "Storefront", moving: [key, "beta-devmachine/api"]))
        model.removeLocalSession(handle: "acme")
        XCTAssertEqual(projects.projects.sessions(of: id), ["beta-devmachine/api"])
    }

    func testRenamingALocalSessionKeepsItInItsProject() throws {
        let (model, projects) = model()
        model.addLocalSession(path: "/Users/alice/dev/acme")
        let key = SessionTurns.key(alias: Workspace.local.alias, session: "acme")
        let id = try XCTUnwrap(projects.add(name: "Storefront", moving: [key]))
        model.renameLocalSession(handle: "acme", to: "shop")
        XCTAssertEqual(projects.projects.sessions(of: id), [key])
        model.removeLocalSession(handle: "acme")
    }

    private func renamed(exitCode: Int32) async throws -> [String] {
        let model = AppModel(store: SessionStore(runner: AnsweringRunner(exitCode: exitCode)))
        let projects = store(persists: false)
        model.sidebarProjects = projects
        let id = try XCTUnwrap(projects.add(name: "Storefront", moving: ["acme-devmachine/web", "acme-devmachine/api"]))
        model.renameSession(alias: "acme-devmachine", old: "api", new: "server")
        for _ in 0..<200 where !model.activeTasks.isEmpty || projects.projects.sessions(of: id).contains("acme-devmachine/api") {
            if exitCode != 0, model.activeTasks.isEmpty { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        return projects.projects.sessions(of: id)
    }

    func testARemoteRenameCarriesTheSessionsProjectOver() async throws {
        let sessions = try await renamed(exitCode: 0)
        XCTAssertEqual(sessions, ["acme-devmachine/web", "acme-devmachine/server"])
    }

    func testARemoteRenameThatFailsLeavesTheProjectAsItWas() async throws {
        let sessions = try await renamed(exitCode: 1)
        XCTAssertEqual(sessions, ["acme-devmachine/web", "acme-devmachine/api"])
    }

    func testARowNamesItsWorkspaceBeforeWhatItAlreadySaid() {
        XCTAssertEqual(SidebarProjectRow.subtitle(place: "acme", "main"), "acme · main")
        XCTAssertEqual(SidebarProjectRow.subtitle(place: "acme", nil), "acme")
        XCTAssertEqual(SidebarProjectRow.subtitle(place: nil, "main"), "main")
        XCTAssertNil(SidebarProjectRow.subtitle(place: nil, nil))
    }

    func testOpeningASessionAnswersItsKeySoAProjectCanTakeIt() throws {
        let (model, projects) = model()
        let before = Set(model.localSessions.map(\.handle))
        let key = try XCTUnwrap(model.openSession(in: Workspace.local.alias, startup: .program(.terminal)))
        let handle = try XCTUnwrap(model.localSessions.map(\.handle).first { !before.contains($0) })
        XCTAssertEqual(key, SessionTurns.key(alias: Workspace.local.alias, session: handle))
        let id = try XCTUnwrap(projects.add(name: "Storefront", moving: [key]))
        XCTAssertEqual(projects.projects.sessions(of: id), [key])
        model.removeLocalSession(handle: handle)
        XCTAssertEqual(projects.projects.sessions(of: id), [])
    }

    func testARemoteSessionsKeyIsKnownBeforeItExists() throws {
        let (model, _) = model()
        let key = try XCTUnwrap(model.openSession(in: "acme-devmachine", startup: .program(.terminal)))
        XCTAssertTrue(key.hasPrefix("acme-devmachine/"))
        XCTAssertNil(model.openSession(in: "acme-devmachine", startup: .command("   ")))
    }
}
