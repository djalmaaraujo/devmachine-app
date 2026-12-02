import SwiftUI
import DevmachineCore

/// One prompt to a coding agent from Home: a new chat through `ChatStore`,
/// the path the quick panel and Chats use. The answer lives in Chats; the
/// widget says where it went and shows its start.
struct QuickPromptWidgetView: View {
    let size: CGSize
    @ObservedObject private var store = ChatStore.shared
    @EnvironmentObject private var model: AppModel
    @Environment(\.isDetachedWindow) private var detached
    @State private var text = ""
    @State private var chatKey: String?
    @State private var harness: HarnessID?
    @State private var place: ChatPlace?

    private var chatID: String? { chatKey.map(store.current) }

    private var shownHarness: HarnessID {
        harness.flatMap { store.settings.harnesses.contains($0) ? $0 : nil } ?? store.defaultHarness
    }

    private var shownPlace: ChatPlace { place ?? store.defaultPlace }

    var body: some View {
        QuickPromptContent(
            text: $text, phase: QuickPrompt.phase(of: chatID.map(store.conversation)),
            harness: ChatHarness.title(shownHarness), place: ChatPlaceLabel.title(shownPlace),
            harnesses: store.settings.harnesses.map { QuickPromptContent.Choice(id: $0.rawValue, title: ChatHarness.title($0)) },
            places: QuickPromptContent.places(workspaces: store.workspaces),
            hasChat: chatID != nil, size: size,
            onHarness: { harness = HarnessID(rawValue: $0) },
            onPlace: { place = $0 == QuickPromptContent.localID ? .local : .workspace($0) },
            onSend: send, onOpen: open)
    }

    private func send() {
        guard QuickPrompt.canSend(text, phase: QuickPrompt.phase(of: chatID.map(store.conversation))) else { return }
        guard let key = QuickPromptSender.send(text, harness: shownHarness, place: shownPlace, store: store) else { return }
        chatKey = key
        text = ""
    }

    private func open() {
        if detached { MainWindowOpener.open() }
        if let chatID { model.showChats(select: chatID) } else { model.showNewChat() }
    }
}

@MainActor
enum QuickPromptSender {
    /// A new chat that does not take the Chats selection: the person is on
    /// Home, and the widget keeps the key to follow the answer.
    static func send(_ text: String, harness: HarnessID, place: ChatPlace, store: ChatStore) -> String? {
        store.send(text, harness: harness, place: place, selects: false)
    }
}

struct QuickPromptContent: View {
    struct Choice: Identifiable, Equatable {
        let id: String
        let title: String
    }

    static let localID = "\u{0}local"
    static let title = "Quick prompt"

    static func places(workspaces: [String]) -> [Choice] {
        workspaces.map { Choice(id: $0, title: $0) } + [Choice(id: localID, title: ChatPlaceLabel.thisMac)]
    }

    @Binding var text: String
    let phase: QuickPrompt.Phase
    let harness: String
    let place: String
    var harnesses: [Choice] = []
    var places: [Choice] = []
    var hasChat = false
    let size: CGSize
    var onHarness: (String) -> Void = { _ in }
    var onPlace: (String) -> Void = { _ in }
    var onSend: () -> Void = {}
    var onOpen: () -> Void = {}
    @Environment(\.dmMetrics) private var m

    private var touch: CGFloat { max(AgentWidgetMetrics.touch, m.pt(AgentWidgetMetrics.touch)) }

    var body: some View {
        AgentWidgetCard(icon: "text.bubble", title: Self.title, onTitle: onOpen) {
            if QuickPrompt.showsControls(width: size.width / m.pt(1), height: size.height / m.pt(1)) {
                field
                controls
                answer
            } else {
                Text(verbatim: QuickPrompt.line(phase, harness: harness, place: place))
                    .font(.dm(11))
                    .foregroundStyle(Color.dmRowText)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onOpen)
            }
        }
    }

    private var field: some View {
        TextField(text: $text, prompt: Text(verbatim: "Ask \(harness)…")) { EmptyView() }
            .textFieldStyle(.plain)
            .font(.dm(13))
            .foregroundStyle(Color.dmInk)
            .padding(.horizontal, m.space.md)
            .frame(height: touch)
            .background(Color.dmInset, in: RoundedRectangle(cornerRadius: m.radius.tile, style: .continuous))
            .onSubmit(onSend)
            .accessibilityLabel(Text(verbatim: "Prompt"))
    }

    private var controls: some View {
        HStack(spacing: m.space.sm) {
            picker(harness, symbol: "sparkles", choices: harnesses, pick: onHarness)
            picker(place, symbol: "server.rack", choices: places, pick: onPlace)
            Button(action: onSend) {
                Label {
                    Text(verbatim: "Send")
                } icon: {
                    Image(systemName: "paperplane.fill")
                }
                .font(.dm(12, weight: .semibold))
                .foregroundStyle(Color.dmOnAccent)
                .padding(.horizontal, m.space.md)
                .frame(height: touch)
                .background(Color.dmAccent, in: RoundedRectangle(cornerRadius: m.radius.tile, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!QuickPrompt.canSend(text, phase: phase))
            .opacity(QuickPrompt.canSend(text, phase: phase) ? 1 : 0.5)
        }
    }

    private func picker(_ current: String, symbol: String, choices: [Choice], pick: @escaping (String) -> Void) -> some View {
        Menu {
            ForEach(choices) { choice in
                Button { pick(choice.id) } label: { Text(verbatim: choice.title) }
            }
        } label: {
            HStack(spacing: m.space.xs) {
                Image(systemName: symbol).font(.dm(11))
                Text(verbatim: current)
                    .font(.dm(12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").font(.dm(9))
            }
            .foregroundStyle(Color.dmInk)
            .padding(.horizontal, m.space.sm)
            .frame(maxWidth: .infinity)
            .frame(height: touch)
            .background(Color.dmActive, in: RoundedRectangle(cornerRadius: m.radius.tile, style: .continuous))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .disabled(choices.count < 2)
    }

    /// Where the answer went, and its start when the frame has room. A
    /// press opens that chat.
    private var answer: some View {
        VStack(alignment: .leading, spacing: m.space.xs) {
            Text(verbatim: QuickPrompt.line(phase, harness: harness, place: place))
                .font(.dm(11, weight: hasChat ? .medium : .regular))
                .foregroundStyle(lineColor)
                .lineLimit(1)
            let lines = QuickPrompt.excerptLines(height: size.height / m.pt(1))
            if lines > 0, let excerpt = QuickPrompt.excerpt(phase) {
                Text(verbatim: excerpt)
                    .font(.dm(12))
                    .foregroundStyle(Color.dmRowText)
                    .lineLimit(lines)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
        .onTapGesture { if hasChat { onOpen() } }
    }

    private var lineColor: Color {
        if case .failed = phase { return Color.dmDanger }
        return hasChat ? Color.dmRowText : Color.dmMuted
    }
}
