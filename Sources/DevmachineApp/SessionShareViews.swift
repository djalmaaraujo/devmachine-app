import SwiftUI
import AppKit
import DevmachineCore

enum Pasteboard {
    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

enum SessionShareText {
    static let guideURL = URL(string: "https://mydevmachine.sh/guides/share-a-session/")!

    static func time(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    static func day(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    static func ended(_ reason: String?) -> String {
        switch reason {
        case "expired": return "Expired"
        case "revoked": return "Stopped"
        case "session-ended": return "Session ended"
        default: return "Ended"
        }
    }

    static func help(_ record: SessionShareRecord) -> String {
        "Shared (\(record.mode.title.lowercased())) until \(time(record.expiresAt))"
    }
}

/// The mark beside a shared session's name. Orange when the guest can type.
struct SessionShareBadge: View {
    let record: SessionShareRecord
    @ObservedObject private var chat = SessionChatStore.shared

    var body: some View {
        let unread = chat.unread[record.id] ?? 0
        HStack(spacing: 2) {
            Image(systemName: unread > 0 ? "bubble.left.and.bubble.right.fill" : "person.2.fill")
                .font(.dm(9))
                .foregroundStyle(unread > 0 ? Color.dmAccent : record.mode == .write ? Color.dmWarning : Color.dmRowText)
            if unread > 0 {
                Text(verbatim: unread > 9 ? "9+" : "\(unread)")
                    .font(.dm(9, weight: .semibold))
                    .foregroundStyle(Color.dmAccent)
            }
        }
        .help(unread > 0 ? "\(unread) new chat message\(unread == 1 ? "" : "s") · " + SessionShareText.help(record) : SessionShareText.help(record))
        .accessibilityLabel(SessionShareText.help(record))
    }
}

struct ShareSessionSheet: View {
    @Environment(\.dmMetrics) private var m
    @DMFloatingLook private var floats
    let request: SessionShareRequest
    var isSharing = false
    let onCancel: () -> Void
    let onShare: (String, SessionShareMode, SessionShareDuration) -> Void
    @State private var name: String
    @State private var mode: SessionShareMode = .read
    @State private var duration: SessionShareDuration = .oneHour

    init(
        request: SessionShareRequest, isSharing: Bool = false, onCancel: @escaping () -> Void,
        onShare: @escaping (String, SessionShareMode, SessionShareDuration) -> Void
    ) {
        self.request = request
        self.isSharing = isSharing
        self.onCancel = onCancel
        self.onShare = onShare
        _name = State(initialValue: request.session)
    }

    private var note: String {
        "Whoever has the link and the password joins this session as it is, on \(request.workspace), until the time runs out."
    }

    private var typingWarning: String {
        "They can type into this session. In a shell, or by approving a tool in a coding agent, they run commands as \(request.workspace)'s account."
    }

    var body: some View {
        if floats {
            DMDialogShell(
                systemImage: "person.2", title: "Share \(request.session)", subtitle: note,
                width: DMDialogWidth.small, onClose: onCancel
            ) {
                DMDialogField(label: "Guests can") {
                    DMTabStrip(
                        tabs: [SessionShareMode.read, .write], selection: $mode,
                        title: { $0 == .read ? "Watch" : "Can type" }, fontSize: 12, grouped: true)
                        .fixedSize()
                        .demoClickTarget("sheet:share-mode")
                }
                DMDialogField(label: "Name") {
                    TextField("Who it is for", text: $name)
                        .dmField()
                        .demoClickTarget("sheet:share-name")
                }
                DMDialogField(label: "Expires in") {
                    DMDropdown(
                        label: "",
                        options: SessionShareDuration.allCases.map { .init(value: $0, title: $0.title) },
                        selection: $duration)
                        .demoClickTarget("sheet:share-for")
                }
                if mode == .write { DMDialogAlert(text: typingWarning) }
            } footerTrailing: {
                DMButton("Cancel", variant: .ghost, action: onCancel)
                DMButton("Share", systemImage: "person.2", isLoading: isSharing) { onShare(name, mode, duration) }
                    .keyboardShortcut(.defaultAction)
                    .demoClickTarget("sheet:share")
            }
        } else {
            joinedBody
        }
    }

    private var joinedBody: some View {
        VStack(alignment: .leading, spacing: m.space.lg) {
            VStack(alignment: .leading, spacing: m.space.xs) {
                Text("Share \(request.session)").font(.headline)
                Text("Whoever has the link and the password joins this session as it is, on \(request.workspace), until the time runs out.")
                    .font(.dm(11))
                    .foregroundStyle(Color.dmMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            TextField("Name", text: $name)
                .demoClickTarget("sheet:share-name")
            Picker("For", selection: $duration) {
                ForEach(SessionShareDuration.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .demoClickTarget("sheet:share-for")
            Picker("They", selection: $mode) {
                Text("Watch").tag(SessionShareMode.read)
                Text("Can type").tag(SessionShareMode.write)
            }
            .pickerStyle(.segmented)
            .demoClickTarget("sheet:share-mode")
            if mode == .write {
                Text("They can type into this session. In a shell, or by approving a tool in a coding agent, they run commands as \(request.workspace)'s account.")
                    .font(.dm(11))
                    .foregroundStyle(Color.dmWarning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                DMButton("Cancel", variant: .outline, action: onCancel)
                DMButton("Share", systemImage: "person.2", isLoading: isSharing) { onShare(name, mode, duration) }
                    .keyboardShortcut(.defaultAction)
                    .demoClickTarget("sheet:share")
            }
        }
        .padding(m.pt(20))
        .frame(width: m.pt(400))
    }
}

/// The Share sheet and what it answered, in one sheet: a second sheet opened
/// while the first is closing can be dropped by SwiftUI on macOS, and the
/// password is shown only there.
struct ShareFlowSheet: View {
    let request: SessionShareRequest
    @ObservedObject var shares: SessionShareStore
    let onClose: () -> Void
    @State private var sharing = false
    @State private var outcomeID: UUID?

    var body: some View {
        if let outcome = shares.outcome, outcome.id == outcomeID {
            ShareOutcomeSheet(
                outcome: outcome,
                onStop: { record in
                    close()
                    Task { await shares.stop(record) }
                },
                onClose: close)
        } else {
            ShareSessionSheet(
                request: request, isSharing: sharing, onCancel: onClose,
                onShare: { name, mode, duration in
                    sharing = true
                    Task {
                        await shares.start(request, name: name, mode: mode, duration: duration)
                        outcomeID = shares.outcome?.id
                        sharing = false
                    }
                })
        }
    }

    private func close() {
        shares.outcome = nil
        onClose()
    }
}

struct ShareOutcomeSheet: View {
    @Environment(\.dmMetrics) private var m
    @DMFloatingLook private var floats
    let outcome: SessionShareOutcome
    let onStop: (SessionShareRecord) -> Void
    let onClose: () -> Void

    var body: some View {
        if floats {
            floatingBody
        } else {
            joinedBody
        }
    }

    @ViewBuilder
    private var floatingBody: some View {
        switch outcome.result {
        case let .started(record, password, unpublished):
            DMDialogShell(
                systemImage: "person.2", title: "Sharing \(record.session)",
                subtitle: "\(record.mode.title) until \(SessionShareText.time(record.expiresAt)).",
                width: DMDialogWidth.small
            ) {
                if let url = record.url {
                    DMDialogField(
                        label: "Link",
                        hint: unpublished == nil && !SessionShareInfo.isLoopback(url)
                            ? "The first visit to a newly published address can take a few seconds while its certificate is issued."
                            : nil
                    ) {
                        if let unpublished {
                            DMErrorStateView(state: unpublished)
                        } else {
                            DMCommandBlock(url, wraps: true)
                                .demoClickTarget("sheet:share-link")
                        }
                    }
                }
                if let password {
                    DMDialogField(label: "Password", hint: "Send it apart from the link. It is not shown again.") {
                        DMCommandBlock(password)
                            .demoClickTarget("sheet:share-password")
                    }
                }
            } footerLeading: {
                DMButton("Stop sharing", variant: .ghostDanger) { onStop(record) }
            } footerTrailing: {
                DMButton("Done", action: onClose).keyboardShortcut(.defaultAction)
                    .demoClickTarget("sheet:done")
            }
        case let .failed(state):
            DMDialogShell(
                systemImage: "person.2", tone: .danger, title: "The share did not start",
                width: DMDialogWidth.small
            ) {
                DMErrorStateView(state: state, startsExpanded: true)
            } footerTrailing: {
                DMButton("Close", action: onClose).keyboardShortcut(.defaultAction)
            }
        }
    }

    private var joinedBody: some View {
        VStack(alignment: .leading, spacing: m.space.lg) {
            switch outcome.result {
            case let .started(record, password, unpublished):
                started(record, password: password, unpublished: unpublished)
            case let .failed(state):
                DMErrorStateView(state: state, startsExpanded: true)
                HStack {
                    Spacer()
                    DMButton("Close", action: onClose).keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(m.pt(20))
        .frame(width: m.pt(460))
    }

    @ViewBuilder
    private func started(_ record: SessionShareRecord, password: String?, unpublished: DMErrorState?) -> some View {
        VStack(alignment: .leading, spacing: m.space.xs) {
            Text("Sharing \(record.session)").font(.headline)
            Text("\(record.mode.title) until \(SessionShareText.time(record.expiresAt)).")
                .font(.dm(11))
                .foregroundStyle(Color.dmMuted)
        }
        if let url = record.url {
            DMSectionLabel(text: "Link")
            if let unpublished {
                DMErrorStateView(state: unpublished)
            } else {
                DMCommandBlock(url, wraps: true)
                    .demoClickTarget("sheet:share-link")
                if !SessionShareInfo.isLoopback(url) {
                    Text("The first visit to a newly published address can take a few seconds while its certificate is issued.")
                        .font(.dm(11))
                        .foregroundStyle(Color.dmMuted)
                }
            }
        }
        if let password {
            DMSectionLabel(text: "Password")
            DMCommandBlock(password)
                .demoClickTarget("sheet:share-password")
            Text("Send it apart from the link. It is not shown again.")
                .font(.dm(11))
                .foregroundStyle(Color.dmMuted)
        }
        HStack {
            DMButton("Stop sharing", variant: .dangerOutline) { onStop(record) }
            Spacer()
            DMButton("Done", action: onClose).keyboardShortcut(.defaultAction)
                .demoClickTarget("sheet:done")
        }
    }
}

/// Settings → Shares: every share this Mac started, live ones first.
struct SharesSettingsView: View {
    @Environment(\.dmMetrics) private var m
    @Environment(\.floatingPanels) private var floats
    @ObservedObject private var shares = SessionShareStore.shared

    static let hint = "Right-click a session in the sidebar and choose Share… to let someone watch it, "
        + "or type in it, for a while."

    var body: some View {
        if floats { floatingBody } else { plainBody }
    }

    /// On floating panels: the page's header with Clear ended, then the
    /// shares as one table on a card.
    private var floatingBody: some View {
        VStack(alignment: .leading, spacing: m.space.lg) {
            DMPageHeader(
                systemImage: SettingsSection.shares.systemImage, title: SettingsSection.shares.title,
                subtitle: SettingsSection.shares.subtitle
            ) {
                if shares.records.contains(where: { !$0.isLive(at: Date()) }) {
                    DMButton("Clear ended", variant: .outline) { shares.clearEnded() }
                }
            }
            .padding(.bottom, m.space.md)
            if shares.records.isEmpty {
                VStack(alignment: .leading, spacing: m.pt(3)) {
                    Text(verbatim: "Nothing shared yet.")
                        .font(.dm(13, weight: .medium))
                        .foregroundStyle(Color.dmInk)
                    Text(verbatim: Self.hint)
                        .font(.dm(12))
                        .foregroundStyle(Color.dmMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .dmSettingsCard()
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(ordered.enumerated()), id: \.element.id) { index, record in
                        floatingRow(record)
                            .background(
                                index.isMultiple(of: 2) ? Color.clear : Color.dmStripe,
                                in: RoundedRectangle(cornerRadius: m.radius.row, style: .continuous))
                    }
                }
                .dmSettingsTableCard()
                Text(verbatim: Self.hint)
                    .font(.dm(12))
                    .foregroundStyle(Color.dmMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .task { await shares.refresh() }
    }

    private func floatingRow(_ record: SessionShareRecord) -> some View {
        let live = record.isLive(at: Date())
        return HStack(spacing: m.pt(12)) {
            Image(systemName: "person.2")
                .font(.dm(12))
                .foregroundStyle(Color.dmMuted)
                .frame(width: m.pt(30), height: m.pt(30))
                .background(Color.dmHover, in: RoundedRectangle(cornerRadius: m.radius.control, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: m.pt(2)) {
                Text(record.name)
                    .font(.dm(13))
                    .foregroundStyle(Color.dmInk)
                    .lineLimit(1)
                Text("\(record.session) · \(record.workspace) · \(SessionShareText.day(record.createdAt))")
                    .font(.dm(11.5))
                    .foregroundStyle(Color.dmMuted)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            DMKindLabel(text: record.mode.title)
                .frame(width: m.pt(90), alignment: .leading)
            Group {
                if live {
                    DMPill(text: "Live until \(SessionShareText.time(record.expiresAt))", color: Color.dmSuccess)
                } else {
                    DMPill(text: SessionShareText.ended(record.endReason), color: Color.dmMuted)
                }
            }
            .frame(width: m.pt(150), alignment: .leading)
            HStack(spacing: m.space.xxs) {
                if live {
                    if let url = record.url { DMCopyButton(text: url, title: "Copy link") }
                    DMButton("Stop sharing", variant: .ghostDanger, size: .small,
                             isLoading: shares.busy.contains(record.id)) {
                        Task { await shares.stop(record) }
                    }
                }
            }
            .frame(width: m.pt(200), alignment: .trailing)
        }
        .padding(.horizontal, m.pt(12))
        .padding(.vertical, m.pt(6))
        .frame(minHeight: m.pt(54))
        // A share that ended reads fainter than one still open.
        .opacity(live ? 1 : 0.6)
    }

    private var plainBody: some View {
        VStack(alignment: .leading, spacing: m.space.md) {
            HStack {
                Text("Right-click a session in the sidebar and choose Share… to let someone watch it, or type in it, for a while.")
                    .font(.dm(11))
                    .foregroundStyle(Color.dmMuted)
                Spacer()
                if shares.records.contains(where: { !$0.isLive(at: Date()) }) {
                    DMButton("Clear ended", variant: .ghost, size: .small) { shares.clearEnded() }
                }
            }
            if shares.records.isEmpty {
                Text("Nothing shared yet.")
                    .font(.dm(12))
                    .foregroundStyle(Color.dmMuted)
                    .padding(.vertical, m.space.lg)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(ordered.enumerated()), id: \.element.id) { index, record in
                        DMTableRow(index: index) { row(record) }
                    }
                }
            }
        }
        .task { await shares.refresh() }
    }

    private var ordered: [SessionShareRecord] {
        let now = Date()
        return shares.records.sorted {
            let live = ($0.isLive(at: now), $1.isLive(at: now))
            if live.0 != live.1 { return live.0 }
            return $0.createdAt > $1.createdAt
        }
    }

    private func row(_ record: SessionShareRecord) -> some View {
        let live = record.isLive(at: Date())
        return HStack(spacing: m.space.md) {
            VStack(alignment: .leading, spacing: m.pt(2)) {
                Text(record.name).font(.dm(12.5)).foregroundStyle(Color.dmRowText)
                Text("\(record.session) · \(record.workspace) · \(SessionShareText.day(record.createdAt))")
                    .font(.dm(11))
                    .foregroundStyle(Color.dmMuted)
            }
            Spacer(minLength: m.space.md)
            DMPill(text: record.mode.title, color: record.mode == .write ? Color.dmWarning : Color.dmRowText)
            if live {
                DMPill(text: "Live until \(SessionShareText.time(record.expiresAt))", color: Color.dmSuccess)
                if let url = record.url { DMCopyButton(text: url, title: "Copy link") }
                DMButton("Stop", variant: .ghostDanger, size: .small, isLoading: shares.busy.contains(record.id)) {
                    Task { await shares.stop(record) }
                }
            } else {
                Text(SessionShareText.ended(record.endReason))
                    .font(.dm(11))
                    .foregroundStyle(Color.dmMuted)
            }
        }
        .padding(.horizontal, m.space.md)
        .padding(.vertical, m.space.sm)
    }
}

/// The owner's side of the chat beside a shared session: what guests wrote,
/// a field to answer, and the share's own actions.
struct SessionChatView: View {
    @Environment(\.dmMetrics) private var m
    let record: SessionShareRecord
    @ObservedObject private var chat = SessionChatStore.shared
    @ObservedObject private var shares = SessionShareStore.shared
    @State private var draft = ""

    private var messages: [SessionChatMessage] { chat.messages[record.id] ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: m.space.sm) {
                        if messages.isEmpty {
                            Text("No messages yet. Guests write here from the shared page.")
                                .font(.dm(11))
                                .foregroundStyle(Color.dmMuted)
                                .padding(.top, m.space.md)
                        }
                        ForEach(messages) { message in
                            bubble(message).id(message.id)
                        }
                    }
                    .padding(m.space.md)
                }
                .onChange(of: messages.count) {
                    if let last = messages.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                }
                .onAppear {
                    if let last = messages.last { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
            if let failure = chat.failure[record.id] {
                Text(failure)
                    .font(.dm(11))
                    .foregroundStyle(Color.dmWarning)
                    .padding(.horizontal, m.space.md)
            }
            composer
        }
        .onAppear { chat.markRead(record.id) }
        .onDisappear { if chat.visible == record.id { chat.visible = nil } }
        .onChange(of: messages.count) { chat.markRead(record.id) }
    }

    private var header: some View {
        HStack(spacing: m.space.sm) {
            SessionShareBadge(record: record)
            Text("\(record.mode.title) until \(SessionShareText.time(record.expiresAt))")
                .font(.dm(11))
                .foregroundStyle(Color.dmMuted)
            Spacer(minLength: m.space.xs)
            if let url = record.url { DMCopyButton(text: url, title: "Link") }
            DMButton("+30 min", variant: .ghost, size: .small) { Task { await shares.extend(record) } }
            DMButton("Stop", variant: .ghostDanger, size: .small, isLoading: shares.busy.contains(record.id)) {
                Task { await shares.stop(record) }
            }
        }
        .padding(.horizontal, m.space.md)
        .padding(.vertical, m.space.sm)
    }

    private func bubble(_ message: SessionChatMessage) -> some View {
        VStack(alignment: .leading, spacing: m.pt(2)) {
            Text(verbatim: "\(message.isOwner ? "You" : message.from) · \(SessionChatStore.isPending(message) ? "sending…" : SessionShareText.time(message.ts))")
                .font(.dm(10))
                .foregroundStyle(Color.dmMuted)
            Text(verbatim: message.text)
                .font(.dm(12))
                .foregroundStyle(Color.dmRowText)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, m.space.sm)
        .padding(.vertical, m.space.xs)
        .background(
            RoundedRectangle(cornerRadius: m.radius.row, style: .continuous)
                .fill(message.isOwner ? Color.dmActive : Color.dmHover))
        .frame(maxWidth: .infinity, alignment: message.isOwner ? .trailing : .leading)
    }

    private var composer: some View {
        HStack(spacing: m.space.sm) {
            TextField("Message the guests", text: $draft)
                .textFieldStyle(.plain)
                .dmField()
                .onSubmit(send)
            DMButton(icon: "paperplane.fill", label: "Send", variant: .primary, size: .small,
                     isLoading: chat.sending.contains(record.id), action: send)
        }
        .padding(m.space.md)
    }

    private func send() {
        let text = String(draft.prefix(500))
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        draft = ""
        Task {
            if await !chat.send(text, to: record), draft.isEmpty { draft = text }
        }
    }
}
