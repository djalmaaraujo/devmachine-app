import SwiftUI
import AppKit
import DevmachineCore

/// Find a file of the session's repository from anywhere, the way an editor
/// does. What "opening" means here is putting the path where the session is
/// waiting for input.
struct FileSearchPaletteView: View {
    @Environment(\.dmMetrics) private var m
    @DMFloatingLook private var floats
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: FileSearchStore
    @EnvironmentObject var viewerStore: FileViewerStore
    @Environment(\.openWindow) private var openWindow
    let target: CommandTarget

    @State private var index = 0
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            field
            if floats { DMHairline() } else { Divider() }
            content
            if floats {
                DMPaletteFooter(hints: [("↵", "type in session"), ("⇧ ↵", "open file")]) {
                    Text(verbatim: "\(store.fileCount) files")
                }
            } else {
                footer
            }
        }
        .frame(width: m.pt(620))
        .dmPaletteSurface()
        .onAppear {
            focused = true
            index = 0
            store.open(target)
        }
        .onChange(of: store.query) { _, _ in index = 0 }
        .onKeyPress(.downArrow) {
            index = min(index + 1, max(store.hits.count - 1, 0))
            return .handled
        }
        .onKeyPress(.upArrow) { index = max(index - 1, 0); return .handled }
        .onKeyPress(keys: [.return], phases: .down) { press in
            if press.modifiers.contains(.shift) || press.modifiers.contains(.option) {
                openSelected()
            } else {
                typeSelected()
            }
            return .handled
        }
        .onKeyPress(.escape) { model.showFileSearch = false; return .handled }
    }

    private var field: some View {
        DMSearchField(
            prompt: "Find a file in this session…", text: $store.query, focus: $focused,
            fontSize: floats ? 16 : 15, iconSize: floats ? 14 : 13, spacing: 10, iconColor: .secondary
        ) {
            if store.isLoading { ProgressView().controlSize(.small) }
            if floats { DMKeyCap(key: "esc") }
        }
        .onSubmit(typeSelected)
        .padding(.horizontal, m.space.xl)
        .padding(.vertical, m.pt(floats ? 16 : 14))
    }

    @ViewBuilder
    private var content: some View {
        if let error = store.errorText {
            note(error)
        } else if store.hits.isEmpty {
            note(store.isLoading ? "Listing files…" : "No file matches")
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: m.space.xxs) {
                        ForEach(Array(store.hits.enumerated()), id: \.element.id) { i, hit in
                            row(i: i, hit: hit).id(hit.id)
                        }
                    }
                    .padding(m.space.sm)
                }
                .frame(maxHeight: m.pt(360))
                .onChange(of: index) { _, new in
                    guard new < store.hits.count else { return }
                    withAnimation { proxy.scrollTo(store.hits[new].id) }
                }
            }
        }
    }

    private var footer: some View {
        HStack {
            Text(verbatim: "Type in session  ⏎     Open file  ⇧⏎")
                .font(.dm(10))
                .foregroundStyle(Color.dmMuted)
            Spacer()
            Text(verbatim: "\(store.fileCount) files")
                .font(.dm(10))
                .foregroundStyle(Color.dmMuted)
        }
        .padding(.horizontal, m.space.xl)
        .padding(.vertical, m.space.md)
        .overlay(Rectangle().frame(height: 1).foregroundStyle(Color.dmSelection), alignment: .top)
    }

    private func row(i: Int, hit: FileSearch.Hit) -> some View {
        let parts = FileSearchRow.split(path: hit.path, matches: hit.matches)
        return HStack(spacing: floats ? m.pt(10) : m.space.md) {
            if floats {
                DMPaletteIconTile(selected: i == index) {
                    Image(systemName: "doc.text").font(.dm(12))
                }
            }
            highlighted(parts.name, weight: .medium, base: .primary)
            highlighted(parts.folder, weight: .regular, base: .secondary)
            Spacer(minLength: m.space.xs)
            // The row says both things it can do, so neither is a secret.
            if i == index {
                DMButton("Open", size: .small) { index = i; openSelected() }
                    .help("Open the file (⇧⏎)")
            }
        }
        .padding(.horizontal, m.pt(10))
        .padding(.vertical, m.pt(floats ? 6 : 7))
        .background(
            DMRowBackground(
                selected: i == index, cornerRadius: floats ? DMRadius.tile : DMRadius.control,
                selectedColor: floats ? Color.dmAccent.opacity(0.1) : .dmActive))
        .contentShape(Rectangle())
        .onTapGesture { index = i; typeSelected() }
        .contextMenu {
            Button("Open") { index = i; openSelected() }
            Button("Type in session") { index = i; typeSelected() }
            Button("Copy path") { copy(hit.path) }
        }
    }

    /// The matched letters are drawn in the accent color, the rest plain, so a
    /// long path still shows why it is in the list.
    private func highlighted(
        _ runs: [FileSearchRow.Run], weight: Font.Weight, base: HierarchicalShapeStyle
    ) -> some View {
        runs.reduce(Text(verbatim: "")) { text, run in
            text + Text(verbatim: run.text)
                .foregroundStyle(run.matched ? AnyShapeStyle(Color.dmAccent) : AnyShapeStyle(base))
        }
        .font(.dm(weight == .medium ? 13 : (floats ? 12 : 11), weight: weight))
        .lineLimit(1)
        .truncationMode(.head)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.dm(12))
            .foregroundStyle(Color.dmMuted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, m.space.xl)
            .padding(.vertical, m.pt(14))
    }

    /// Reading before sending: Option+Return opens the file instead of putting
    /// its path in the prompt.
    private func openSelected() {
        guard store.hits.indices.contains(index) else { return }
        let path = absolute(store.hits[index].path)
        model.showFileSearch = false
        viewerStore.open(target, path: path)
        model.openedFile(at: path)
    }

    private func typeSelected() {
        guard store.hits.indices.contains(index) else { return }
        let path = store.hits[index].path
        model.showFileSearch = false
        model.typeInSession(target, text: path)
    }

    private func copy(_ path: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(absolute(path), forType: .string)
        model.flashToast("Copied path")
        model.showFileSearch = false
    }

    private func absolute(_ path: String) -> String {
        path.hasPrefix("/") || store.root.isEmpty ? path : store.root + "/" + path
    }
}

/// Splits a path into the file's own name and the folder above it, each cut
/// into matched and unmatched runs.
enum FileSearchRow {
    struct Run: Equatable {
        let text: String
        let matched: Bool
    }

    static func split(path: String, matches: [Int]) -> (name: [Run], folder: [Run]) {
        let characters = Array(path)
        let slash = characters.lastIndex(of: "/")
        let nameStart = slash.map { $0 + 1 } ?? 0
        let matched = Set(matches)

        func runs(_ range: Range<Int>) -> [Run] {
            var result: [Run] = []
            for index in range {
                let isMatch = matched.contains(index)
                if var last = result.last, last.matched == isMatch {
                    last = Run(text: last.text + String(characters[index]), matched: isMatch)
                    result[result.count - 1] = last
                } else {
                    result.append(Run(text: String(characters[index]), matched: isMatch))
                }
            }
            return result
        }

        return (runs(nameStart..<characters.count), runs(0..<nameStart))
    }
}
