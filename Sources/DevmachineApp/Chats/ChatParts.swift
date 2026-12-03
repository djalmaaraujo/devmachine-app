import SwiftUI
import DevmachineCore

struct ChatHarnessGlyph: View {
    let harness: HarnessID
    var size: CGFloat = 14
    @Environment(\.dmMetrics) private var m

    var body: some View {
        if let icon = HarnessIconLibrary.bundled.icon(for: harness, style: .color) {
            Image(nsImage: icon.image)
                .resizable()
                .renderingMode(icon.isTemplate ? .template : .original)
                .scaledToFit()
                .foregroundStyle(Color.dmRowText)
                .frame(width: m.pt(size), height: m.pt(size))
        } else {
            Image(systemName: "sparkle")
                .font(.dm(size * 0.8))
                .foregroundStyle(Color.dmMuted)
                .frame(width: m.pt(size), height: m.pt(size))
        }
    }
}

/// A small labelled pill: the header's facts and the composer's pickers.
struct ChatChip: View {
    var harness: HarnessID?
    var systemImage: String?
    let title: String
    var menu = false
    var tint: Color = .dmRowText
    var open = false
    var height: CGFloat = 24
    var fontSize: CGFloat = 11.5
    /// With floating panels, a dot in this colour stands in for the glyph.
    var dot: Color?
    @Environment(\.dmMetrics) private var m
    @Environment(\.floatingPanels) private var floats

    var body: some View {
        if floats { floating } else { joined }
    }

    /// One flat fill and no edge, a little taller.
    private var floating: some View {
        let size = max(fontSize, 12)
        return HStack(spacing: m.pt(6)) {
            if let harness { ChatHarnessGlyph(harness: harness, size: size + 3) }
            if let dot {
                Circle().fill(dot).frame(width: m.pt(6), height: m.pt(6))
            } else if let systemImage {
                Image(systemName: systemImage).font(.dm(size - 1)).foregroundStyle(Color.dmMuted)
            }
            Text(verbatim: title).font(.dm(size, weight: .medium)).foregroundStyle(tint).lineLimit(1)
            if menu {
                Image(systemName: "chevron.down").font(.dm(size - 4, weight: .bold)).foregroundStyle(Color.dmMuted)
            }
        }
        .padding(.leading, m.pt(menu ? 10 : 9))
        .padding(.trailing, m.pt(menu ? 8 : 9))
        .frame(height: m.pt(max(height, 26)))
        .background(
            open && menu ? Color.dmInk.opacity(0.16) : Color.dmActive,
            in: RoundedRectangle(cornerRadius: m.radius.control, style: .continuous))
    }

    private var joined: some View {
        HStack(spacing: m.pt(5)) {
            if let harness { ChatHarnessGlyph(harness: harness, size: fontSize + 0.5) }
            if let systemImage {
                Image(systemName: systemImage).font(.dm(fontSize - 1.5)).foregroundStyle(Color.dmMuted)
            }
            Text(verbatim: title).font(.dm(fontSize, weight: .medium)).foregroundStyle(tint).lineLimit(1)
            if menu {
                Image(systemName: "chevron.down").font(.dm(fontSize - 3.5, weight: .bold)).foregroundStyle(Color.dmMuted)
            }
        }
        .padding(.horizontal, m.pt(8))
        .frame(height: m.pt(height))
        .dmSurface(open ? Color.dmInk.opacity(0.14) : Color.dmInk.opacity(0.06), radius: DMRadius.row,
                   stroke: open ? Color.dmAccent.opacity(0.7) : .dmStroke)
    }
}

/// MCP servers, hooks and plugins for this chat: off by default, since they
/// are most of a harness's start-up.
struct ChatMCPChip: View {
    let isOn: Bool
    var height: CGFloat = 24
    var fontSize: CGFloat = 11.5
    let toggle: () -> Void
    @Environment(\.floatingPanels) private var floats

