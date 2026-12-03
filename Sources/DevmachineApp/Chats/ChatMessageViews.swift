import SwiftUI
import AppKit
import MarkdownUI
import HighlightSwift
import DevmachineCore

struct ChatUserBubble: View {
    let text: String
    var fontSize: CGFloat = 13.5
    var leadingSpace: CGFloat = 120
    @Environment(\.dmMetrics) private var m
    @Environment(\.floatingPanels) private var floats

    var body: some View {
        HStack {
            Spacer(minLength: m.pt(leadingSpace))
            if floats {
                // No edge, and the corner by the speaker is the tight one.
                let radius = fontSize > 12.5 ? m.radius.card : m.radius.toast
                Text(verbatim: text)
                    .font(.dm(fontSize))
                    .foregroundStyle(Color.dmInk)
                    .textSelection(.enabled)
                    .padding(.horizontal, m.pt(fontSize > 12.5 ? 14 : 10))
                    .padding(.vertical, m.pt(fontSize > 12.5 ? 10 : 6))
                    .background(
                        Color.dmInk.opacity(0.07),
                        in: UnevenRoundedRectangle(
                            topLeadingRadius: radius, bottomLeadingRadius: radius, bottomTrailingRadius: m.pt(4),
                            topTrailingRadius: radius, style: .continuous))
            } else {
                Text(verbatim: text)
                    .font(.dm(fontSize))
                    .foregroundStyle(Color.dmInk.opacity(0.95))
                    .textSelection(.enabled)
                    .padding(.horizontal, m.pt(fontSize > 12.5 ? 14 : 10))
                    .padding(.vertical, m.pt(fontSize > 12.5 ? 10 : 6))
                    .dmSurface(Color.dmInk.opacity(0.08), radius: fontSize > 12.5 ? DMRadius.card : DMRadius.toast,
                               style: .continuous)
            }
        }
    }
}

struct ChatToolLine: View {
    let tool: ChatTool
    @Environment(\.dmMetrics) private var m
    @Environment(\.floatingPanels) private var floats

    private var symbol: String {
        switch tool.name.lowercased() {
        case "read", "view": return "doc.text"
        case "grep", "glob", "search", "websearch": return "magnifyingglass"
        case "bash", "command", "shell", "exec": return "terminal"
        case "webfetch", "fetch": return "globe"
        default: return "wrench.and.screwdriver"
        }
    }

    var body: some View {
        if floats { chip } else { line }
    }

    /// A chip: what the tool is in the text colour, what it was given after it.
    private var chip: some View {
        HStack(spacing: m.pt(6)) {
            Image(systemName: symbol).font(.dm(11.5))
            if tool.name.isEmpty {
                Text(verbatim: tool.line).lineLimit(1).truncationMode(.middle)
            } else {
                Text(verbatim: tool.name).fontWeight(.medium).foregroundStyle(Color.dmRowText)
                if !tool.summary.isEmpty {
                    Text(verbatim: tool.summary).lineLimit(1).truncationMode(.middle)
                }
            }
        }
        .font(.dm(12))
        .foregroundStyle(Color.dmMuted)
        .padding(.horizontal, m.pt(10))
        .frame(height: m.pt(26))
        .background(Color.dmInk.opacity(0.04), in: RoundedRectangle(cornerRadius: m.radius.control, style: .continuous))
        .dmHelp(tool.line)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tool.line)
    }

    private var line: some View {
        HStack(spacing: m.pt(7)) {
            Image(systemName: symbol).font(.dm(10.5))
            Text(verbatim: tool.line).font(.dm(11.5, design: .monospaced)).lineLimit(1).truncationMode(.middle)
            Image(systemName: "chevron.right").font(.dm(8, weight: .semibold))
        }
        .foregroundStyle(Color.dmMuted)
        .padding(.horizontal, m.pt(9))
        .padding(.vertical, m.pt(5))
        .background(Color.dmInk.opacity(0.035), in: RoundedRectangle(cornerRadius: m.pt(DMRadius.row)))
        .dmHelp(tool.line)
    }
}

/// A tool the harness refused: chats run one message at a time, so
/// nobody is there to approve it.
struct ChatDeniedLine: View {
    let tool: ChatTool
    @Environment(\.dmMetrics) private var m
    @Environment(\.floatingPanels) private var floats

    static func text(_ tool: ChatTool) -> String {
        "Blocked: \(tool.name.isEmpty ? "a tool" : tool.name) needs approval"
    }

