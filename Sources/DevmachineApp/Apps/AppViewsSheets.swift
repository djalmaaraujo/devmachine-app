import SwiftUI
import AppKit
import DevmachineCore

/// A form as a sheet: one step at a time, then its command, and when that
/// command started something elsewhere, the wait for it.
struct AppViewFormSheet: View {
    @ObservedObject var store: AppViewsStore
    @Environment(\.dmMetrics) private var m

    var body: some View {
        if let session = store.form {
            DMDialogShell(
                systemImage: "square.and.pencil", title: session.form.title,
                subtitle: session.steps.count > 1 ? "Step \(session.index + 1) of \(session.steps.count)" : nil,
                onClose: store.closeForm
            ) {
                switch session.phase {
                case let .waiting(message, url):
                    waiting(message, url: url)
                case .editing, .submitting:
                    step(session)
                }
                if let failure = session.failure {
                    DMBanner(message: failure, tint: Color.dmDanger, lineLimit: 4) {
                        if session.unread { DMButton("Try again", variant: .outline, size: .small, action: store.retryStep) }
                    }
                }
            } footerLeading: {
                if session.index > 0, session.phase == .editing {
                    DMButton("Back", variant: .ghost, action: store.back)
                }
            } footerTrailing: {
                DMButton("Cancel", variant: .ghost, action: store.closeForm)
                    .keyboardShortcut(.cancelAction)
                if case .waiting = session.phase {
                    EmptyView()
                } else if session.step?.pick == nil {
                    DMButton(
                        session.isLast ? session.form.submit.title : "Next",
                        variant: session.isLast && session.form.submit.isDestructive ? .danger : .primary,
                        isLoading: session.phase == .submitting, action: store.advance)
                        .keyboardShortcut(.defaultAction)
                        .disabled(session.phase != .editing || session.loadingStep || session.unread)
                }
            }
        }
    }

    @ViewBuilder
    private func step(_ session: AppViewFormSession) -> some View {
        if let title = session.step?.title {
            DMDialogGroupLabel(text: title)
        }
        if session.loadingStep {
            DMStatusView(kind: .loading("Loading\u{2026}"), fillsHeight: false)
        } else if let pick = session.step?.pick {
            AppViewPickList(store: store, pick: pick)
        } else if let note = session.step?.note {
            Text(verbatim: session.context.fill(note))
                .font(.dm(13))
                .foregroundStyle(Color.dmRowText)
                .fixedSize(horizontal: false, vertical: true)
        } else if session.steps.isEmpty {
            Text(verbatim: "Nothing to fill in. Press \(session.form.submit.title) to go on.")
                .font(.dm(13))
                .foregroundStyle(Color.dmMuted)
        } else {
            ForEach(session.visibleInputs) { input in
                AppViewInputField(store: store, input: input, error: session.state.errors[input.id])
            }
        }
    }

    private func waiting(_ message: String, url: URL?) -> some View {
        VStack(alignment: .leading, spacing: m.space.lg) {
            HStack(spacing: m.space.md) {
                ProgressView().controlSize(.small)
                Text(verbatim: message)
                    .font(.dm(13))
                    .foregroundStyle(Color.dmInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if url != nil {
                DMButton("Open the page again", systemImage: "safari", variant: .outline, size: .small) {
                    store.reopenWaitingURL()
                }
            }
            Text(verbatim: "This window closes by itself when it is done. Cancel stops waiting.")
                .font(.dm(11.5))
                .foregroundStyle(Color.dmMuted)
        }
    }
}

/// A step that chooses one item of a source.
private struct AppViewPickList: View {
    @ObservedObject var store: AppViewsStore
    let pick: AppViews.Pick
    @Environment(\.dmMetrics) private var m
    @State private var search = ""

    var body: some View {
        let state = store.state(of: AppViewsStore.pickKey(pick.source))
        VStack(alignment: .leading, spacing: m.space.md) {
            if pick.search == true {
                DMSearchField(prompt: "Search", text: $search)
                    .padding(.horizontal, m.space.md)
                    .padding(.vertical, m.pt(5))
                    .dmSurface(Color.dmSelection, radius: DMRadius.control, style: .continuous)
            }
            if !state.loaded {
                DMStatusView(kind: .loading("Loading\u{2026}"), fillsHeight: false)
            } else if let failure = state.failure, state.items.isEmpty {
                DMBanner(message: failure, tint: Color.dmDanger, lineLimit: 3) { EmptyView() }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: m.space.xs) {
                        ForEach(Array(choices(state.items).enumerated()), id: \.offset) { _, choice in
                            AppViewPickRow(title: choice.title, detail: choice.detail) { store.pick(choice.item) }
                        }
                    }
                }
                .frame(maxHeight: m.pt(280))
            }
        }
    }

    private func choices(_ items: [AppJSON]) -> [(item: AppJSON, title: String, detail: String)] {
        let words = search.lowercased().split(separator: " ")
        return items.map { item in
            let context = AppViewContext(item: item)
            return (item, context.fill(pick.title), context.fill(pick.detail ?? ""))
        }.filter { choice in
            words.allSatisfy { (choice.title + " " + choice.detail).lowercased().contains($0) }
        }
    }
}

private struct AppViewPickRow: View {
    let title: String
    let detail: String
    let action: () -> Void
    @Environment(\.dmMetrics) private var m
    @State private var hovering = false