    var body: some View {
        Button(action: toggle) {
            if floats {
                ChatChip(
                    title: isOn ? "MCP on" : "MCP off", tint: isOn ? Color.dmInk : .dmMuted, height: height,
                    fontSize: fontSize, dot: isOn ? Color.dmSuccess : Color.dmMuted.opacity(0.6))
            } else {
                ChatChip(
                    systemImage: "puzzlepiece.extension", title: isOn ? "MCP on" : "MCP off",
                    tint: isOn ? Color.dmAccent : .dmMuted, open: isOn, height: height, fontSize: fontSize)
            }
        }
        .buttonStyle(.plain)
        .dmHelp("Load this workspace's MCP servers (slower start)")
        .accessibilityLabel("MCP servers")
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
        .accessibilityHint("Turns the workspace's MCP servers on or off for this chat; on starts slower")
        .demoClickTarget("chat:mcp")
    }
}

struct ChatReadOnlyLabel: View {
    var fontSize: CGFloat = 10.5
    @Environment(\.dmMetrics) private var m
    @Environment(\.floatingPanels) private var floats

    var body: some View {
        HStack(spacing: m.pt(floats ? 5 : 4)) {
            Image(systemName: "eye").font(.dm(floats ? 12 : fontSize - 1))
            Text(verbatim: "Read only").font(.dm(floats ? 12 : fontSize))
        }
        .foregroundStyle(Color.dmMuted)
        .dmHelp("Chats can read files and run read-only commands. They never edit files.")
    }
}

struct ChatSpinner: View {
    var size: CGFloat = 10
    @Environment(\.dmMetrics) private var m
    @State private var turning = false

    var body: some View {
        ZStack {
            Circle().stroke(Color.dmInk.opacity(0.12), lineWidth: m.pt(1.6))
            Circle().trim(from: 0, to: 0.3)
                .stroke(Color.dmAccent, style: StrokeStyle(lineWidth: m.pt(1.6), lineCap: .round))
                .rotationEffect(.degrees(turning ? 330 : -30))
        }
        .frame(width: m.pt(size), height: m.pt(size))
        .onAppear {
            guard !DemoMode.isActive else { return }
            withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) { turning = true }
        }
        .accessibilityLabel("Answering")
    }
}

struct ChatSendButton: View {
    var size: CGFloat = 26
    var enabled = true
    var stops = false
    var tint: Color = Color.dmAccent
    let action: () -> Void
    @Environment(\.dmMetrics) private var m
    @Environment(\.floatingPanels) private var floats

    var body: some View {
        Button(action: action) {
            if floats {
                // A rounded square that grows a little once there is something to send.
                let shape = RoundedRectangle(cornerRadius: m.pt(size * 0.29), style: .continuous)
                Image(systemName: stops ? "stop.fill" : "arrow.up")
                    .font(.dm(size * (stops ? 0.38 : 0.5), weight: .bold))
                    .foregroundStyle(stops ? Color.dmInk : (enabled ? Color.dmOnAccent : Color.dmMuted.opacity(0.7)))
                    .frame(width: m.pt(size), height: m.pt(size))
                    .background(stops ? Color.dmInk.opacity(0.14) : (enabled ? tint : Color.dmActive), in: shape)
                    .contentShape(shape)
                    .scaleEffect(enabled && !stops ? 1.06 : 1)
                    .animation(.spring(response: 0.3, dampingFraction: 0.7), value: enabled)
            } else {
                Image(systemName: stops ? "stop.fill" : "arrow.up")
                    .font(.dm(size * (stops ? 0.38 : 0.48), weight: .bold))
                    .foregroundStyle(stops ? Color.dmInk : (enabled ? Color.dmOnAccent : Color.dmInk.opacity(0.5)))
                    .frame(width: m.pt(size), height: m.pt(size))
                    .background(stops ? Color.dmInk.opacity(0.14) : (enabled ? tint : Color.dmInk.opacity(0.1)), in: Circle())
                    .contentShape(Circle())
            }
        }
        .buttonStyle(.plain)
        .disabled(!enabled && !stops)
        .accessibilityLabel(stops ? "Stop" : "Send")
    }
}