    var body: some View {
        HStack(spacing: m.pt(floats ? 6 : 7)) {
            Image(systemName: "lock.fill").font(.dm(floats ? 11 : 10))
            Text(verbatim: Self.text(tool)).font(floats ? .dm(12) : .dm(11.5, design: .monospaced)).lineLimit(1)
        }
        .foregroundStyle(Color.dmWarning.opacity(floats ? 1 : 0.85))
        .padding(.horizontal, m.pt(floats ? 10 : 9))
        .padding(.vertical, floats ? 0 : m.pt(5))
        .frame(height: floats ? m.pt(26) : nil)
        .background(
            Color.dmWarning.opacity(floats ? 0.1 : 0.08),
            in: RoundedRectangle(cornerRadius: floats ? m.radius.control : m.pt(DMRadius.row)))
        .dmHelp(tool.summary.isEmpty ? Self.text(tool) : "\(tool.name) \(tool.summary)")
    }
}

/// An answer: its tool lines, then the text as markdown. While it streams
/// a cursor follows the last word.
struct ChatAnswerView: View {
    let message: ChatMessage
    var streaming = false
    var fontSize: CGFloat = 13.5
    /// What the CLI is doing before the answer starts, beside the cursor.
    var status: String?
    /// The main chat's reading column, where lines get more room.
    var relaxed = false
    @Environment(\.dmMetrics) private var m
    @Environment(\.floatingPanels) private var floats

    static let cursorURL = "chat-cursor:end"

    var body: some View {
        VStack(alignment: .leading, spacing: m.pt(12)) {
            if !message.tools.isEmpty || !message.denied.isEmpty {
                if floats {
                    // Chips side by side, on as many lines as they take.
                    FlowLayout(spacing: DMSpace.sm, rowSpacing: DMSpace.sm) { toolLines }
                } else {
                    VStack(alignment: .leading, spacing: m.pt(8)) { toolLines }
                }
            }
            if streaming, !DemoMode.isActive {
                TimelineView(.periodic(from: .now, by: Self.blink)) { context in
                    answer(cursor: ChatCursor.isOn(at: context.date, period: Self.blink))
                }
            } else if !message.text.isEmpty || streaming {
                answer(cursor: streaming ? true : nil)
            }
        }
        .onAppear { announce(shownStatus) }
        .onChange(of: shownStatus) { _, status in announce(status) }
    }

    @ViewBuilder
    private var toolLines: some View {
        ForEach(Array(message.tools.enumerated()), id: \.offset) { _, tool in
            ChatToolLine(tool: tool)
        }
        ForEach(Array(message.denied.enumerated()), id: \.offset) { _, tool in
            ChatDeniedLine(tool: tool)
        }
    }

    private var shownStatus: String? { streaming ? status : nil }

    @ViewBuilder
    private func answer(cursor: Bool?) -> some View {
        if let status = shownStatus, message.text.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: m.pt(6)) {
                Text(verbatim: cursor == true ? "▍" : "\u{2007}")
                    .font(.dm(fontSize))
                    .foregroundStyle(ChatMarkdown.link)
                    .accessibilityHidden(true)
                statusText(status)
            }
        } else {
            text(cursor: cursor)
            if let status = shownStatus { statusText(status) }
        }
    }

    private func statusText(_ status: String) -> some View {
        Text(verbatim: status)
            .font(.dm(fontSize - 2))
            .foregroundStyle(Color.dmMuted)
            .demoClickTarget("chat:status")
    }

    /// Each new status is read out once, behind anything more urgent; the
    /// answer's own tokens are not.
    private func announce(_ status: String?) {
        guard let status, !DemoMode.isActive else { return }
        var announcement = AttributedString(status)
        announcement.accessibilitySpeechAnnouncementPriority = .low
        AccessibilityNotification.Announcement(announcement).post()
    }

    static let blink: TimeInterval = 0.55

    private func text(cursor: Bool?) -> some View {
        Markdown(ChatCursor.markdown(message.text, cursor: cursor, url: Self.cursorURL))
            .markdownTheme(ChatMarkdown.theme(fontSize: fontSize, relaxed: relaxed && floats))
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.openURL, OpenURLAction { url in
                url.absoluteString == Self.cursorURL ? .handled : .systemAction
            })
    }
}

/// The bar after the last word while an answer is coming. It blinks; off,
/// a figure space of about its width keeps the line from moving.
enum ChatCursor {
    static func isOn(at date: Date, period: TimeInterval) -> Bool {
        Int(date.timeIntervalSinceReferenceDate / period) % 2 == 0
    }

    /// `cursor` nil: no cursor at all (the answer ended).
    static func markdown(_ text: String, cursor: Bool?, url: String) -> String {
        guard let cursor else { return text }
        let glyph = cursor ? "▍" : "\u{2007}"
        return text + " [\(glyph)](\(url))"
    }
}

@MainActor
enum ChatMarkdown {
    static var inlineCode: Color { Color.dmCode }
    static var link: Color { Color.dmLink }

