import SwiftUI
import AppKit
import DevmachineCore

/// The dialog over the window for an app: add one, change one, remove one.
enum AppSheet: Identifiable, Equatable {
    case add
    case edit(AppEntry)
    case remove(AppEntry)

    var id: String {
        switch self {
        case .add: "add"
        case let .edit(app): "edit." + app.id
        case let .remove(app): "remove." + app.id
        }
    }
}

/// Presents the app dialogs over the main window.
struct AppSheetPresenter: ViewModifier {
    @EnvironmentObject private var model: AppModel

    func body(content: Content) -> some View {
        content.sheet(item: $model.appSheet) { sheet in
            AppSheetView(sheet: sheet, onClose: { model.appSheet = nil })
                .environmentObject(model)
        }
    }
}

struct AppSheetView: View {
    let sheet: AppSheet
    let onClose: () -> Void

    var body: some View {
        switch sheet {
        case .add: AppFormSheet(editing: nil, onClose: onClose)
        case let .edit(app): AppFormSheet(editing: app, onClose: onClose)
        case let .remove(app): AppRemoveSheet(app: app, onClose: onClose)
        }
    }
}

/// The two ways to add an app: a site, which the form writes through
/// `devmachine apps add`, or a description the Operator turns into one.
enum AppFormKind: String, CaseIterable, Identifiable {
    case browser, custom

    var id: String { rawValue }
    var title: String { self == .browser ? "Browser app" : "Custom app" }
}

enum AppFormCopy {
    static let operatorOff = "The Operator session is turned off, so there is nobody to hand this to. "
        + "Turn it on in Settings \u{2192} General \u{2192} Enable Operator session."
    static let customHint = "Say what you want in the sidebar: a dashboard of widgets, a page for a tool you run, "
        + "anything the devmachine CLI can describe. The Operator session opens with your request and makes the "
        + "app with `devmachine apps`."
    static let iconHint = "Left on Site icon, the app shows the site's own icon, or its initials until one is found."
    static let symbols = [
        "globe", "bubble.left.and.bubble.right", "envelope", "calendar", "chart.bar", "doc.text", "folder",
        "music.note", "play.rectangle", "cart", "creditcard", "hammer", "terminal", "book", "star", "bolt",
    ]
}