struct ChatMenuItem: Identifiable {
    enum Kind { case item, separator, header }
    var id: String
    var kind: Kind = .item
    var title = ""
    var detail: String?
    var harness: HarnessID?
    var systemImage: String?
    var checked = false
    var disabled = false
    var shortcut: String?
    /// One of a set where one is picked (drawn with a checkmark); false for
    /// a plain command such as "New workspace…".
    var choice = true
    var action: (() -> Void)?

    /// What VoiceOver reads for the row.
    var accessibilityTitle: String {
        [title, detail].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    static func separator(_ id: String) -> ChatMenuItem { ChatMenuItem(id: id, kind: .separator) }
    static func header(_ title: String) -> ChatMenuItem { ChatMenuItem(id: "header-" + title, kind: .header, title: title) }
}

/// A menu drawn in the view: only the demo walk uses it, because a frame
/// captured from the window never shows a native menu. Real use opens the
/// same items as a native menu (`ChatDropdown`).
struct ChatMenuCard: View {
    let items: [ChatMenuItem]
    var width: CGFloat = 240
    var highlighted: String?
    @Environment(\.dmMetrics) private var m
    @Environment(\.floatingPanels) private var floats
    @State private var hovered: String?

    var body: some View {
        if floats { floating } else { joined }
    }

    /// Taller rows, the check at the end in the accent colour, and a quiet
    /// fill under the pointer.
    private var floating: some View {
        let shape = RoundedRectangle(cornerRadius: m.radius.toast, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(items) { item in
                switch item.kind {
                case .separator:
                    Rectangle().fill(Color.dmDivider).frame(height: 1)
                        .padding(.vertical, m.pt(4)).padding(.horizontal, m.pt(6))
                case .header:
                    DMSectionLabel(text: item.title.uppercased())
                        .padding(.horizontal, m.pt(9)).padding(.top, m.pt(6)).padding(.bottom, m.pt(2))
                case .item:
                    floatingRow(item)
                }
            }
        }
        .padding(m.pt(5))
        .frame(width: m.pt(width))
        .background(Color.dmRaised, in: shape)
        .overlay(shape.strokeBorder(Color.dmStroke, lineWidth: 1))
        .shadow(color: Color.dmShade.opacity(0.6), radius: m.pt(20), y: m.pt(12))
    }

    private func floatingRow(_ item: ChatMenuItem) -> some View {
        let pointer = hovered ?? (DemoMode.isActive ? highlighted : nil)
        let lit = !item.disabled && pointer == item.id
        return HStack(spacing: m.pt(9)) {
            Group {
                if let harness = item.harness {
                    ChatHarnessGlyph(harness: harness, size: 16)
                } else if let systemImage = item.systemImage {
                    Image(systemName: systemImage).font(.dm(12)).foregroundStyle(Color.dmMuted)
                }
            }
            .frame(width: m.pt(18))
            Text(verbatim: item.title).font(.dm(12.5)).lineLimit(1)
            Spacer(minLength: m.pt(8))
            if let detail = item.detail {
                Text(verbatim: detail).font(.dm(11)).foregroundStyle(Color.dmMuted).lineLimit(1)
            }
            if let shortcut = item.shortcut {
                Text(verbatim: shortcut).font(.dm(11)).foregroundStyle(Color.dmMuted)
            }
            if item.checked {
                Image(systemName: "checkmark").font(.dm(11, weight: .bold)).foregroundStyle(Color.dmAccent)
            }
        }
        .foregroundStyle(item.disabled ? Color.dmMuted : Color.dmInk)
        .padding(.horizontal, m.pt(9))
        .frame(height: m.pt(34))
        .background(
            lit ? Color.dmActive : Color.clear, in: RoundedRectangle(cornerRadius: m.radius.control, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovered = $0 ? item.id : (hovered == item.id ? nil : hovered) }
        .onTapGesture { if !item.disabled { item.action?() } }
        .demoClickTarget("menu:" + item.id)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.accessibilityTitle)
        .accessibilityAddTraits(item.checked ? [.isButton, .isSelected] : .isButton)
    }