    /// `relaxed` opens the lines up for the main chat with floating panels.
    static func theme(fontSize: CGFloat, relaxed: Bool = false) -> Theme {
        Theme.basic
            .text {
                ForegroundColor(relaxed ? Color.dmRowText : Color.dmInk.opacity(0.88))
                FontSize(DMFont.size(fontSize))
            }
            .code {
                FontFamilyVariant(.monospaced)
                FontSize(.em(0.93))
                ForegroundColor(inlineCode)
            }
            .link {
                ForegroundColor(link)
            }
            .strong {
                FontWeight(.semibold)
                ForegroundColor(Color.dmInk)
            }
            .paragraph { configuration in
                configuration.label
                    .fixedSize(horizontal: false, vertical: true)
                    .relativeLineSpacing(.em(relaxed ? 0.4 : 0.2))
                    .markdownMargin(top: .zero, bottom: .em(0.8))
            }
            .listItem { configuration in
                configuration.label.markdownMargin(top: .em(0.25))
            }
            .codeBlock { configuration in
                ChatCodeBlock(language: configuration.language ?? "", code: configuration.content)
                    .markdownMargin(top: .zero, bottom: .em(0.8))
            }
    }
}

struct ChatCodeBlock: View {
    let language: String
    let code: String
    @Environment(\.dmMetrics) private var m
    @Environment(\.floatingPanels) private var floats
    @State private var copied = false

    private var trimmedCode: String { code.hasSuffix("\n") ? String(code.dropLast()) : code }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(verbatim: language.isEmpty ? "text" : language)
                    .font(.dm(10.5, design: .monospaced)).foregroundStyle(Color.dmMuted)
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(trimmedCode, forType: .string)
                    copied = true
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        copied = false
                    }
                } label: {
                    HStack(spacing: m.pt(4)) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc").font(.dm(10))
                        Text(verbatim: copied ? "Copied" : "Copy").font(.dm(10.5))
                    }
                    .foregroundStyle(Color.dmMuted)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Copy code")
                .demoClickTarget("chat:copy")
            }
            .padding(.horizontal, m.pt(floats ? 14 : 12))
            .padding(.top, m.pt(floats ? 10 : 6))
            .padding(.bottom, m.pt(floats ? 0 : 6))
            .background(Color.dmInk.opacity(floats ? 0 : 0.03))
            ScrollView(.horizontal, showsIndicators: false) {
                CodeText(trimmedCode)
                    .highlightLanguage(HighlightLanguage(rawValue: language.lowercased()) ?? .plaintext)
                    .codeTextColors(SyntaxColors.codeText)
                    .font(.dm(floats ? 12.5 : 12, design: .monospaced))
                    .lineSpacing(m.pt(floats ? 5 : 3))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, m.pt(floats ? 14 : 12))
                    .padding(.top, m.pt(floats ? 6 : 12))
                    .padding(.bottom, m.pt(12))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color.dmInset, in: RoundedRectangle(cornerRadius: floats ? m.radius.toast : m.pt(DMRadius.tile)))
        .overlay(
            RoundedRectangle(cornerRadius: floats ? m.radius.toast : m.pt(DMRadius.tile))
                .stroke(floats ? Color.dmDivider : Color.dmStroke, lineWidth: floats ? 1 : 0.5))
    }
}

/// Every message of a conversation, then the failure card or the stopped
/// note of its last turn.
struct ChatThreadView: View {
    let conversation: ChatConversation
    var fontSize: CGFloat = 13.5
    var compact = false
    var errorCard: (ChatFailure) -> AnyView = { _ in AnyView(EmptyView()) }
    @Environment(\.dmMetrics) private var m
    @Environment(\.floatingPanels) private var floats

    /// The main chat reads a little larger with floating panels; a thread
    /// in a widget or a panel keeps the size it was given.
    private var size: CGFloat { floats && !compact && fontSize == 13.5 ? 14 : fontSize }

    var body: some View {
        VStack(alignment: .leading, spacing: m.pt(compact ? 10 : 22)) {
            ForEach(Array(conversation.messages.enumerated()), id: \.offset) { index, message in
                switch message.role {
                case .user:
                    ChatUserBubble(text: message.text, fontSize: size, leadingSpace: compact ? 30 : 120)
                case .assistant:
                    ChatAnswerView(
                        message: message,
                        streaming: conversation.isStreaming && index == conversation.messages.count - 1,
                        fontSize: size, status: conversation.status, relaxed: !compact)
                }
            }
            if conversation.isStreaming, conversation.messages.last?.role == .user {
                ChatAnswerView(
                    message: ChatMessage(role: .assistant, text: ""), streaming: true, fontSize: size,
                    status: conversation.status, relaxed: !compact)
            }
            if let failure = conversation.failure {
                errorCard(failure)
            } else if conversation.wasStopped {
                if floats, !compact {
                    Text(verbatim: "Stopped.").font(.dm(size)).italic().foregroundStyle(Color.dmMuted)
                } else {
                    HStack(spacing: m.pt(5)) {
                        Image(systemName: "stop.circle").font(.dm(10.5))
                        Text(verbatim: "Stopped").font(.dm(11))
                    }
                    .foregroundStyle(Color.dmMuted)
                }
            }
        }
    }
}
