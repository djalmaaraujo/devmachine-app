import SwiftUI
import DevmachineCore

/// One open conversation: title and chips, the thread, and the composer.
struct ChatPane: View {
    let chatID: String
    @ObservedObject var store: ChatStore
    var rename: (String) -> Void = { _ in }
    var delete: (String) -> Void = { _ in }
    @Environment(\.dmMetrics) private var m
    @Environment(\.floatingPanels) private var floats
    @State private var reply = ""

    private var conversation: ChatConversation { store.conversation(chatID) }
    private var record: ChatRecord? { store.record(chatID) }
    private var harness: HarnessID { record?.harness ?? store.draftHarness }
    private var place: ChatPlace { record?.place ?? store.draftPlace }
    private static let bottom = "chat-bottom"

    /// Grows with every message, delta and failure, so the thread follows
    /// the answer as it arrives.
    private var progress: Int {
        conversation.messages.count * 1_000_000 + (conversation.messages.last?.text.count ?? 0)
            + (conversation.failure == nil ? 0 : 1)
    }

    var body: some View {
        VStack(spacing: 0) {
            if floats { floatingHeader } else { header }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        ChatThreadView(conversation: conversation) { failure in
                            AnyView(ChatErrorCard(failure: failure, chatID: chatID, harness: harness, place: place))
                        }
                        .frame(maxWidth: m.pt(floats ? 780 : 760), alignment: .leading)
                        .padding(.horizontal, m.pt(floats ? 24 : 32))
                        .padding(.top, m.pt(floats ? 28 : 24))
                        .padding(.bottom, m.pt(floats ? 40 : 24))
                        .frame(maxWidth: .infinity)
                        Color.clear.frame(height: 1).id(Self.bottom)
                    }
                }
                .onAppear { proxy.scrollTo(Self.bottom, anchor: .bottom) }
                .onChange(of: progress) { _, _ in proxy.scrollTo(Self.bottom, anchor: .bottom) }
            }
            ChatComposer(
                text: $reply, harness: harness, place: place, locked: true, streaming: conversation.isStreaming,
                mcp: store.usesMCP(chatID),
                toggleMCP: { store.setMCP(!store.usesMCP(chatID), chat: chatID) },
                send: {
                    if store.send(reply, toChat: store.current(chatID)) != nil { reply = "" }
                },
                stop: { store.stop(chatID) })
                .frame(maxWidth: m.pt(floats ? 780 : 760))
                .padding(.horizontal, m.pt(floats ? 24 : 32))
                .padding(.bottom, m.pt(floats ? 18 : 20))
                .frame(maxWidth: .infinity)
        }
        .background(Color.dmContentBg)
        .onAppear { store.warmChat(chatID) }
        .onChange(of: chatID) { _, id in store.warmChat(id) }
    }

    /// What the chips say, in one quiet line: "main · ~/chats · Claude · read only".
    static func subtitle(harness: HarnessID, place: ChatPlace, folder: String?) -> String {
        var parts = [ChatPlaceLabel.title(place)]
        if let folder, !folder.isEmpty, !place.isLocalChat { parts.append(folder) }
        parts.append(ChatHarness.title(harness))
        parts.append("read only")
        return parts.joined(separator: " · ")
    }

    /// The agent's glyph, the title over one line of facts, and a hairline
    /// under the lot.
    private var floatingHeader: some View {
        HStack(spacing: m.pt(12)) {
            ChatHarnessGlyph(harness: harness, size: 22)
            VStack(alignment: .leading, spacing: m.pt(2)) {
                Text(verbatim: record?.title ?? "")
                    .font(.dm(15, weight: .bold))
                    .foregroundStyle(Color.dmInk)
                    .lineLimit(1)
                Text(verbatim: Self.subtitle(harness: harness, place: place, folder: record?.folder))
                    .font(.dm(12))
                    .foregroundStyle(Color.dmMuted)
                    .lineLimit(1)
                    .dmHelp("Chats can read files and run read-only commands. They never edit files.")
            }
            Spacer(minLength: m.space.md)
            actionsMenu
        }
        .padding(.horizontal, m.pt(18))
        .padding(.vertical, m.pt(14))
        .overlay(alignment: .bottom) { Rectangle().fill(Color.dmDivider).frame(height: 1) }
    }

    private var actionsMenu: some View {
        Menu {
            Button("Rename…") { rename(chatID) }
            Button("Delete", role: .destructive) { delete(chatID) }
        } label: {
            Image(systemName: "ellipsis").font(.dm(13)).foregroundStyle(Color.dmMuted)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(chatID.hasPrefix(ChatStore.pendingPrefix))
        .dmHelp("Rename or delete this chat")
        .accessibilityLabel("Chat actions")
    }

    private var header: some View {
        HStack(spacing: m.pt(8)) {
            Text(verbatim: record?.title ?? "")
                .font(.dm(14, weight: .semibold))
                .foregroundStyle(Color.dmInk)
                .lineLimit(1)
            Spacer().frame(width: m.pt(6))
            ChatChip(harness: harness, title: ChatHarness.title(harness))
            ChatChip(systemImage: ChatPlaceLabel.symbol(place), title: ChatPlaceLabel.title(place))
            if let folder = record?.folder, !folder.isEmpty, !place.isLocalChat {
                ChatChip(systemImage: "folder", title: folder)
            }
            ChatChip(systemImage: "eye", title: "Read only", tint: Color.dmMuted)
                .dmHelp("Chats can read files and run read-only commands. They never edit files.")
            Spacer()
            actionsMenu
        }
        .padding(.horizontal, m.pt(20))
        .padding(.top, m.pt(12))
        .padding(.bottom, m.pt(10))
        .background(Color.dmContentBg)
    }
}

