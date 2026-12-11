import Foundation
import SwiftUI
import DevmachineCore

struct SettingsDraft: Equatable {
    var value: AppSettings

    init(value: AppSettings = .empty) {
        self.value = value
    }

    var committedValue: AppSettings {
        var result = value
        result.opsRepoPath = result.opsRepoPath.trimmingCharacters(in: .whitespaces)
        result.hostAlias = result.hostAlias.trimmingCharacters(in: .whitespaces)
        result.publicIP = result.publicIP.trimmingCharacters(in: .whitespaces)
        result.baseDomain = result.baseDomain.trimmingCharacters(in: .whitespaces)
        return result
    }

    func launchOptions(using facade: HarnessSettingsFacade, on place: LaunchPlace) -> [HarnessLaunchOption] {
        facade.launchOptions(for: value, on: place)
    }

    mutating func setHarness(
        _ id: HarnessID,
        enabled: Bool,
        using facade: HarnessSettingsFacade
    ) -> HarnessActivationResult {
        if enabled {
            return facade.enable(id, in: &value)
        }

        // AppSettings owns normalization so the draft and persisted settings
        // cannot disagree about what disabling a harness means.
        value.enabledHarnesses.removeAll { $0 == id }
        return .success
    }
}

private struct HarnessSettingsFacadeKey: EnvironmentKey {
    static let defaultValue = HarnessSettingsFacade()
}

private struct CollapsedSidebarButtonFrameKey: EnvironmentKey {
    static let defaultValue: CGRect? = nil
}

extension EnvironmentValues {
    /// The button that reopens the collapsed sidebar, in `ContentView.windowSpace`;
    /// nil while the sidebar is shown. Home keeps its cards out from under it.
    var collapsedSidebarButtonFrame: CGRect? {
        get { self[CollapsedSidebarButtonFrameKey.self] }
        set { self[CollapsedSidebarButtonFrameKey.self] = newValue }
    }

    var harnessSettingsFacade: HarnessSettingsFacade {
        get { self[HarnessSettingsFacadeKey.self] }
        set { self[HarnessSettingsFacadeKey.self] = newValue }
    }
}

@MainActor
final class SettingsStore: ObservableObject {
    /// Single instance for the whole app: `TerminalRegistry` is a singleton too
    /// and has no view environment to read the settings from.
    static let shared = SettingsStore(drivesTextSize: true)

    private static let key = "appSettings"

    @Published var settings: AppSettings? {
        didSet {
            save()
            syncLogLevel()
            syncSSHAgentSocketPreference()
            syncTextSize()
            syncTheme()
        }
    }

    /// The size the Appearance slider shows before Save. The whole app draws
    /// at it, and Save, Cancel or leaving Settings ends it.
    @Published private(set) var previewUIFontScale: Double? {
        didSet { syncTextSize() }
    }

    var effectiveUIFontScale: Double {
        previewUIFontScale ?? settings?.uiFontScale ?? Appearance.defaultUIFontScale
    }

    /// Not published: the page observes it itself, and the whole app does not
    /// redraw on every key typed in Settings.
    private var pageDraft: SettingsPageDraft?

    private let defaults: UserDefaults
    private let persists: Bool
    private let drivesTextSize: Bool

    init(defaults: UserDefaults = .standard, drivesTextSize: Bool = false) {
        self.defaults = defaults
        self.drivesTextSize = drivesTextSize
        persists = !DemoMode.isActive
        guard persists else {
            settings = DemoData.settings
            if let grouping = SidebarGroupingDemo.grouping { settings?.sidebarGrouping = grouping }
            return
        }
        guard let data = defaults.data(forKey: Self.key) else { return }
        settings = try? JSONDecoder().decode(AppSettings.self, from: data)
        syncSSHAgentSocketPreference()
        syncLogLevel()
        syncTheme()
    }

    private func syncLogLevel() {
        guard drivesTextSize else { return }
        AppLog.applyDebugLogging(settings?.debugLogging == true)
    }

    /// Keeps `RemoteCommands.SSHAgentSocketPreference` current, so any code
    /// that opens an ssh/mosh connection — including `DevmachineCore`, which
    /// cannot see this store — picks up a changed preference for its very
    /// next connection, without threading the setting through by hand.
    private func syncSSHAgentSocketPreference() {
        RemoteCommands.SSHAgentSocketPreference.shared.update(settings?.sshAgentSocket)
    }

