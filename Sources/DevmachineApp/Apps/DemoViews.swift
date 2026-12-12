import SwiftUI
import DevmachineCore

/// The views walk (`DEVMACHINE_DEMO_WALK=views`): the CLI's example package
/// drawn by the app, every part of a views screen once. `240`–`247` are the
/// window (the list with its groups, badges and row buttons, a filter set,
/// a row's panel, the other tabs, no items, a source that failed, and the
/// question before one of the person's own apps runs); `250`–`257` are the
/// sheets, each drawn alone. Run it with `DEVMACHINE_DEMO_THEME` and
/// `DEVMACHINE_DEMO_UI_SCALE` to see it light, dark and at 110%.
@MainActor
enum DemoViews {
    static let screens: [DemoSnapshots.Screen] = [
        "views-list", "views-filtered", "views-detail", "views-keys", "views-setup", "views-empty", "views-failed",
        "views-consent", "views-form", "views-form-errors", "views-flow-note", "views-flow-fields", "views-waiting",
        "views-pick", "views-confirm", "views-result", "views-searching", "views-next-page",
    ].enumerated().map { index, id in
        DemoSnapshots.Screen(
            id: id, fileName: "\(240 + index + (index >= 8 ? 2 : 0))-\(id).png", settleNanoseconds: 900_000_000)
    }

    static let sheets: Set<String> = [
        "views-form", "views-form-errors", "views-flow-note", "views-flow-fields", "views-waiting", "views-pick",
        "views-confirm", "views-result",
    ]

    static func handles(_ id: String) -> Bool { screens.contains { $0.id == id } }

    /// What the hub answers with for the screen being drawn: "", "empty" or
    /// "failing".
    static var mode: String {
        get { DemoHub.mode }
        set { DemoHub.mode = newValue }
    }
    private static var sheetStore: AppViewsStore?

    private static func settle(_ seconds: Double = 0.4) async {
        try? await Task.sleep(for: .seconds(seconds))
    }

    private static func item(_ store: AppViewsStore, _ id: String) -> AppJSON {
        store.state(of: "connectors").items.first { $0.value(at: "id")?.text == id } ?? .object([:])
    }

    static func prepare(_ id: String, model: AppModel) async {
        guard let hub = DemoHub.app else { return }
        AppViewsStores.shared.runner = DemoHub.runner
        mode = id == "views-empty" ? "empty" : id == "views-failed" ? "failing" : ""
        if sheets.contains(id) {
            await prepareSheet(id, hub: hub)
            return
        }
        var shownApp = hub
        if id == "views-consent" {
            // The same screen as one of the person's own apps, which asks first.
            shownApp = AppEntry(id: "my-hub", title: "My hub", icon: "", screen: hub.screen)
        }
        AppCatalogStore.shared.pin(AppCatalog(apps: [shownApp]))
        AppViewsStores.shared.keep(only: [])
        model.openApp(shownApp)
        await settle()
        guard let store = AppViewsStores.shared.store(for: shownApp) else { return }
        switch id {
        case "views-searching":
            if let tab = store.currentTab { store.setSearch("feed 1", in: tab) }
            await settle(0.6)
        case "views-next-page":
            if let tab = store.currentTab {
                store.loadMore(tab)
                await settle()
                store.loadMore(tab)
            }
        case "views-filtered":
            store.filters["connectors", default: [:]]["installed"] = "true"
        case "views-detail":
            if let tab = store.currentTab, let row = store.rows(of: tab).first { store.openRow(row, in: tab) }
        case "views-keys", "views-empty":
            store.select("keys")
        case "views-setup":
            store.select("setup")
        default:
            break
        }
        await settle()
    }

    private static func prepareSheet(_ id: String, hub: AppEntry) async {
        guard case let .views(views) = hub.screen else { return }
        let store = AppViewsStore(
            app: hub, views: views, runner: DemoHub.runner, approvals: nil, open: { _ in }, copy: { _ in },
            sleep: { _ in try? await Task.sleep(for: .seconds(3600)) })
        sheetStore = store
        store.appeared()
        await settle()
        let rowActions = views.tabs[0].actions?.row ?? []
        func open(_ index: Int, on id: String) {
            store.perform(rowActions[index], path: AppActionPath.row(tab: "connectors", index: index), item: item(store, id))
        }
        switch id {
        case "views-form":
            open(2, on: "tracker")
            await settle()
            store.form?.state.values["scope"] = .string("write")
            store.form?.state.values["groups"] = .list([.string("engineering"), .string("everyone")])
            store.form?.state.values["notes"] = .string("Read and write for the two teams that own it.")
        case "views-form-errors":
            if let primary = views.tabs[1].actions?.primary {
                store.perform(primary, path: AppActionPath.primary(tab: "keys"), item: .object([:]))
            }
            store.form?.state.values["label"] = .string("laptop")
            store.advance()
        case "views-flow-note":
            open(0, on: "mail")
        case "views-flow-fields":
            open(0, on: "wiki")
        case "views-waiting":
            open(0, on: "mail")
            store.advance()
        case "views-pick":
            if let primary = views.tabs[0].actions?.primary {
                store.perform(primary, path: AppActionPath.primary(tab: "connectors"), item: .object([:]))
            }
        case "views-confirm":
            open(5, on: "tracker")
        case "views-result":
            if let primary = views.tabs[1].actions?.primary {
                store.perform(primary, path: AppActionPath.primary(tab: "keys"), item: .object([:]))
            }
            store.form?.state.values["label"] = .string("phone")
            store.advance()
        default:
            break
        }
        await settle(0.6)
    }

    @ViewBuilder
    static func sheet(_ id: String, model: AppModel) -> some View {
        if let store = sheetStore {
            Group {
                if let pending = store.pending {
                    AppViewConfirmSheet(store: store, pending: pending)
                } else if let shown = store.shown {
                    AppViewResultSheet(shown: shown, onClose: {})
                } else {
                    AppViewFormSheet(store: store)
                }
            }
            .environmentObject(model)
        }
    }
}
