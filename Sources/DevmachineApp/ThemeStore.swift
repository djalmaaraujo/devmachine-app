import AppKit
import SwiftUI
import DevmachineCore
import HarnessUsageKit

/// Which theme the app is drawn with, and the themes there are to pick: the
/// three the app ships and the ones the installed packages carry, read
/// through `devmachine themes list`.
///
/// The catalog fails open. With no CLI, a CLI that has no `themes` command,
/// or any failed read, the app shows its own themes and no error: a look is
/// never worth a failure card.
@MainActor
final class ThemeStore: ObservableObject {
    static let shared: ThemeStore = {
        // Demo mode and tests keep nothing between runs and never run the CLI.
        let isolated = DemoMode.isActive || NSClassFromString("XCTestCase") != nil
        if isolated {
            return ThemeStore(runtime: .shared, drivesApp: true)
        }
        return ThemeStore(
            runtime: .shared, defaults: UserDefaults.standard, read: { ThemeStore.liveRead() }, drivesApp: true)
    }()

    static let rememberedKey = "rememberedTheme"

    /// The catalog as last read; nil until a read worked.
    @Published private(set) var catalog: ThemeCatalog?
    @Published private(set) var selectedID: String
    /// A theme tried in Settings before Save.
    @Published private(set) var previewID: String?
    @Published private(set) var active: DMTheme
    @Published private(set) var isReading = false

    private let runtime: ThemeRuntime
    private let defaults: UserDefaults?
    private let read: @Sendable () -> ThemeCatalog?
    private let drivesApp: Bool
    private var catalogWasRead = false

    /// `read` returns nil when the CLI cannot list themes, for any reason.
    init(
        runtime: ThemeRuntime = ThemeRuntime(), selected: String = ThemeFormat.defaultThemeID,
        defaults: UserDefaults? = nil, read: @escaping @Sendable () -> ThemeCatalog? = { nil },
        drivesApp: Bool = false
    ) {
        self.runtime = runtime
        self.defaults = defaults
        self.read = read
        self.drivesApp = drivesApp
        selectedID = selected
        active = ThemeSelection.atLaunch(selected: selected, remembered: Self.remembered(in: defaults))
        apply()
    }

    /// The app's own themes, then the packages'.
    var themes: [DMTheme] { ThemeSelection.available(catalog: catalog) }

    var problems: [ThemeCatalogProblem] { catalog?.problems ?? [] }

    /// The theme Settings marks as picked.
    var shownID: String { previewID ?? selectedID }

    /// The saved theme is not among the ones there are, so the default is
    /// drawn in its place.
    var selectionIsMissing: Bool {
        catalogWasRead && !themes.contains { $0.id == selectedID }
    }

    /// The saved choice changed (Settings was saved, or loaded at launch).
    func select(_ id: String) {
        let id = id.isEmpty ? ThemeFormat.defaultThemeID : id
        guard id != selectedID || previewID != nil else { return }
        selectedID = id
        previewID = nil
        resolve()
    }

    /// Draws a theme before it is saved; nil goes back to the saved one.
    func preview(_ id: String?) {
        guard id != previewID else { return }
        previewID = id == selectedID ? nil : id
        resolve()
    }

    /// Reads the packages' themes again. Never fails: a read that did not
    /// work leaves what there was.
    func reload() async {
        guard !isReading else { return }
        isReading = true
        let read = self.read
        let next = await Task.detached { read() }.value
        isReading = false
        guard let next else {
            resolve()
            return
        }
        catalogWasRead = true
        if catalog != next { catalog = next }
        resolve()
    }

    func reloadSoon() {
        Task { await reload() }
    }

    private func resolve() {
        let id = shownID
        let next: DMTheme
        if catalogWasRead {
            next = ThemeSelection.resolve(selected: id, available: themes)
        } else {
            next = ThemeSelection.afterCatalog(
                selected: id, catalog: nil, remembered: Self.remembered(in: defaults))
        }
        if previewID == nil { remember(next) }
        guard next != active else { return }
        active = next
        apply()
    }

    /// A package theme is kept between runs, so the next launch opens in it
    /// before the catalog is read. Only once the catalog was read without
    /// it is it forgotten.
    private func remember(_ theme: DMTheme) {
        guard let defaults else { return }
        if !theme.isBuiltIn, theme.id == selectedID {
            defaults.set(theme.remembered(), forKey: Self.rememberedKey)
        } else if catalogWasRead || ThemeSelection.available(catalog: nil).contains(where: { $0.id == selectedID }) {
            defaults.removeObject(forKey: Self.rememberedKey)
        }
    }

    private static func remembered(in defaults: UserDefaults?) -> DMTheme? {
        DMTheme.remembered(from: defaults?.data(forKey: rememberedKey))
    }

    private func apply() {
        runtime.apply(active)
        guard drivesApp else { return }
        HarnessUsageColors.apply(Self.usageColors(for: active))
        // The system's own controls, materials, menus and alerts follow.
        NSApp?.appearance = NSAppearance(named: active.appearance == .light ? .aqua : .darkAqua)
    }

    static func usageColors(for theme: DMTheme) -> HarnessUsageColors {
        HarnessUsageColors(
            background: Color(theme.color(.content)), cardBackground: Color(theme.color(.surface)),
            track: Color(theme.color(.active)), accent: Color(theme.color(.success)),
            primaryText: Color(theme.color(.ink)), secondaryText: Color(theme.color(.muted)),
            skeleton: Color(theme.color(.skeleton)), shimmer: Color(theme.color(.hover)),
            mask: Color(theme.color(.shade).withAlpha(1)))
    }

    /// The packages' themes from the installed CLI, or nil when it cannot
    /// say: not installed, too old to know `themes`, or a failed run.
    nonisolated static func liveRead() -> ThemeCatalog? {
        read { try DevmachineCLI.resolve() }
    }

    nonisolated static func read(using cli: () throws -> DevmachineCLI) -> ThemeCatalog? {
        do {
            let cli = try cli()
            guard let data = try cli.themesList() else {
                return ThemeCatalog.ownPackages(configDirectory: try cli.configPath().path)
            }
            return try ThemeCatalog.decode(data)
        } catch {
            AppLog.shared.info("themes", "package themes were not read: \(error.localizedDescription)")
            return nil
        }
    }
}
