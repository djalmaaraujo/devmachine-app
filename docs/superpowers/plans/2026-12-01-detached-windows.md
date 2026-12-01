# Home and All in one in their own windows — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Home and the All in one page can each leave the main window and live in a window of their own, on any display, with one live copy of each.

**Architecture:** `DetachedPlaces` (which places are out, kept in `UserDefaults`) drives everything. `DetachedWindows` builds one `NSWindow` per detached place by hand, as the Focus island and Quick Chat panels do, with content from a factory the `App` sets so the window gets the same environment objects. The main window draws `DetachedPlaceholder` where the place was. Home's polls are counted, so an unmount in one window never stops a canvas that just mounted in another.

**Tech Stack:** Swift 6, SwiftUI, AppKit, XCTest. App target only: no CLI, contract or board format change.

**Spec:** `docs/superpowers/specs/2026-12-01-home-pages-second-display-design.md` (step 1 of "Order of work"). Pages and the CLI get their own plans.

## Global Constraints

- Code, comments, commits in English. One-line signed Conventional Commits, no AI attribution.
- `swift build` and `swift test` pass before every commit. No test runs ssh, the real CLI or the real config folder.
- No real data in fixtures.
- Only one Home canvas and one `FocusPage` mounted at a time.
- State is not kept in demo mode or under XCTest (as `AppMode.saved`).
- Copy: "Open Home in Its Own Window", "Bring Home Back", "Move Home to the Next Display", and the same three with "All in one".
- Detail the spec leaves to the builder, decided here: the windows are hand-built `NSWindow`s, not `Window` scenes (they must open from the island and the model, where `openWindow` is not available), and the detached state lives in `UserDefaults` key `detachedPlaces` until the pages plan adds `home-pages.json`.

## Review Focus

- The display a window was on is gone at launch: the window must still open on screen.
- Only one display: first open must give a normal window on that display, not cover it.
- Closing the window with its red button must bring the place back (same as "Bring … Back").
- Detach while the main window is on a session (Home not mounted): polls must start for the new window.
- Stored `detachedPlaces` holding an unknown name: ignored, never a crash.

---

### Task 1: Which places are detached

**Files:**
- Create: `Sources/DevmachineApp/Detached/DetachedPlaces.swift`
- Test: `Tests/DevmachineAppTests/DetachedPlacesTests.swift`

**Interfaces — Produces:**
```swift
enum DetachedPlace: String, CaseIterable, Hashable { case home, focus
    var title: String            // "Home", SidebarNav.allInOneTitle
    var systemImage: String      // "house", SidebarNav.allInOneImage
    var openTitle: String        // "Open Home in Its Own Window"
    var bringBackTitle: String   // "Bring Home Back"
    var moveTitle: String        // "Move Home to the Next Display"
}
@MainActor final class DetachedPlaces: ObservableObject {
    static let shared: DetachedPlaces            // persists unless demo or XCTest
    init(defaults: UserDefaults?)                // nil = keep nothing
    @Published private(set) var detached: Set<DetachedPlace>
    func isDetached(_ place: DetachedPlace) -> Bool
    func detach(_ place: DetachedPlace)
    func attach(_ place: DetachedPlace)
    static func decode(_ stored: [String]) -> Set<DetachedPlace>
}
```

- [ ] Tests: titles are the exact copy above; `detach`/`attach` round trip through a suite-named `UserDefaults`; `decode(["home", "nope"]) == [.home]`; `init(defaults: nil)` starts empty and writes nothing.
- [ ] Implement, run, commit `feat: remember which places live in their own window`.

### Task 2: Home's polls are counted

**Files:**
- Create: `Sources/DevmachineCore/MountCount.swift`
- Modify: `Sources/DevmachineApp/Widgets/HomeBoardController.swift`, `Sources/DevmachineApp/Widgets/HomeCanvasView.swift:75-84`
- Test: `Tests/DevmachineCoreTests/MountCountTests.swift`

**Interfaces — Produces:**
```swift
public struct MountCount { public init()
    public mutating func enter() -> Bool   // true when it went 0 -> 1
    public mutating func leave() -> Bool   // true when it went 1 -> 0; never below 0
}
extension HomeBoardController {
    func canvasAppeared(providers: AppWidgetProviders)   // sets providers, starts runtime and sources on the first
    func canvasDisappeared()                              // stops both on the last
}
```

- [ ] Tests: enter, enter, leave, leave gives true, false, false, true; a leave at zero is false and stays zero.
- [ ] `HomeCanvasView` calls the two controller methods instead of starting and stopping by itself. Commit `fix: a second Home canvas no longer stops the first one's polls`.

### Task 3: Where a detached window goes

**Files:**
- Create: `Sources/DevmachineCore/DetachedWindowPlacement.swift`
- Test: `Tests/DevmachineCoreTests/DetachedWindowPlacementTests.swift`

