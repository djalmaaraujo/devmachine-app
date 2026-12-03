import AppKit
import SwiftUI
import DevmachineCore

/// Settings → Chats. Saved with the page's Save, like every other section:
/// where chats run goes to the CLI's config.yml, the rest to the app.
struct ChatsSettingsView: View {
    @Binding var chats: ChatSettings
    @Binding var config: ChatCLIConfig
    let workspaces: [String]
    @Environment(\.dmMetrics) private var m
    @Environment(\.floatingPanels) private var floats

    private var defaultPlace: ChatPlace { config.defaultPlace(workspaces: workspaces) }

    var body: some View {
        VStack(alignment: .leading, spacing: m.pt(28)) {
            subsection("Where chats run") {
                field("Default workspace",
                      hint: "New chats start here. A chat can pick another workspace before the first message.") {
                    Menu {
                        ForEach(workspaces, id: \.self) { name in
                            Button(name) { config.defaultWorkspace = name }
                        }
                        Divider()
                        Button(ChatPlaceLabel.thisMac) { config.defaultWorkspace = ChatRecord.localWorkspace }
                    } label: {
                        ChatChip(systemImage: ChatPlaceLabel.symbol(defaultPlace), title: ChatPlaceLabel.title(defaultPlace),
                                 menu: true)
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                }
                field("Chats folder",
                      hint: "The folder a chat without a project runs in, on its workspace. Created on first use.") {
                    TextField(ChatSettings.defaultFolder, text: $config.folder)
                        .font(.dm(DMMetrics.baseFontSize, design: .monospaced))
                        .dmField()
                        .frame(width: m.pt(260))
                }
            }
            subsection("Quick chat") {
                field("Global shortcut",
                      hint: "Opens the quick chat panel from any app. Click and press a new shortcut to change it.") {
                    ChatShortcutRecorder(hotkey: $chats.hotkey)
                }
                toggle("Show in the menu bar",
                       detail: "New chat and the three latest chats at the top of the menu bar panel.",
                       isOn: $chats.showsInMenuBar)
            }
            subsection("Coding agents") {
                ForEach(ChatHarness.supported, id: \.self) { harness in
                    harnessToggle(harness)
                }
                field("New chats start with", hint: "A chat can pick the other one before the first message.") {
                    Menu {
                        ForEach(chats.harnesses, id: \.self) { harness in
                            Button(ChatHarness.title(harness)) { config.harness = harness }
                        }
                    } label: {
                        ChatChip(harness: config.harness, title: ChatHarness.title(config.harness), menu: true)
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                }
                toggle("Load MCP servers in new chats",
                       detail: "Off, a chat starts several seconds faster. A chat can turn them on with its MCP chip.",
                       isOn: $config.mcp)
                HStack(spacing: m.pt(6)) {
                    Image(systemName: "ellipsis.circle").font(.dm(11)).foregroundStyle(Color.dmMuted)
                    Text(verbatim: "More coming soon").font(.dm(11)).foregroundStyle(Color.dmMuted)
                }
            }
            subsection("Read only") {
                if floats {
                    readOnlyNote
                } else {
                    readOnlyNote
                        .padding(m.pt(12))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .dmSurface(Color.dmInk.opacity(0.03), radius: DMRadius.tile)
                }
            }
        }
    }

    private var readOnlyNote: some View {
        HStack(alignment: .top, spacing: m.pt(10)) {
            Image(systemName: "lock.fill").font(.dm(12)).foregroundStyle(Color.dmMuted)
            toggleLabel(
                "Chats can read files and run read-only commands. They never edit files.",
                detail: "This is fixed. To change code, start a session in Code.")
        }
    }

    private func subsection(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: m.space.lg) {
            Text(verbatim: title).font(.dm(floats ? 14 : 13, weight: .semibold)).foregroundStyle(Color.dmInk)
            // With floating panels each group of settings sits on a card.
            VStack(alignment: .leading, spacing: m.space.lg) { content() }
                .dmSettingsCard()
        }
    }

    private func field(_ title: String, hint: String, @ViewBuilder control: () -> some View) -> some View {
        let layout = floats
            ? AnyLayout(HStackLayout(alignment: .center, spacing: m.pt(32)))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: m.pt(5)))
        return layout {
            // With floating panels the name and its note take the left of
            // the row and the control the right.
            VStack(alignment: .leading, spacing: m.pt(3)) {
                Text(verbatim: title)
                    .font(.dm(floats ? 13 : 11, weight: floats ? .medium : .semibold))
                    .foregroundStyle(floats ? Color.dmInk : Color.dmInk.opacity(0.7))
                if floats { fieldHint(hint) }
            }
            .frame(maxWidth: floats ? .infinity : nil, alignment: .leading)
            control()
            if !floats { fieldHint(hint) }
        }
    }

    private func fieldHint(_ hint: String) -> some View {
        Text(verbatim: hint)
            .font(.dm(floats ? 12 : 11))
            .foregroundStyle(floats ? Color.dmMuted : Color.dmInk.opacity(0.5))
            .fixedSize(horizontal: false, vertical: true)
    }

    private func toggleLabel(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: m.pt(floats ? 3 : 2)) {
            Text(verbatim: title)
                .font(.dm(floats ? 13 : 12, weight: floats ? .medium : .regular))
                .foregroundStyle(floats ? Color.dmInk : Color.dmInk.opacity(0.85))
            Text(verbatim: detail)
                .font(.dm(floats ? 12 : 10))
                .foregroundStyle(floats ? Color.dmMuted : Color.dmInk.opacity(0.45))
        }
    }

    private func toggle(_ title: String, detail: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            toggleLabel(title, detail: detail)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(DMSettingsSwitchStyle())
        .frame(maxWidth: floats ? .infinity : m.pt(520))
    }

    private func harnessToggle(_ harness: HarnessID) -> some View {
        let isOn = Binding(
            get: { chats.enabledHarnesses.contains(harness) },
            set: { on in
                var enabled = chats.enabledHarnesses.filter { $0 != harness }
                if on { enabled.append(harness) }
                chats.enabledHarnesses = ChatHarness.supported.filter(enabled.contains)
            })
        return Toggle(isOn: isOn) {
            HStack(spacing: m.pt(8)) {
                ChatHarnessGlyph(harness: harness, size: floats ? 22 : 16)
                toggleLabel(ChatHarness.title(harness), detail: Self.harnessDetail(harness))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(DMSettingsSwitchStyle())
        .frame(maxWidth: floats ? .infinity : m.pt(520))
        .disabled(isOn.wrappedValue && chats.harnesses == [harness])
    }

    static func harnessDetail(_ harness: HarnessID) -> String {
        switch harness {
        case .claude: return "Runs the claude CLI you are logged in to, in plan mode."
        case .codex: return "Runs codex exec you are logged in to, in a read-only sandbox."
        default: return ""
        }
    }
}

/// Click, then press the new shortcut. Esc gives up; the cross clears it.
struct ChatShortcutRecorder: View {
    @Binding var hotkey: ChatHotkey?
    @Environment(\.dmMetrics) private var m
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: m.pt(4)) {
            if recording {
                Text(verbatim: "Press a shortcut…").font(.dm(11.5)).foregroundStyle(Color.dmMuted)
            } else if let hotkey {
                ForEach(Array(hotkey.keyCaps.enumerated()), id: \.offset) { _, key in DMKeyCap(key: key) }
            } else {
                Text(verbatim: "None").font(.dm(11.5)).foregroundStyle(Color.dmMuted)
            }
            if hotkey != nil, !recording {
                DMButton(icon: "xmark.circle.fill", label: "Clear the shortcut", size: .small) { hotkey = nil }
            }
        }
        .padding(.horizontal, m.pt(8))
        .padding(.vertical, m.pt(4))
        .frame(minHeight: m.pt(28))
        .dmSurface(Color.dmSelection, radius: DMRadius.row,
                   stroke: recording ? Color.dmAccent : Color.dmAccent.opacity(0.4))
        .contentShape(Rectangle())
        .onTapGesture { recording ? stop() : start() }
        .onDisappear { stop() }
        .dmHelp("Click and press a new shortcut")
    }

    private func start() {
        recording = true
        QuickChatPanelController.shared.suspendHotkey(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 {
                stop()
                return nil
            }
            if let recorded = ChatHotkey.recorded(
                keyCode: UInt32(event.keyCode), modifiers: Self.modifiers(event.modifierFlags),
                characters: event.charactersIgnoringModifiers) {
                hotkey = recorded
                stop()
            }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if recording { QuickChatPanelController.shared.suspendHotkey(false) }
        recording = false
    }

    static func modifiers(_ flags: NSEvent.ModifierFlags) -> ChatHotkey.Modifiers {
        var modifiers: ChatHotkey.Modifiers = []
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.command) { modifiers.insert(.command) }
        return modifiers
    }
}