    /// Set here, not from a view's `onChange`, so the tree the new setting
    /// rebuilds is drawn at the new size: `onChange` runs after that render,
    /// and a view nothing re-renders kept the old size until hovered.
    private func syncTextSize() {
        guard drivesTextSize else { return }
        DMFont.scale = effectiveUIFontScale
        DMFont.usesGeist = settings?.floatingPanels ?? AppSettings.floatingPanelsDefault
    }

    /// The saved theme reaches `ThemeStore`, which draws it.
    private func syncTheme() {
        guard drivesTextSize else { return }
        ThemeStore.shared.select(settings?.theme ?? ThemeFormat.defaultThemeID)
    }

    /// Each preview rebuilds the window, so it moves only in the slider's steps.
    func preview(uiFontScale: Double) {
        let stepsPerUnit = 20.0
        let snapped = Appearance.clampUIFontScale((uiFontScale * stepsPerUnit).rounded() / stepsPerUnit)
        guard snapped != previewUIFontScale else { return }
        previewUIFontScale = snapped
    }

    /// One step of the Appearance slider, saved at once: what ⌘+ and ⌘−
    /// do. An open Settings page shows the new size too, so its Save does
    /// not put the old one back.
    func stepUIFontScale(by steps: Int) {
        guard var next = settings else { return }
        next.uiFontScale = Self.steppedUIFontScale(effectiveUIFontScale, by: steps)
        guard next.uiFontScale != settings?.uiFontScale || previewUIFontScale != nil else { return }
        previewUIFontScale = nil
        pageDraft?.uiFontScale = next.uiFontScale
        settings = next
    }

    func resetUIFontScale() {
        guard var next = settings else { return }
        next.uiFontScale = Appearance.defaultUIFontScale
        previewUIFontScale = nil
        pageDraft?.uiFontScale = next.uiFontScale
        settings = next
    }

    /// One point on the terminal's own font, saved at once: what ⌘+ and
    /// ⌘− do while a terminal has the keyboard.
    func stepTerminalFontSize(by points: Int) {
        guard var next = settings else { return }
        next.terminalFontSize = Appearance.clampTerminalFontSize(next.terminalFontSize.rounded() + Double(points))
        guard next.terminalFontSize != settings?.terminalFontSize else { return }
        pageDraft?.terminalFontSize = next.terminalFontSize
        settings = next
        if drivesTextSize { TerminalRegistry.shared.applyTerminalFontSize() }
    }

    func resetTerminalFontSize() {
        guard var next = settings else { return }
        next.terminalFontSize = Appearance.defaultTerminalFontSize
        pageDraft?.terminalFontSize = next.terminalFontSize
        settings = next
        if drivesTextSize { TerminalRegistry.shared.applyTerminalFontSize() }
    }

    /// The Appearance picker's choice, saved at once: the sidebar regroups
    /// while Settings is still open, and Save keeps it.
    func setSidebarGrouping(_ grouping: SidebarGrouping) {
        pageDraft?.sidebarGrouping = grouping
        guard var next = settings, next.sidebarGrouping != grouping else { return }
        next.sidebarGrouping = grouping
        settings = next
    }

    static let uiFontScaleStep = 0.05

    static func steppedUIFontScale(_ scale: Double, by steps: Int) -> Double {
        let stepsPerUnit = 1 / uiFontScaleStep
        return Appearance.clampUIFontScale(((scale * stepsPerUnit).rounded() + Double(steps)) / stepsPerUnit)
    }

    func settingsPageDraft(initialSection: SettingsSection) -> SettingsPageDraft {
        if let pageDraft { return pageDraft }
        let fresh = SettingsPageDraft(section: initialSection)
        pageDraft = fresh
        return fresh
    }

    func leaveSettingsPage() {
        pageDraft = nil
        previewUIFontScale = nil
        if drivesTextSize { ThemeStore.shared.preview(nil) }
    }

    var isConfigured: Bool { settings != nil }

    func draft() -> SettingsDraft {
        SettingsDraft(value: settings ?? .empty)
    }

    func commit(_ draft: SettingsDraft) {
        settings = draft.committedValue
        previewUIFontScale = nil
        if drivesTextSize { ThemeStore.shared.preview(nil) }
    }

    private func save() {
        guard persists else { return }
        guard let settings, let data = try? JSONEncoder().encode(settings) else {
            defaults.removeObject(forKey: Self.key)
            return
        }
        defaults.set(data, forKey: Self.key)
    }
}
