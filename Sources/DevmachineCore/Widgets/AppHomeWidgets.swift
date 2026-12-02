import Foundation

/// The devmachine-app widgets Home can add before the CLI's catalog lists
/// them: the app draws them itself, so a CLI or packages release that does
/// not know them yet never blocks one. A catalog entry of the same name wins.
/// A board keeps them as a typed entry (`type: devmachine-app/<name>`), which
/// every CLI leaves alone: a type it does not know is not a board problem.
public enum AppHomeWidgets {
    public static let package = DefaultStackBoard.package

    struct Spec {
        let provider: String
        let every: String
        let sizes: [String]
        let defaultSize: String
        let summary: String
    }

    static let specs: [String: Spec] = [
        "agent-approvals": Spec(
            provider: "app/agent-approvals", every: "5s", sizes: ["medium", "large", "wide", "tall"],
            defaultSize: "large",
            summary: "The coding agent sessions waiting for you, oldest first, with their options to answer."),
        "agent-sessions": Spec(
            provider: "app/agent-sessions", every: "5s", sizes: ["medium", "large", "tall"], defaultSize: "large",
            summary: "Every coding agent session and what it is doing: working, waiting for you, done or idle."),
        "agent-usage-summary": Spec(
            provider: "app/agent-usage-summary", every: "60s", sizes: ["small", "medium", "wide"], defaultSize: "medium",
            summary: "Tokens across your coding agents: today, the last seven days, per agent and per model."),
        "scheduled-tasks": Spec(
            provider: "app/scheduled-tasks", every: "5m", sizes: ["medium", "large", "wide"], defaultSize: "large",
            summary: "Each scheduled task: when it runs next and how its last run ended."),
        "pull-request-checks": Spec(
            provider: "app/pull-request-checks", every: "60s", sizes: ["small", "medium", "large", "tall"],
            defaultSize: "medium",
            summary: "Each open pull request with the state of its checks, the failing ones first."),
        "quick-prompt": Spec(
            provider: "app/quick-prompt", every: "60s", sizes: ["medium", "large", "wide"], defaultSize: "wide",
            summary: "Send one prompt to a coding agent in a new chat and see where the answer went."),
    ]

    public static var viewKinds: Set<String> { Set(specs.keys.map { "app.\($0)" }) }

    public static func catalogWidget(_ widget: String) -> CatalogWidget? {
        guard let spec = specs[widget] else { return nil }
        return CatalogWidget(
            name: "\(package)/\(widget)", summary: spec.summary, requiresEngine: ">= 1.9", fits: ["canvas"],
            source: CatalogSource(name: spec.provider, every: spec.every), viewKind: "app.\(widget)",
            sizes: spec.sizes, defaultSize: spec.defaultSize, places: [], surfaces: [DefaultBoard.surface],
            origin: "app")
    }

    public static var all: [CatalogWidget] { specs.keys.sorted().compactMap(catalogWidget) }
}

/// The catalog Home reads: the CLI's, plus every built-in Home widget it
/// does not list itself.
public enum HomeCatalog {
    public static func merged(_ catalog: WidgetCatalog?, contract: WidgetContract = .current) -> WidgetCatalog {
        let known = catalog?.widgets ?? []
        let names = Set(known.map(\.name))
        var merged = WidgetCatalog(
            engine: catalog?.engine ?? contract.engine, packagesRelease: catalog?.packagesRelease ?? "",
            widgets: known + AppHomeWidgets.all.filter { !names.contains($0.name) },
            problems: catalog?.problems ?? [], providers: catalog?.providers)
        merged.isStale = catalog?.isStale ?? false
        return merged
    }

    /// A typed entry resolves against the merged catalog. With no catalog
    /// read yet only a built-in widget resolves; any other waits (nil), as
    /// it always did, so a slow first read never shows "Widget not found".
    public static func resolve(
        _ widget: BoardWidget, catalog: WidgetCatalog?, contract: WidgetContract = .current
    ) -> WidgetResolution? {
        if widget.isInline { return WidgetResolution.resolveInline(widget, catalog: catalog, contract: contract) }
        let merged = merged(catalog, contract: contract)
        if catalog == nil, merged.widget(named: widget.type) == nil { return nil }
        return WidgetResolution.resolve(widget, in: merged, contract: contract)
    }

    /// What Home's "+" gallery lists; the built-in widgets are there even
    /// while the catalog loads or failed.
    public static func galleryEntries(_ catalog: WidgetCatalog?, contract: WidgetContract = .current) -> [CatalogWidget] {
        WidgetGallery.entries(merged(catalog, contract: contract), surface: DefaultBoard.surface)
    }
}