extension ChatPlace {
    var isLocalChat: Bool { self == .local }
}

/// "What can I help you with?": the first message of a new chat, with its
/// harness and workspace still open to choose.
struct NewChatView: View {
    @ObservedObject var store: ChatStore
    @Environment(\.dmMetrics) private var m
    @Environment(\.floatingPanels) private var floats

    private static let suggestions: [(title: String, text: String, symbol: String)] = [
        ("Explain a file", "Explain what this file does: ", "doc.text"),
        ("Find where something is defined", "Where is this defined: ", "magnifyingglass"),
        ("Draft a commit message", "Draft a commit message for these changes: ", "text.bubble"),
    ]

    /// What a suggestion types, as a line under its title: "Where is this defined…".
    static func preview(of text: String) -> String {
        text.trimmingCharacters(in: CharacterSet(charactersIn: ": ")) + "…"
    }

    private func composer(hero: Bool) -> some View {
        ChatComposer(
            text: $store.draft.text, placeholder: "Ask anything…", minHeight: 70, hero: hero,
            harness: store.draftHarness, place: store.draftPlace, openPicker: store.openPicker,
            togglePicker: { picker in store.openPicker = store.openPicker == picker ? nil : picker },
            pickerItems: { picker in
                ChatPickerOverlay.items(
                    picker, store: store, harness: store.draftHarness, place: store.draftPlace,
                    pickHarness: { store.draft.harness = $0 }, pickPlace: { store.draft.place = $0 })
            },
            mcp: store.usesMCP(nil),
            toggleMCP: { store.setMCP(!store.usesMCP(nil), chat: nil) },
            send: { store.sendFromPane(store.draft.text) })
    }

    var body: some View {
        Group {
            if floats { floatingPage } else { joinedPage }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if floats {
                // A faint light behind the question, gone before the panel's edges.
                EllipticalGradient(
                    colors: [Color.dmAccent.opacity(0.07), Color.dmAccent.opacity(0)],
                    center: UnitPoint(x: 0.5, y: 0.3), startRadiusFraction: 0, endRadiusFraction: 0.3)
            }
        }
        .background(Color.dmContentBg)
        .modifier(ChatPickerOverlay(
            store: store, harness: store.draftHarness, place: store.draftPlace, opensBelow: !floats,
            pickHarness: { store.draft.harness = $0 }, pickPlace: { store.draft.place = $0 }))
        .onAppear { store.prewarm(store.draftSpec) }
        .onChange(of: store.draftSpec) { _, spec in store.prewarm(spec) }
    }

