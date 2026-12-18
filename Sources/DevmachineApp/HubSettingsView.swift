import SwiftUI
import DevmachineCore

/// Settings → Hub: what a hub is, and the three steps to one, each with the
/// state it is in and a button for what comes next.
struct HubSettingsView: View {
    @Environment(\.dmMetrics) private var m
    @ObservedObject private var store = HubSetupStore.shared
    @ObservedObject private var hub = HubStore.shared
    @State private var macName = Host.current().localizedName?
        .lowercased().replacingOccurrences(of: " ", with: "-")
        .filter { $0.isLetter || $0.isNumber || $0 == "-" } ?? "my-mac"

    static let guideURL = URL(string: "https://mydevmachine.sh/guides/move-to-a-hub/")!
    static let designURL = URL(string: "https://mydevmachine.sh/how-it-works/hub-and-sentinels/")!

    private var progress: HubSetupProgress { store.progress(sentinels: hub.presence.sentinels) }

    var body: some View {
        VStack(alignment: .leading, spacing: m.pt(18)) {
            explainer
            if let error = store.loadError {
                DMBanner(message: error) {
                    DMIconButton(systemImage: "arrow.clockwise", size: DMMetrics.baseFontSize, tint: nil) { store.load() }
                }
            } else if store.cliHasHubs == false {
                DMBanner(message: "This devmachine CLI has no hubs yet. Update it in Settings → About.", systemImage: "arrow.down.circle",
                         tint: .dmMuted) {}
            } else if store.cliHasHubs == nil {
                HStack { ProgressView().controlSize(.small); Text("Reading the network…").font(.dm(11)).foregroundStyle(Color.dmMuted) }
            } else {
                macStep
                hubsStep
                sentinelsStep
            }
            if store.running != nil || !store.log.isEmpty {
                VStack(alignment: .leading, spacing: m.space.sm) {
                    if let running = store.running {
                        HStack(spacing: m.space.sm) {
                            ProgressView().controlSize(.small)
                            Text(verbatim: running + "…").font(.dm(12)).foregroundStyle(Color.dmInk)
                        }
                    } else if store.lastFailed {
                        Text("Something failed: read the log.").font(.dm(12)).foregroundStyle(Color.dmDanger)
                    }
                    DMLogView(lines: store.log, title: "Output")
                }
            }
        }
        .onAppear { store.load() }
    }