    private var joined: some View {
        VStack(alignment: .leading, spacing: m.pt(1)) {
            ForEach(items) { item in
                switch item.kind {
                case .separator:
                    Rectangle().fill(Color.dmDivider).frame(height: 1)
                        .padding(.vertical, m.pt(4)).padding(.horizontal, m.pt(6))
                case .header:
                    DMSectionLabel(text: item.title.uppercased())
                        .padding(.horizontal, m.pt(10)).padding(.top, m.pt(6)).padding(.bottom, m.pt(2))
                case .item:
                    row(item)
                }
            }
        }
        .padding(m.pt(5))
        .frame(width: m.pt(width))
        .background(Color.dmRaised, in: RoundedRectangle(cornerRadius: m.pt(DMRadius.tile)))
        .overlay(RoundedRectangle(cornerRadius: m.pt(DMRadius.tile)).stroke(Color.dmStroke, lineWidth: 0.5))
        .shadow(color: Color.dmShade.opacity(0.5), radius: m.pt(18), y: m.pt(8))
    }

    private func row(_ item: ChatMenuItem) -> some View {
        let pointer = hovered ?? (DemoMode.isActive ? highlighted : nil)
        let lit = !item.disabled && pointer == item.id
        return HStack(spacing: m.pt(8)) {
            Image(systemName: "checkmark")
                .font(.dm(10, weight: .bold))
                .opacity(item.checked ? 1 : 0)
                .frame(width: m.pt(12))
            if let harness = item.harness { ChatHarnessGlyph(harness: harness, size: 14) }
            if let systemImage = item.systemImage {
                Image(systemName: systemImage).font(.dm(11)).foregroundStyle(lit ? Color.dmOnAccent : Color.dmMuted)
                    .frame(width: m.pt(14))
            }
            Text(verbatim: item.title).font(.dm(12.5)).lineLimit(1)
            if let detail = item.detail {
                Text(verbatim: detail).font(.dm(11))
                    .foregroundStyle(lit ? Color.dmOnAccent.opacity(0.75) : Color.dmMuted).lineLimit(1)
            }
            Spacer(minLength: m.pt(8))
            if let shortcut = item.shortcut {
                Text(verbatim: shortcut).font(.dm(11)).foregroundStyle(Color.dmMuted)
            }
        }
        .foregroundStyle(item.disabled ? Color.dmMuted.opacity(0.7) : (lit ? Color.dmOnAccent : Color.dmInk.opacity(0.92)))
        .padding(.horizontal, m.pt(6))
        .frame(height: m.pt(26))
        .background(RoundedRectangle(cornerRadius: m.pt(DMRadius.row)).fill(lit ? Color.dmAccent.opacity(0.85) : .clear))
        .contentShape(Rectangle())
        .onHover { hovered = $0 ? item.id : (hovered == item.id ? nil : hovered) }
        .onTapGesture { if !item.disabled { item.action?() } }
        .demoClickTarget("menu:" + item.id)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.accessibilityTitle)
        .accessibilityAddTraits(item.checked ? [.isButton, .isSelected] : .isButton)
    }
}

/// A chip or title that opens a menu. In real use it is a native menu, so
/// the keyboard (Full Keyboard Access, arrows, type-select) and VoiceOver
/// work as in any Mac menu; in demo mode it toggles the drawn `ChatMenuCard`.
struct ChatDropdown<Trigger: View>: View {
    let items: [ChatMenuItem]
    let accessibilityLabel: String
    let accessibilityValue: String
    var accessibilityHint = ""
    var help = ""
    let toggleDrawn: () -> Void
    @ViewBuilder let trigger: () -> Trigger

    var body: some View {
        Group {
            if DemoMode.isActive {
                Button(action: toggleDrawn, label: trigger)
                    .buttonStyle(.plain)
            } else {
                Menu {
                    ChatNativeMenuContent(items: items)
                } label: {
                    trigger()
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
            }
        }
        .dmHelp(help.isEmpty ? accessibilityLabel : help)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(accessibilityValue)
        .accessibilityHint(accessibilityHint)
    }
}

/// `ChatMenuItem`s as native menu items: a choice is a toggle (the system
/// checkmark), a header is a disabled line.
struct ChatNativeMenuContent: View {
    let items: [ChatMenuItem]