struct AppFormSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dmMetrics) private var m
    @ObservedObject private var catalog = AppCatalogStore.shared
    let editing: AppEntry?
    let onClose: () -> Void
    @State private var kind: AppFormKind
    @State private var draft: AppDraft
    @State private var picksSymbol: Bool
    @State private var request = ""
    @State private var failure: String?
    @State private var saving = false
    @FocusState private var focus: Field?

    private enum Field { case title, address, request }

    init(editing: AppEntry?, onClose: @escaping () -> Void, kind: AppFormKind = .browser, draft: AppDraft? = nil) {
        self.editing = editing
        self.onClose = onClose
        let start = draft ?? editing.map(AppDraft.init) ?? AppDraft()
        _kind = State(initialValue: kind)
        _draft = State(initialValue: start)
        _picksSymbol = State(initialValue: !start.icon.isEmpty)
    }

    private var isWeb: Bool { editing.map { $0.webProfile != nil } ?? true }
    private var operatorOn: Bool { model.settings?.operatorSessionEnabled != false }

    private var effective: AppDraft {
        var value = draft
        if !picksSymbol { value.icon = "" }
        return value
    }

    private var arguments: [String]? {
        if let editing { return effective.editArguments(for: editing) }
        return effective.addArguments(taken: Set(catalog.catalog.apps.filter { $0.package.isEmpty }.map(\.id)))
    }

    private var canSave: Bool {
        guard !saving else { return false }
        if kind == .custom { return operatorOn && !request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return arguments != nil
    }

    var body: some View {
        DMDialogShell(
            systemImage: editing == nil ? "plus.app" : "square.and.pencil",
            title: editing.map { "Edit \($0.title)" } ?? "Add an app",
            subtitle: editing == nil ? "A place of its own in the sidebar." : nil, onClose: onClose
        ) {
            if editing == nil {
                Picker("", selection: $kind) {
                    ForEach(AppFormKind.allCases) { Text(verbatim: $0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            if kind == .browser { browserFields } else { customFields }
            if let failure {
                DMBanner(message: failure, tint: Color.dmDanger, lineLimit: 4) { EmptyView() }
            }
        } footerTrailing: {
            DMButton("Cancel", variant: .ghost, action: onClose)
                .keyboardShortcut(.cancelAction)
            DMButton(saveTitle, isLoading: saving, action: save)
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
        }
        .onAppear { focus = editing == nil ? .address : .title }
        .onChange(of: kind) { _, kind in focus = kind == .custom ? .request : .address }
    }

    private var saveTitle: String {
        if editing != nil { return "Save" }
        return kind == .custom ? "Ask the Operator" : "Add"
    }

    @ViewBuilder
    private var browserFields: some View {
        if isWeb {
            DMDialogField(label: "Address") {
                TextField("https://example.com", text: $draft.address)
                    .font(.dm(13, design: .monospaced))
                    .dmField()
                    .focused($focus, equals: .address)
                    .onSubmit { if canSave { save() } }
            }
        }
        DMDialogField(label: "Title") {
            TextField("What the sidebar calls it", text: $draft.title)
                .font(.dm(13))
                .dmField()
                .focused($focus, equals: .title)
                .onSubmit { if canSave { save() } }
        }
        DMDialogField(label: "Icon", hint: isWeb ? AppFormCopy.iconHint : nil) {
            HStack(spacing: m.space.md) {
                RailIconView(icon: preview, selected: true)
                    .foregroundStyle(Color.dmInk)
                    .frame(width: m.pt(28), height: m.pt(24))
                Picker("", selection: $picksSymbol) {
                    Text(verbatim: isWeb ? "Site icon" : "Initials").tag(false)
                    Text(verbatim: "Symbol").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: m.pt(190))
                Spacer(minLength: 0)
            }
            if picksSymbol { symbolPicker }
        }
        Toggle(isOn: $draft.rail) {
            Text(verbatim: "Show in the sidebar")
                .font(.dm(12.5))
                .foregroundStyle(Color.dmRowText)
        }
        .toggleStyle(DMSettingsSwitchStyle())
        .controlSize(.small)
        .dmHelp("Off, the app opens only from \u{2318}K")
    }

    private var symbolPicker: some View {
        VStack(alignment: .leading, spacing: m.space.md) {
            FlowLayout(spacing: m.space.xs) {
                ForEach(AppFormCopy.symbols, id: \.self) { symbol in
                    let chosen = draft.icon == symbol
                    Image(systemName: symbol)
                        .font(.dm(13))
                        .foregroundStyle(chosen ? Color.dmInk : Color.dmMuted)
                        .frame(width: m.pt(30), height: m.pt(28))
                        .background(
                            chosen ? Color.dmSelection : Color.clear,
                            in: RoundedRectangle(cornerRadius: m.radius.row, style: .continuous))
                        .contentShape(Rectangle())
                        .onTapGesture { draft.icon = symbol }
                        .accessibilityLabel(symbol)
                        .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
                }
            }
            TextField("An SF Symbol name, such as globe", text: $draft.icon)
                .font(.dm(12, design: .monospaced))
                .dmField()
        }
    }

    /// What the rail would draw for the form as it stands.
    private var preview: RailIcon {
        let icon = effective.trimmedIconForPreview
        if !icon.isEmpty, NSImage(systemSymbolName: icon, accessibilityDescription: nil) != nil { return .symbol(icon) }
        if icon.isEmpty, isWeb, let url = draft.url, let image = AppFaviconStore.shared.images[AppFavicon.key(for: url)] {
            return .image(image)
        }
        return .initials(AppInitials.of(draft.title))
    }

    @ViewBuilder
    private var customFields: some View {
        DMDialogField(label: "What should it be?", hint: AppFormCopy.customHint) {
            TextEditor(text: $request)
                .font(.dm(13))
                .scrollContentBackground(.hidden)
                .frame(height: m.pt(110))
                .dmField()
                .focused($focus, equals: .request)
                .disabled(!operatorOn)
        }
        if !operatorOn {
            DMBanner(message: AppFormCopy.operatorOff, lineLimit: 3) { EmptyView() }
        }
    }

    private func save() {
        if kind == .custom {
            if model.askOperator(HarnessPrompt.newApp(request)) { onClose() } else { failure = AppFormCopy.operatorOff }
            return
        }
        guard let arguments else {
            failure = effective.problem(needsAddress: isWeb)?.localizedDescription
            return
        }
        saving = true
        failure = nil
        Task {
            let refusal = await model.runAppCommand(arguments)
            saving = false
            if let refusal { failure = refusal } else { onClose() }
        }
    }
}

private extension AppDraft {
    var trimmedIconForPreview: String { icon.trimmingCharacters(in: .whitespacesAndNewlines) }
}

struct AppRemoveSheet: View {
    @EnvironmentObject private var model: AppModel
    let app: AppEntry
    let onClose: () -> Void
    @State private var failure: String?
    @State private var removing = false

    static func message(for app: AppEntry) -> String {
        if app.webProfile != nil {
            return "It leaves the sidebar, and its cookies and storage are deleted: adding it again starts signed out."
        }
        return "It leaves the sidebar. Its page of Home stays, with every widget on it."
    }

    var body: some View {
        DMDialogShell(
            systemImage: "trash", tone: .danger, title: "Remove \(app.title)?", subtitle: Self.message(for: app),
            onClose: onClose
        ) {
            if let failure {
                DMBanner(message: failure, tint: Color.dmDanger, lineLimit: 4) { EmptyView() }
            }
        } footerTrailing: {
            DMButton("Cancel", variant: .ghost, action: onClose)
                .keyboardShortcut(.cancelAction)
            DMButton("Remove", variant: .danger, isLoading: removing, action: remove)
                .disabled(removing)
        }
    }

    private func remove() {
        guard let arguments = AppDraft.removeArguments(for: app) else { return onClose() }
        removing = true
        Task {
            let refusal = await model.runAppCommand(arguments)
            removing = false
            if let refusal { failure = refusal } else { onClose() }
        }
    }
}