    /// One centred column: the glyph on a tile, the question large, the
    /// composer, three cards that start a message, and the last chats.
    private var floatingPage: some View {
        VStack(spacing: m.pt(14)) {
            Spacer()
            VStack(spacing: m.pt(6)) {
                let tile = RoundedRectangle(cornerRadius: m.radius.card, style: .continuous)
                Image(systemName: "bubble.left.and.bubble.right")
                    .font(.dm(22))
                    .foregroundStyle(Color.dmAccent)
                    .frame(width: m.pt(56), height: m.pt(56))
                    .background(
                        LinearGradient(
                            colors: [Color.dmAccent.opacity(0.2), Color.dmAccent.opacity(0.06)],
                            startPoint: .top, endPoint: .bottom),
                        in: tile)
                    .overlay { tile.strokeBorder(Color.dmAccent.opacity(0.3), lineWidth: 1) }
                    .accessibilityHidden(true)
                Text(verbatim: "What can I help you with?")
                    .font(.dm(30, weight: .bold))
                    .foregroundStyle(Color.dmInk)
                    .padding(.top, m.pt(6))
                Text(verbatim: "Ask Claude or Codex on your workspace. Chats can read your files, never change them.")
                    .font(.dm(13))
                    .foregroundStyle(Color.dmMuted)
                    .multilineTextAlignment(.center)
            }
            .padding(.bottom, m.pt(8))
            composer(hero: true)
            if let failure = store.listFailure, failure.kind == .needsNewerCLI {
                ChatErrorCard(
                    failure: failure, chatID: "", harness: store.draftHarness, place: store.draftPlace)
            } else {
                HStack(alignment: .top, spacing: m.pt(8)) {
                    ForEach(Self.suggestions, id: \.title) { suggestion in
                        ChatSuggestionCard(
                            title: suggestion.title, text: Self.preview(of: suggestion.text), symbol: suggestion.symbol
                        ) { store.draft.text = suggestion.text }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            floatingRecent
                .padding(.top, m.pt(18))
            Spacer()
            Spacer()
        }
        .frame(maxWidth: m.pt(720))
        .padding(m.pt(40))
    }

    @ViewBuilder
    private var floatingRecent: some View {
        let chats = Array(store.visibleChats.prefix(3))
        if !chats.isEmpty {
            VStack(alignment: .leading, spacing: m.pt(4)) {
                Text(verbatim: "Recent")
                    .font(.dm(12.5, weight: .semibold))
                    .foregroundStyle(Color.dmInk)
                    .frame(height: m.pt(24))
                    .padding(.horizontal, m.pt(2))
                    .accessibilityAddTraits(.isHeader)
                ForEach(chats) { chat in
                    ChatRecentRow(chat: chat, answering: store.isAnswering(chat.id)) { store.select(chat.id) }
                }
            }
        }
    }

    private var joinedPage: some View {
        VStack(spacing: m.pt(26)) {
            Spacer()
            VStack(spacing: m.pt(8)) {
                Image(systemName: "bubble.left.and.bubble.right")
                    .font(.dm(26))
                    .foregroundStyle(Color.dmAccent)
                Text(verbatim: "What can I help you with?")
                    .font(.dm(26, weight: .semibold))
                    .foregroundStyle(Color.dmInk)
                Text(verbatim: "Ask Claude or Codex on your workspace. Chats can read your files, never change them.")
                    .font(.dm(12.5))
                    .foregroundStyle(Color.dmMuted)
            }
            composer(hero: false)
                .frame(width: m.pt(680))
            if let failure = store.listFailure, failure.kind == .needsNewerCLI {
                ChatErrorCard(
                    failure: failure, chatID: "", harness: store.draftHarness, place: store.draftPlace)
                    .frame(width: m.pt(680))
            } else {
                HStack(spacing: m.pt(8)) {
                    ForEach(Self.suggestions, id: \.title) { suggestion in
                        Button { store.draft.text = suggestion.text } label: {
                            Text(verbatim: suggestion.title)
                                .font(.dm(11.5))
                                .foregroundStyle(Color.dmRowText)
                                .padding(.horizontal, m.pt(10))
                                .padding(.vertical, m.pt(5))
                                .dmSurface(Color.dmInk.opacity(0.05), in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Starts the message for you")
                    }
                }
            }
            recent
                .frame(width: m.pt(680))
            Spacer()
            Spacer()
        }
    }

    @ViewBuilder
    private var recent: some View {
        let chats = Array(store.visibleChats.prefix(3))
        if !chats.isEmpty {
            VStack(alignment: .leading, spacing: m.pt(2)) {
                DMSectionLabel(text: "RECENT")
                    .padding(.horizontal, m.pt(10))
                    .padding(.bottom, m.pt(4))
                ForEach(chats) { chat in
                    HStack(spacing: m.pt(10)) {
                        ChatHarnessGlyph(harness: chat.harness, size: 13)
                        Text(verbatim: chat.title).font(.dm(12.5)).foregroundStyle(Color.dmRowText).lineLimit(1)
                        Spacer()
                        Text(verbatim: ChatPlaceLabel.title(chat.place)).font(.dm(11)).foregroundStyle(Color.dmMuted)
                        Group {
                            if store.isAnswering(chat.id) {
                                ChatSpinner(size: 10)
                            } else {
                                Text(verbatim: ChatGrouping.age(of: chat.updatedAt, now: Date()))
                                    .font(.dm(11)).foregroundStyle(Color.dmMuted)
                            }
                        }
                        .frame(width: m.pt(30), alignment: .trailing)
                    }
                    .padding(.horizontal, m.pt(10))
                    .padding(.vertical, m.pt(7))
                    .background(Color.dmInk.opacity(0.025), in: RoundedRectangle(cornerRadius: m.pt(DMRadius.row)))
                    .contentShape(Rectangle())
                    .onTapGesture { store.select(chat.id) }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(ChatAccessibility.rowLabel(chat, answering: store.isAnswering(chat.id)))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { store.select(chat.id) }
                }
            }
        }
    }
}

/// One way to start a message, on a card that lifts under the pointer.
private struct ChatSuggestionCard: View {
    let title: String
    let text: String
    let symbol: String
    let action: () -> Void
    @Environment(\.dmMetrics) private var m
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: m.radius.panel, style: .continuous)
        Button(action: action) {
            VStack(alignment: .leading, spacing: m.pt(4)) {
                Image(systemName: symbol)
                    .font(.dm(14))
                    .foregroundStyle(Color.dmAccent)
                    .frame(height: m.pt(16))
                    .padding(.bottom, m.pt(4))
                Text(verbatim: title)
                    .font(.dm(12.5, weight: .semibold))
                    .foregroundStyle(Color.dmInk)
                    .lineLimit(1)
                Text(verbatim: text)
                    .font(.dm(11.5))
                    .foregroundStyle(Color.dmMuted)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, m.pt(14))
            .padding(.vertical, m.pt(12))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.dmSidebarBg, in: shape)
            .overlay { shape.strokeBorder(hovering ? Color.dmAccent.opacity(0.35) : Color.dmDivider, lineWidth: 1) }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .shadow(color: Color.dmShade.opacity(hovering ? 0.5 : 0), radius: m.pt(12), y: m.pt(8))
        .offset(y: hovering && !reduceMotion ? -m.pt(2) : 0)
        .animation(.easeOut(duration: 0.18), value: hovering)
        .onHover { hovering = $0 }
        .accessibilityHint("Starts the message for you")
    }
}

/// A recent chat on the new chat page: the agent, the title, where it runs
/// and how long ago.
private struct ChatRecentRow: View {
    let chat: ChatRecord
    let answering: Bool
    let open: () -> Void
    @Environment(\.dmMetrics) private var m
    @State private var hovering = false

    var body: some View {
        HStack(spacing: m.pt(10)) {
            ChatHarnessGlyph(harness: chat.harness, size: 16)
            Text(verbatim: chat.title).font(.dm(13)).foregroundStyle(Color.dmRowText).lineLimit(1)
            Spacer(minLength: m.space.md)
            DMKindLabel(text: ChatPlaceLabel.title(chat.place))
            Group {
                if answering {
                    ChatSpinner(size: 11)
                } else {
                    Text(verbatim: ChatGrouping.age(of: chat.updatedAt, now: Date()))
                        .font(.dm(11.5)).foregroundStyle(Color.dmMuted.opacity(0.75))
                }
            }
            .frame(minWidth: m.pt(26), alignment: .trailing)
        }
        .padding(.horizontal, m.pt(8))
        .frame(height: m.pt(36))
        .background(
            hovering ? Color.dmHover : Color.clear,
            in: RoundedRectangle(cornerRadius: m.radius.control, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: open)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ChatAccessibility.rowLabel(chat, answering: answering))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open() }
    }
}