    var body: some View {
        ForEach(items) { item in
            switch item.kind {
            case .separator:
                Divider()
            case .header:
                Text(verbatim: item.title.prefix(1) + item.title.dropFirst().lowercased())
            case .item:
                if item.disabled {
                    Text(verbatim: item.title)
                } else if item.choice {
                    Toggle(isOn: Binding(get: { item.checked }, set: { _ in item.action?() })) { label(item) }
                        .modifier(ChatMenuShortcut(shortcut: item.shortcut))
                } else {
                    Button { item.action?() } label: { label(item) }
                        .modifier(ChatMenuShortcut(shortcut: item.shortcut))
                }
            }
        }
    }

    @ViewBuilder
    private func label(_ item: ChatMenuItem) -> some View {
        let title = item.detail.map { "\(item.title)  \($0)" } ?? item.title
        if let harness = item.harness, let icon = HarnessIconLibrary.bundled.icon(for: harness, style: .color) {
            Label { Text(verbatim: title) } icon: { Image(nsImage: icon.image) }
        } else if let symbol = item.systemImage {
            Label { Text(verbatim: title) } icon: { Image(systemName: symbol) }
        } else {
            Text(verbatim: title)
        }
    }
}

/// "⌘1" on a menu item: shown beside it and typed while the menu is open.
struct ChatMenuShortcut: ViewModifier {
    let shortcut: String?

    static func keys(_ shortcut: String?) -> (KeyEquivalent, EventModifiers)? {
        guard let shortcut, shortcut.hasPrefix("⌘"), shortcut.count == 2, let key = shortcut.last else { return nil }
        return (KeyEquivalent(Character(key.lowercased())), .command)
    }

    func body(content: Content) -> some View {
        if let keys = Self.keys(shortcut) {
            content.keyboardShortcut(keys.0, modifiers: keys.1)
        } else {
            content
        }
    }
}

struct ChatAnchorKey: PreferenceKey {
    static let defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

/// The picker menus' contents, shared by the chat pane and the quick panel.
@MainActor
enum ChatMenus {
    static func harnesses(selected: HarnessID, available: [HarnessID], pick: @escaping (HarnessID) -> Void)
        -> [ChatMenuItem] {
        available.map { id in
            ChatMenuItem(
                id: "harness-" + id.rawValue, title: ChatHarness.title(id), harness: id, checked: id == selected,
                action: { pick(id) })
        } + [.separator("harness-sep"), ChatMenuItem(id: "more", title: "More coming soon", disabled: true)]
    }

    static func places(
        selected: ChatPlace, workspaces: [String], defaultPlace: ChatPlace, pick: @escaping (ChatPlace) -> Void
    ) -> [ChatMenuItem] {
        var items: [ChatMenuItem] = []
        if !workspaces.isEmpty { items.append(.header("Workspaces")) }
        for name in workspaces {
            let place = ChatPlace.workspace(name)
            items.append(ChatMenuItem(
                id: "workspace-" + name, title: name, detail: place == defaultPlace ? "(default)" : nil,
                systemImage: "server.rack", checked: place == selected, action: { pick(place) }))
        }
        if !workspaces.isEmpty { items.append(.separator("place-sep")) }
        items.append(ChatMenuItem(
            id: "workspace-local", title: ChatPlaceLabel.thisMac,
            detail: defaultPlace == .local ? "(default)" : nil, systemImage: "laptopcomputer",
            checked: selected == .local, action: { pick(.local) }))
        return items
    }
}

enum ChatPlaceLabel {
    static let thisMac = "This Mac"

    static func title(_ place: ChatPlace) -> String {
        place.workspaceName ?? thisMac
    }

    static func symbol(_ place: ChatPlace) -> String {
        place == .local ? "laptopcomputer" : "server.rack"
    }
}

enum ChatAccessibility {
    /// "Caddy reload without downtime, Claude on main, answering".
    static func rowLabel(_ chat: ChatRecord, answering: Bool) -> String {
        let base = "\(chat.title), \(ChatHarness.title(chat.harness)) on \(ChatPlaceLabel.title(chat.place))"
        return answering ? base + ", answering" : base
    }
}