    var body: some View {
        HStack(spacing: m.space.md) {
            VStack(alignment: .leading, spacing: m.pt(2)) {
                Text(verbatim: title).font(.dm(13, weight: .semibold)).foregroundStyle(Color.dmInk)
                if !detail.isEmpty {
                    Text(verbatim: detail).font(.dm(11.5)).foregroundStyle(Color.dmMuted).lineLimit(1)
                }
            }
            Spacer(minLength: m.space.md)
            Image(systemName: "chevron.right").font(.dm(10, weight: .semibold)).foregroundStyle(Color.dmMuted)
        }
        .padding(.horizontal, m.space.lg)
        .padding(.vertical, m.space.md)
        .background(hovering ? Color.dmHover : Color.dmStripe, in: RoundedRectangle(cornerRadius: m.radius.tile, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: action)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, action)
    }
}

/// One field of a form, with the message a command sent back under it.
private struct AppViewInputField: View {
    @ObservedObject var store: AppViewsStore
    let input: AppViews.Input
    let error: String?
    @Environment(\.dmMetrics) private var m

    private var text: Binding<String> {
        Binding(
            get: { store.form?.state.values[input.id]?.text ?? "" },
            set: { store.form?.state.values[input.id] = .string($0) })
    }

    var body: some View {
        DMDialogField(label: input.required == true ? input.title + " *" : input.title, hint: input.help) {
            control
            if let error {
                Text(verbatim: error)
                    .font(.dm(11.5, weight: .medium))
                    .foregroundStyle(Color.dmDanger)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("Problem with \(input.title): \(error)")
            }
        }
    }

    @ViewBuilder
    private var control: some View {
        switch input.type {
        case "secret":
            SecureField(input.placeholder ?? "", text: text).font(.dm(13)).dmField()
        case "textarea":
            TextEditor(text: text)
                .font(.dm(13))
                .scrollContentBackground(.hidden)
                .frame(height: m.pt(90))
                .dmField()
        case "toggle":
            Toggle(isOn: Binding(
                get: { store.form?.state.values[input.id] == .bool(true) },
                set: { store.form?.state.values[input.id] = .bool($0) })
            ) { EmptyView() }
            .toggleStyle(.switch)
            .controlSize(.small)
            .labelsHidden()
        case "select":
            Picker("", selection: text) {
                if input.required != true { Text(verbatim: "None").tag("") }
                ForEach(input.options ?? [], id: \.value) { Text(verbatim: $0.title).tag($0.value) }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()
        case "multi-select":
            FlowLayout(spacing: m.space.sm) {
                ForEach(input.options ?? [], id: \.value) { option in
                    let chosen = store.form?.state.values[input.id]?.list?.contains(.string(option.value)) ?? false
                    Text(verbatim: option.title)
                        .font(.dm(12, weight: chosen ? .semibold : .regular))
                        .foregroundStyle(chosen ? Color.dmInk : Color.dmMuted)
                        .padding(.horizontal, m.space.md)
                        .padding(.vertical, m.pt(4))
                        .background(
                            chosen ? Color.dmSelection : Color.dmStripe,
                            in: RoundedRectangle(cornerRadius: m.radius.pill, style: .continuous))
                        .contentShape(Rectangle())
                        .onTapGesture { toggle(option.value) }
                        .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
                }
            }
        default:
            TextField(input.placeholder ?? "", text: text)
                .font(.dm(13, design: input.type == "url" ? .monospaced : .default))
                .dmField()
        }
    }

    private func toggle(_ value: String) {
        var list = store.form?.state.values[input.id]?.list ?? []
        if let index = list.firstIndex(of: .string(value)) { list.remove(at: index) } else { list.append(.string(value)) }
        store.form?.state.values[input.id] = .list(list)
    }
}

/// The question an action asks before it runs.
struct AppViewConfirmSheet: View {
    @ObservedObject var store: AppViewsStore
    let pending: AppViewPending

    var body: some View {
        DMConfirmShell(
            systemImage: pending.destructive ? "exclamationmark.triangle" : "questionmark.circle",
            tone: pending.destructive ? .danger : .accent, title: pending.title, message: pending.detail
        ) {
            DMButton("Cancel", variant: .outline, fillsWidth: true) { store.pending = nil }
                .keyboardShortcut(.cancelAction)
            DMButton(pending.action.title, variant: pending.destructive ? .danger : .primary, fillsWidth: true) {
                store.confirmPending()
            }
            .keyboardShortcut(.defaultAction)
        }
    }
}

/// Output shown once: a new key, an address. It is gone when the sheet is.
struct AppViewResultSheet: View {
    let shown: AppViewResult.Shown
    let onClose: () -> Void
    @State private var copied: String?

    var body: some View {
        DMDialogShell(systemImage: "checkmark.seal", tone: .success, title: shown.title, subtitle: shown.note, onClose: onClose) {
            AppViewLines(lines: shown.fields ?? [], item: .object([:]), onCopy: { value in
                AppModel.copyToClipboard(value)
                copied = value
            })
        } footerLeading: {
            if copied != nil {
                Text(verbatim: "Copied").font(.dm(12)).foregroundStyle(Color.dmSuccess)
            }
        } footerTrailing: {
            DMButton("Done", action: onClose)
                .keyboardShortcut(.defaultAction)
        }
    }
}