    private var explainer: some View {
        VStack(alignment: .leading, spacing: m.space.sm) {
            Text("A hub answers for your whole network.")
                .font(.dm(13, weight: .semibold))
                .foregroundStyle(Color.dmInk)
            Text("""
            Without one, this Mac logs in to every machine over SSH to read its sessions and stats. With a hub, \
            each machine runs a small sentinel that keeps one connection open to the hub, and this Mac asks the \
            hub instead. Machines open no port, nobody logs in to ask how they are, and the app learns at once \
            when a machine goes offline.
            """)
            .font(.dm(12))
            .foregroundStyle(Color.dmRowText)
            .fixedSize(horizontal: false, vertical: true)
            Text("""
            Run two hubs on machines that stay on, so one answers while the other is off. Nothing changes until \
            you take a step, and a machine without a sentinel keeps working over SSH.
            """)
            .font(.dm(12))
            .foregroundStyle(Color.dmMuted)
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: m.space.md) {
                DMButton("Read the guide", systemImage: "book", variant: .outline, size: .small) {
                    NSWorkspace.shared.open(Self.guideURL)
                }
                DMButton("How it works", variant: .ghost, size: .small) { NSWorkspace.shared.open(Self.designURL) }
            }
        }
        .dmSettingsCard()
    }

    private func stepHead(_ number: Int, _ title: String, done: Bool) -> some View {
        HStack(spacing: m.space.md) {
            Image(systemName: done ? "checkmark.circle.fill" : "\(number).circle")
                .foregroundStyle(done ? Color.dmSuccess : Color.dmMuted)
            Text(verbatim: title).font(.dm(13, weight: .semibold)).foregroundStyle(Color.dmInk)
            Spacer()
        }
    }

    private var macStep: some View {
        VStack(alignment: .leading, spacing: m.space.sm) {
            stepHead(1, "Trust this Mac", done: progress.macTrusted)
            if progress.macTrusted, let identity = store.identity {
                Text(verbatim: "This Mac is \(identity.name ?? "") and may ask the hubs. Its key: \(identity.fingerprint)")
                    .font(.dm(11)).foregroundStyle(Color.dmMuted).textSelection(.enabled)
            } else {
                Text("Give this Mac a name and trust its key in the configuration, so the hubs answer it.")
                    .font(.dm(11)).foregroundStyle(Color.dmMuted)
                HStack(spacing: m.space.sm) {
                    TextField("Name", text: $macName).textFieldStyle(.roundedBorder).frame(maxWidth: m.pt(200))
                    DMButton("Trust this Mac", systemImage: "key", size: .small, isLoading: store.running != nil) {
                        store.trustMac(name: macName)
                    }
                    .disabled(store.running != nil)
                }
            }
        }
        .dmSettingsCard()
    }

    private var hubCandidates: [CLIConfigMachine] {
        let names = Set(store.hubs.map(\.name))
        return store.machines.filter { !$0.isSelf && !names.contains($0.name + "-hub") }
    }

    private var hubsStep: some View {
        VStack(alignment: .leading, spacing: m.space.sm) {
            stepHead(2, "Run the hubs", done: !store.hubs.isEmpty)
            if store.hubs.isEmpty {
                Text("Pick a machine that stays on, inside your tailnet. A second one keeps the network answering while the first is off.")
                    .font(.dm(11)).foregroundStyle(Color.dmMuted)
            }
            ForEach(store.hubs) { listing in
                HStack(spacing: m.space.md) {
                    Image(systemName: "point.3.connected.trianglepath.dotted").foregroundStyle(Color.dmMuted)
                    Text(verbatim: listing.name).font(.dm(12, weight: .medium)).foregroundStyle(Color.dmRowText)
                    Text(verbatim: listing.address).font(.dm(11, design: .monospaced)).foregroundStyle(Color.dmMuted)
                    Spacer()
                    DMPill(text: listing.answers ? "Answers" : "Does not answer",
                           color: listing.answers ? .dmSuccess : .dmDanger)
                        .dmHelp(listing.error ?? "")
                    if listing.name.hasSuffix("-hub") {
                        let machine = String(listing.name.dropLast(4))
                        DMButton(icon: "trash", label: "Remove the hub on \(machine)", size: .small) {
                            store.removeHub(on: machine)
                        }
                        .disabled(store.running != nil)
                    }
                }
            }
            if !hubCandidates.isEmpty {
                Menu {
                    ForEach(hubCandidates, id: \.name) { machine in
                        Button(machine.name) { store.deployHub(on: machine.name) }
                    }
                } label: {
                    Label(store.hubs.isEmpty ? "Run a hub on…" : "Run another hub on…", systemImage: "plus")
                        .font(.dm(12))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(!progress.macTrusted || store.running != nil)
            }
        }
        .dmSettingsCard()
    }

    private var sentinelsStep: some View {
        let without = progress.machinesWithoutSentinel
        return VStack(alignment: .leading, spacing: m.space.sm) {
            stepHead(3, "Put a sentinel on each machine", done: !store.hubs.isEmpty && without.isEmpty)
            Text("The sentinel connects to every hub. After a hub joins or leaves, install the sentinels again so they reach it.")
                .font(.dm(11)).foregroundStyle(Color.dmMuted)
            ForEach(store.machines.filter { !$0.isSelf }, id: \.name) { machine in
                HStack(spacing: m.space.md) {
                    Image(systemName: "server.rack").foregroundStyle(Color.dmMuted)
                    Text(verbatim: machine.name).font(.dm(12)).foregroundStyle(Color.dmRowText)
                    Spacer()
                    switch hub.presence.sentinelOnline(machine.name) {
                    case true?: DMPill(text: "Sentinel online", color: .dmSuccess)
                    case false?: DMPill(text: "Sentinel offline", color: .dmWarning)
                    case nil: DMPill(text: "SSH", color: .dmMuted)
                    }
                    DMButton(hub.presence.sentinelOnline(machine.name) == nil ? "Install" : "Reinstall",
                             variant: .outline, size: .small) {
                        store.deploySentinels(on: [machine.name])
                    }
                    .disabled(store.hubs.isEmpty || store.running != nil)
                }
            }
            if without.count > 1 {
                DMButton("Install on every machine without one", systemImage: "square.stack.3d.down.right", size: .small) {
                    store.deploySentinels(on: without)
                }
                .disabled(store.hubs.isEmpty || store.running != nil)
            }
        }
        .dmSettingsCard()
    }
}

/// Offered once on Home to somebody whose network has no hub yet, with a CLI
/// that can make one: what a hub is in two lines, "Set up" and "Not now".
struct HubOfferCard: View {
    @Environment(\.dmMetrics) private var m
    @EnvironmentObject private var model: AppModel
    @AppStorage(HubOffer.dismissedKey) private var dismissed = false
    @State private var offer = false

    var body: some View {
        Group {
            if offer && !dismissed {
                VStack(alignment: .leading, spacing: m.space.sm) {
                    HStack(spacing: m.space.sm) {
                        Image(systemName: "point.3.connected.trianglepath.dotted").foregroundStyle(Color.dmAccent)
                        Text("New: hubs").font(.dm(13, weight: .semibold)).foregroundStyle(Color.dmInk)
                    }
                    Text("Your machines can keep one connection open to a hub, so this Mac stops logging in to each one to ask how it is.")
                        .font(.dm(11.5)).foregroundStyle(Color.dmRowText)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: m.space.sm) {
                        DMButton("Set up", size: .small) {
                            dismissed = true
                            model.openSettings(.hub)
                        }
                        DMButton("Not now", variant: .ghost, size: .small) { dismissed = true }
                    }
                }
                .padding(m.space.lg)
                .frame(width: m.pt(300), alignment: .leading)
                .dmSurface(Color.dmRaised, radius: DMRadius.card, style: .continuous)
                .padding(m.space.lg)
                .transition(.opacity)
            }
        }
        .task {
            guard !dismissed, !DemoMode.isActive else { return }
            let should = await Task.detached { () -> Bool in
                guard let cli = try? DevmachineCLI.resolve(), let directory = try? cli.configPath().path else { return false }
                let configured = HubConfig.isConfigured(configDirectory: directory) { FileManager.default.fileExists(atPath: $0) }
                return HubOffer.shouldOffer(
                    hubConfigured: configured, dismissed: false,
                    cliHasHubs: HubOffer.cliHasHubs(helpOutput: cli.hubHelp()), demo: false)
            }.value
            withAnimation { offer = should }
        }
    }
}