**Interfaces — Produces:**
```swift
public enum DetachedWindowPlacement {
    /// The visible frame of the first display that is not `main`; with one display, a 960x640 window centred in it (smaller when the display is).
    public static func first(displays: [CGRect], main: CGRect?) -> CGRect
    /// The visible frame of the display after the one holding most of `window`, wrapping; nil with fewer than two displays.
    public static func next(displays: [CGRect], window: CGRect) -> CGRect?
    /// `saved` when at least 120x80 of it is on some display, else nil.
    public static func restored(_ saved: CGRect?, displays: [CGRect]) -> CGRect?
}
```

- [ ] Tests: two displays picks the other; one display gives the centred 960x640; `next` cycles A, B, A; `next` with one display is nil; a saved frame on a missing display is nil; an empty display list gives a 960x640 at the origin.
- [ ] Implement, commit `feat: pick the display a detached window opens on`.

### Task 4: The windows, the placeholder and the main window

**Files:**
- Create: `Sources/DevmachineApp/Detached/DetachedWindows.swift`, `Sources/DevmachineApp/Detached/DetachedPlaceholder.swift`, `Sources/DevmachineApp/Detached/DetachedRoot.swift`
- Modify: `Sources/DevmachineApp/DevmachineApp.swift` (factory, restore at launch, View menu), `Sources/DevmachineApp/ContentView.swift` (`MainPane`, `PageHost`, `MainPaneVisibility`), `Sources/DevmachineApp/Widgets/HomeCanvasView.swift` (no sidebar in its own window, button beside "+"), `Sources/DevmachineApp/Focus/FocusPage.swift` (header button), `Sources/DevmachineApp/Focus/FocusIsland.swift:220-223`, `Sources/DevmachineApp/AppModel.swift:1171` (`showPage`)
- Test: `Tests/DevmachineAppTests/UsageLayoutTests.swift` (visibility), `Tests/DevmachineAppTests/DetachedPlacesTests.swift`

**Interfaces — Consumes:** Tasks 1 to 3. **Produces:**
```swift
@MainActor final class DetachedWindows: NSObject, NSWindowDelegate {
    static let shared: DetachedWindows
    var content: ((DetachedPlace) -> AnyView)?   // set by the App
    func open(_ place: DetachedPlace)            // detach, build or front the window
    func bringBack(_ place: DetachedPlace)       // close the window, attach
    func toggle(_ place: DetachedPlace)
    func moveToNextDisplay(_ place: DetachedPlace)
    func restore()                               // opens a window per stored place; called once the main window appears
}
enum MainPaneVisibility {
    enum Home: Equatable { case hidden, canvas, placeholder }
    static func home(hasSelection: Bool, activePage: AppPage?, detached: Bool) -> Home
}
extension EnvironmentValues { var isDetachedWindow: Bool }   // false by default
```

- [ ] Tests: `home(...)` is `.hidden` with a selection or a page, `.canvas` when attached, `.placeholder` when detached; the old `showsHome` assertions move to it.
- [ ] Window: `[.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]`, transparent title bar, hidden title, not released when closed, frame saved under `detached-<place>` and checked with `DetachedWindowPlacement.restored`, else `first`. `windowWillClose` drops the hosting view, then attaches the place.
- [ ] `DetachedRoot`: ambient wallpaper to the edges, the page inside the safe area (so it starts under the title strip), `.coordinateSpace(.named(ContentView.windowSpace))`, `\.isDetachedWindow` true, same metrics and `.id` on the font scale as the main window.
- [ ] `HomeCanvasView.referenceWidth` returns the board width when `isDetachedWindow`.
- [ ] `MainPane` and `PageHost` draw `DetachedPlaceholder(place:)` (`DMStatusView`-style: icon, "<Title> is in its own window", buttons "Show Window" and the bring-back title).
- [ ] `AppModel.showPage(.focus)` and the island's `openAll` front the window while All in one is detached; a selection made while a detached window is key brings the main window forward (`MainWindowOpener.open()`).
- [ ] View menu: the open/bring-back toggle and the move command for each place; move is disabled while attached.
- [ ] Build, test, commit `feat: Home and All in one can live in their own windows`.

### Task 5: Palette and docs

**Files:**
- Modify: `Sources/DevmachineApp/Palette/PaletteCommand.swift`, `CommandRegistry.swift`, `PaletteDispatcher.swift`, `docs/claude/ui.md`, `docs/claude/home.md`, `docs/claude/focus.md`, `docs/claude/polling.md`, `CLAUDE.md` (index line), the spec (the two builder decisions above)
- Test: `Tests/DevmachineAppTests/CommandRegistryTests.swift`

**Interfaces — Produces:** `PaletteAction.toggleDetached(DetachedPlace)`, `.moveDetached(DetachedPlace)`; `PaletteContext.detached: Set<DetachedPlace>`.

- [ ] Tests: attached, the registry lists the open title and no move command; detached, the bring-back title and the move title, for both places.
- [ ] Implement, write the docs, commit `feat: palette commands for the detached windows` and `docs: rules for the detached windows`.

### Task 6: Install and check by hand

- [ ] `./scripts/install.sh`, then: detach Home to the touch display, select a session in the main window, watch the clock and a stats card keep updating; close the window with the red button and see Home back; detach All in one, answer a card from it, open a session from a tile; quit and relaunch with both detached.
