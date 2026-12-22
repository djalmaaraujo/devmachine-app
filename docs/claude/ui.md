# UI rules and the component library

Part of the devmachine-app guidelines. `CLAUDE.md` is the index and
holds the rules that apply everywhere; this file is binding for its area.

## "Page" = a central panel, NEVER a new window
When the owner asks for a feature or "a page", he wants something that loads
**in the middle of the app** (the central content area), like a new home screen —
**not** a new macOS window. Default to a central page.

- The center is polymorphic, driven by `AppModel.activePage: AppPage?`. `nil` =
  normal behavior (the selected session's terminal, or Home when nothing is
  selected). A non-nil `activePage` renders that page full-size in the center,
  over the (still-mounted, hidden) terminals — so switching to a page never tears
  down a live ssh/tmux terminal.
- Selecting a session or the ops shell clears `activePage` (back to the terminal).
- Sidebar / menu bar entries for pages (Stats, Publish, …) SET `activePage`;
  they do NOT `openWindow`.
- **Settings is a page too** (`AppPage.setup`, `SetupPage` in `PageHost`), with
  the sidebar beside it, never a window or a full-window card: ⌘,, the
  sidebar's gear, the palette, menus and every remedy button set it. The Add
  machine wizard opened from Settings → Machines closes back there
  (`AppModel.closeAddMachine`); opened from anywhere else it just closes.
- **Settings → General → Enable Pull requests page** (`pullRequestsEnabled`,
  on by default and for older settings). Off drops PRs from the rail
  (`AppRail.Place.top(pullRequests:)`), `AppModel.showPage(.pullRequests)`
  does nothing, back and forward skip the page, and the Context tab's "PULL
  REQUESTS" title stops opening it. The Context tab's section and the menu
  bar's tab are boards of their own and stay. Demo walk
  `DEVMACHINE_DEMO_WALK=pull-requests-place`: `210`/`211` General with the
  switch on and off, `212` Home with the rail without PRs.
- **A web app's screen is a page too** (`AppPage.app(id)`, `AppScreenView`);
  see `docs/claude/apps.md`.
- Create a new `Window` ONLY when the owner explicitly asks for a separate window.
  Existing exception: the **Files** window is contextual per-workspace (opened
  from the sidebar folder button) and stays a window for now.

## A place in its own window (`DetachedPlace`, `DetachedWindows`)
- **Home and All in one can each leave the main window**, because the owner
  asked for it: a second display works as a control panel. No other page
  does, and there is no second main window.
- **A place is drawn once.** `DetachedPlaces` (which places are out,
  `UserDefaults` key `detachedPlaces`, nothing kept in demo mode or under
  XCTest) decides: out, the place is mounted in its window and the main
  window draws `DetachedPlaceholder` where it was (`MainPaneVisibility.home`,
  `PageHost`). Never mount the canvas or `FocusPage` in both.
- **The windows are built by hand** (`DetachedWindows`, an `NSWindow` with an
  `NSHostingView`), not `Window` scenes: the island and `AppModel.showPage`
  open them, and neither can call `openWindow`. The App hands the page over
  with the main window's environment objects (`restoreDetachedWindows`); a
  new environment object on `ContentView` that Home or All in one reads goes
  there too, or the detached window crashes on it.
- **Quitting the app does not bring a place back.** AppKit closes the
  windows on quit, and that close once cleared the detached state, so Home
  came back in the main window at every launch. Only a close the person
  asked for counts (`windowShouldClose`, which a quit never calls, and
  `bringBack`). Full screen is remembered per place too.
- **Closing the window brings the place back**, the same as "Bring … Back"
  (View menu, palette, the button on the place, the placeholder).
- **Where it opens** (`DetachedWindowPlacement`, Core): the saved frame while
  enough of it is on a display, else the display the main window is not on,
  filled; with one display, a 960x640 window. "Move … to the Next Display"
  goes round the displays.
- The title bar is transparent and keeps its buttons; the page starts under
  it, so the strip drags the window. `\.isDetachedWindow` tells a view it has
  no sidebar beside it.
- A session picked in a detached window opens in the main window, which
  comes forward.
- **A detached window is a plain window: a click focuses it.** It was a
  non-activating panel for a day, to cure session rows that needed two
  clicks; the real cause was a touch monitor holding Command down, and the
  panel only made the window impossible to focus with the mouse.

## Command palette (⌘K)
- `CommandRegistry` builds every command from a `PaletteContext` (plain values:
  workspaces, sessions, machines, the current terminal). A fixed command carries
  an `isAvailable` check; per-workspace, per-machine and per-session commands
  are generated from state. A new screen or sheet gets a command there.
- A command is data (`PaletteAction`); `PaletteDispatcher` is the one place that
  runs it, through the same `AppModel` calls the sidebar and menus use. A sheet
  that lives in a view opens through a model request (`pendingAddSubdomain`,
  `pendingPublishWorkspace`, `requestedSettingsSection`), never a second copy.
- Ranking is `FuzzyMatch` (Core) plus the recent-use bonus from `CommandMRU`,
  persisted by `PaletteRecentsStore`.

## Reusable structure
- `DevmachineCore` (library): pure logic, parsers, command builders — unit-tested,
  no UI, no AppKit where avoidable.
- `HarnessUsageKit` is the reusable multi-provider usage data layer and views.
  It depends only on Foundation/SwiftUI/Charts, never on the app target.
- `DevmachineApp` (executable): the app shell + SwiftUI views.
- `HarnessRegistry` owns provider adapters. SwiftUI consumes descriptors and
  facades; executable names, process matching, colors, launch commands, and
  provider policies stay behind adapters.
- `DevmachineServices` is the boundary for workspace, session, and context data.
  Its current sources preserve the existing SSH and `devmachine-infer` behavior;
  a future `devmachine-cli` source can replace them without changing views.
- Shared UI lives in `Sources/DevmachineApp/Components/` + `Theme.swift`
  (`Color.dm*`). See "Component library" below.

## Component library — use what exists, never reinvent
`Sources/DevmachineApp/Components/` is the app's own component library. Before
writing any UI, look there first. The order is fixed:

1. **A `DM*` component or style already does it** → use it. Add a parameter if
   it is close but not quite right; do not copy it.
2. **Nothing in `Components/` fits** → use the native SwiftUI/AppKit control
   (`Toggle`, `Picker`, `Menu`, `.bordered`, `.borderedProminent`, `.link`,
   `.roundedBorder` in a native sheet).
3. **Neither fits and the thing appears twice** → add a new `DM*` component to
   `Components/`, then use it in both places. One-off layout stays in its view.

What is there:
- Tokens (`DMTokens.swift`): `DMRadius.*` for every corner radius, `DMHitSize.*`
  for icon click areas, `DMSpace`, `DMControlHeight`, `DMIconSize`, `DMRowInset`,
  `DMSectionInset`, `DMCardWidth`, `DMPaneWidth`, all in points at 100%;
  `Color.dm*` (`Theme.swift`) for every colour. Colours and radii come from the
  theme being drawn: see "Themes" below. No number literals for radii and no
  literal colours in views.
- Metrics (`DMMetrics.swift`): the app's `rem`. One rem is the 13-point body
  size times Settings → Appearance → text size (`uiFontScale`), and every token
  comes back scaled from `@Environment(\.dmMetrics) private var m`:
  `m.space.md`, `m.control.small`, `m.radius.row`, `m.card.banner`,
  `m.pt(7)` for a one-off point value, `m.rem(1.5)`. At 100% each token is
  exactly the old point value, so the default look never moves.
- Buttons (`DMButton.swift`): `DMButton` / `.buttonStyle(.dm(_:size:))` for every
  labelled button. Variants: `.primary` (the one action of a sheet or page),
  `.outline` (the action beside it, Cancel), `.danger` / `.dangerOutline` (ends or
  removes something), `.ghost` (toolbars, quiet inline actions), `.ghostDanger`
  (a quiet remove in a row, red only on hover), `.link` (reads as text). Sizes `.small`, `.regular`, `.large`; `isLoading:` shows a spinner and
  disables it. An icon-only button is `DMButton(icon:label:)`: the label is
  required and is what VoiceOver reads. Native buttons stay only in menus,
  context menus and `.confirmationDialog`.
- `DMButtons.swift`: `DMIconButton` / `DMIconButtonStyle` for a bare SF Symbol in
  dense chrome (sidebar, table rows, panel headers); `.dmChip` for suggestion and
  shortcut chips.
- Error state (`DMErrorState.swift`): `DMErrorStateView` for a failed read: a
  title, one plain likely cause (`FailureCause` in Core, `HarnessUsageErrorKind`
  for usage), Try again, and a collapsed "Show details" with the exact error to
  select and copy. `DMStatusView(.failed)` draws it, so a page gets it for free.
  Never dump an error string straight into a card. Usage cards get it through
  `.harnessUsageErrorView { … }`, since `HarnessUsageKit` cannot import it.
  A cause only a newer CLI fixes (`FailureCause.needsCLIUpdate`: ssh's
  `unix_listener: … too long for Unix domain socket`, an older CLI's
  connection socket under a long home folder) adds "Update the CLI", which
  opens Settings → About through `\.dmOpenCLIUpdate` (set at the root);
  Stats' banner offers it too.
- Jobs and age (`DMJobCard.swift`, `DMAgeLabel.swift`): `DMJobCard` for a job
  that runs in named steps and ends in a result to act on (same surface as
  `DMToastCard`, `.dmToastChrome()`); `DMAgeLabel` says how old cached data
  is, only once it is old enough to matter.
- Commands (`DMCommandBlock.swift`): `DMCommandBlock` for shell commands to
  select or copy (one or more lines, one Copy button); `DMCopyButton` alone.
- Logs (`DMLogView.swift`): `DMLogView` for a program's output as it comes
  (monospaced, colour codes out via `LogText`, follows the last line,
  Expand, Copy log; `fills` on a run screen). Every streamed output uses it.
- `DMReportBugButton`: opens a prefilled, redacted GitHub issue (`BugReport`)
  in the browser; every failure panel carries one.
- `DMChoiceCard(locked:)`: checked and never toggled (essentials).
- Fields (`DMFields.swift`): `DMSearchField` (magnifier + borderless field +
  trailing slot, optional focus binding); `.dmField()` for a text input on a
  dark surface.
- Surfaces (`DMSurfaces.swift`): `.dmGlass(radius:)` / `.dmGlass(in:)` for frosted
  cards, palettes, toasts; `.dmSurface(_:radius:)` for any filled shape with a
  hairline edge; `DMKeyCap`; `DMChip`.
- Rows and sections (`DMComponents.swift`): `DMRow`, `DMRowBackground`
  (radius and selected colour are parameters), `DMSection`, `DMSectionLabel`,
  `DMSectionValue`, `DMTableRow` (striped, hover-lit table row), `DMHairline`,
  `DMPill` (a status), `DMKindLabel` (a kind: one calm style, no colour per kind),
  `DMPRStateIcon` (a PR's open/draft/merged/closed glyph), `DMProgressBar`,
  `DMStatBubble`, `DMToastCard`; `DMTabStrip` (`grouped: true` for a segmented
  second level), `FlowLayout`.

Rules:
- **No fixed points in components; use tokens.** A padding, frame, stack
  spacing, radius or width in `Components/` comes from `DMMetrics`, so a bigger
  text size grows the box with the text instead of spilling out of it.
  `DMFixedPointsGuardTests` fails on a new literal (0 and 1-point hairlines
  are allowed). A component parameter is in points at 100%, like a `.dm(_:)`
  font size, and the component scales it: never pass it `m.…`. Screens use
  `m.…` too; a `static` helper with no environment reads `DMMetrics.current`.
  `DMComponentsFitTests` draws each component at 80/100/130/160% and fails when
  it spills out of its frame or stops growing with the text: add a new
  component there.
- Never hand-roll `.buttonStyle(.plain)` + `Image` + `.foregroundStyle` +
  `.frame` + `.contentShape` for an icon button: that is `DMIconButton`.
  `.buttonStyle(.plain)` stays only for a button whose label is a whole row or
  panel.
- Never write `.background(.ultraThinMaterial, in:)` + a stroke overlay: that is
  `.dmGlass`.
- `DMComponentsRenderTests` renders a gallery of every component; add a new
  component to it. `DEVMACHINE_RENDER=1 swift test --filter DMComponentsRenderTests`
  writes `/tmp/devmachine-components.png` to look at.
- `HarnessUsageKit` never imports app components (it depends only on
  Foundation/SwiftUI/Charts); it keeps its own small styles.
- No third-party UI kit (e.g. shadcn ports): they bring a web look, blur-heavy
  overlays and their own window/hosting code, which clash with the hard UI rules
  below.
- **PainelKit is the one exception, for widget marks only.** The value,
  metric, data and control widgets draw their numbers, arc gauge, rings,
  meters, status glyphs, sparklines, charts, uptime strip, chip grid,
  heatmap, log lines and switch with PainelKit, inside the app's own card and
  header. Every view that uses it ends in `.painelHosted(m)` (`PainelBridge`):
  the theme being drawn becomes the `PainelTheme`, the text size its unit,
  its words English and its numbers POSIX. Never let a PainelKit view pick
  its own theme, and pass a chart the view's own `format` where it takes one.
  A big number is `PainelBigValue(minimumScale: 0.4)`, so a long one shrinks
  instead of being cut. What PainelKit draws differently stays the app's:
  the log view filters raw lines by regex and hands `PainelLogViewer` the
  kept lines with `filterable: false` and their matches as `marks`; the
  status grid keeps its own dense cells and uses `PainelChipGrid` only when
  the cells are wide enough to carry names; a button to hold keeps the app's
  tile.
- **`painel.*` views.** Every other PainelKit component is a view kind of
  its own (`PainelViews`, engine 1.10), each in the family of an older view
  whose fields, source and history it reads (`PainelViews.family(of:)`), so
  every rule that names a kind asks for its family. `PainelWidgetView` draws
  them; `delta-card`, `metric-card` and `provider-card` are cards already and
  draw without the app's card. The editor offers them as "Drawn as" for the
  template of their family, and the gallery lists them under PainelKit. A
  painel view never grows and never scrolls: a list shows the rows that fit
  and how many more there are. Snapshot galleries set `.painelStill()` so
  rings and charts draw at their value, not at the start of their entrance.

## Themes
Every colour and corner radius the app draws comes from the active theme.
Three ship with the app (`app/obsidian`, the default; `app/daylight`, light;
`app/campfire`, warm dark) and a Devmachine package can carry more. The format
(`themes/<name>.yml`, `format: 1`) is the CLI's: `docs/reference/theme-format.md`
there is the reference.

- **Never write a colour in a view.** No `.white`, `.black`, `.orange`,
  `Color(hex:)`, `Color(red:…)`, `NSColor(srgbRed:…)`, `Color.accentColor`,
  `.secondary`, and no fixed `\.colorScheme`. Use a token:
  - surfaces: `dmContentBg`, `dmSidebarBg`, `dmRaised` (an opaque card or
    composer), `dmInset` (a code block, a log, a well), `dmGlassTint` (only
    through `.dmGlass`);
  - text: `dmInk` (strongest), `dmRowText` (body), `dmMuted` (secondary);
  - tints over a surface: `dmHover`, `dmSelection`, `dmActive`, `dmStripe`,
    `dmBand`, `dmSkeleton`, `dmDivider`, `dmStroke`;
  - `Color.dmInk.opacity(x)` where you would have written
    `Color.white.opacity(x)`, and `Color.dmShade.opacity(x)` for a shadow or
    a scrim (never as a fill text sits on);
  - accent: `dmAccent` with `dmOnAccent` on it, `dmLink`;
  - status: `dmSuccess`, `dmWarning`, `dmDanger`, `dmCaution`, `dmInfo`,
    `dmSpecial`, `dmCode`; a destructive button is `dmDangerFill` with
    `dmOnDanger`;
  - on the wallpaper, with no card under the text: `dmOnWallpaper`;
  - text on a status fill or on the island: `Color.dmText(on: .warning)`,
    which picks whichever of ink and content reads best in that theme.
  `ThemeColorGuardTests` fails on a literal. The files it lets through are
  listed there with the reason (wallpaper artwork, demo frames, a colour a
  widget's own data carries); do not add a view to that list.
- **Never keep a token in a `static let`** (or any value built once): it
  would hold the colour of the theme drawn when it was first read. Write
  `static var name: Color { Color.dmLink }`. A registry entry stores the
  token (`ThemeColorToken`), not the colour, as `HarnessDescriptor.colorToken`
  does. The same test fails on it.
- **Adding a token.** Only when no existing one fits, because it changes
  the file format every theme author writes. Add the case to
  `ThemeColorToken` (Core, `Themes/ThemeFormat.swift`), the accessor to
  `Theme.swift`, the colour to the three files in
  `Sources/DevmachineCore/Themes/BuiltIn/`, and the same name to the CLI
  (`internal/themes/contract.go`, its three copies of the built-in files and
  its docs). Then copy the CLI's `internal/themes/testdata/contract.json`
  and `themes-list.json` over `Tests/DevmachineCoreTests/Fixtures/
  theme-contract-1.json` and `themes-list-format-1.json`:
  `ThemeContractTests` and `ThemeCatalogTests` fail until both sides agree.
  A new required colour is a new `format`, since older theme files lack it.
- **The built-in themes are theme files**, read through `ThemeReader` like a
  package's (`BuiltInThemes`, resources of `DevmachineCore`; the packaged app
  carries `DevmachineApp_DevmachineCore.bundle` in Contents/Resources, found
  by `BuiltInThemes.candidateDirectories`, never through `Bundle.module`,
  which crashes a shipped app). There is no second copy of
  their colours in code. Change a value there, copy the file to the CLI's
  `internal/themes/testdata/builtin/`, regenerate its golden list
  (`UPDATE_GOLDEN=1 go test ./internal/themes`) and copy it back.
- **Contrast.** Every theme keeps text at WCAG AA: `ThemeContrast.rules`
  (4.5 for text, ink, muted and link on the surfaces, 3 for status colours),
  enforced by `ThemeReader` and by `devmachine themes validate`.
  `ThemeContrastTests` holds the built-ins to more: hovered and selected
  rows, the terminal palette, code.
- **How a change reaches the screen** (`ThemeRuntime`, `ThemeStore`). A
  token read goes through an `ObservationRegistrar`, so a SwiftUI body that
  read one is drawn again. `DMMetrics` also carries the theme's revision, so
  every view that reads `\.dmMetrics` is redrawn, including a `Canvas`
  closure Observation cannot see. AppKit code listens to
  `ThemeRuntime.didChange` (the file viewer highlights again); a terminal
  pane is rebuilt because `TerminalPaneView` reads the theme's id.
  `NSApp.appearance` follows the theme's `appearance`, so native controls,
  materials, menus and alerts are dark or light with it; each window root
  takes `.dmThemed()` for the tint. A new hand-built window or panel root
  takes `.dmThemed()` too.
- **Choosing.** Settings → Appearance → Theme (`ThemeSettingsView`). A pick
  is drawn at once as a preview and kept by Save, like the text size
  (`AppSettings.theme`, `<package>/<name>`).
- **Package themes fail open.** `ThemeStore` reads
  `devmachine themes list --format json`. No CLI, a CLI with no `themes`
  command, a failed run or output the app cannot read all mean "only the
  built-in themes", with a log line and never an error card. A theme the
  app's own check refuses is left out and listed under the grid. A package
  cannot be named `app`.
- **A picked theme that disappears** draws the default and stays saved, so
  it returns with its package (`ThemeSelection`). The last package theme
  drawn is remembered (`UserDefaults` key `rememberedTheme`) so the next
  launch opens in it before the catalog is read; it is forgotten only once
  the catalog was read without it.
- **What a theme does not change:** the wallpaper a person picked (a photo,
  a named gradient, the painted landscape are artwork; the theme gives the
  dim over it, the text on it and the gradient shown with no photo), the
  colour a widget's own data carries, and macOS's window buttons in demo
  frames.
- **Terminal and code.** A theme's `terminal` block sets the terminal's
  foreground, background, cursor, selection and the 16 ANSI colours
  (`TerminalColors`); without one the terminal takes the content and text
  colours and SwiftTerm's palette. `syntax` colours highlighted code
  (`SyntaxColors`); without one it is highlight.js's Atom One for the
  theme's appearance. The default theme keeps the selection colour the zsh
  package gives tmux's copy mode.
- `HarnessUsageKit` cannot read the tokens; `ThemeStore` hands it
  `HarnessUsageColors` on every change.
- `DEVMACHINE_RENDER=1 swift test --filter DMComponentsRenderTests` also
  writes `/tmp/devmachine-components-<theme>.png`, the gallery in each
  built-in theme: look at all three after touching a component's colours.

## Hard UI rules
- **Few lines.** The owner reads a screen full of dividers as noise. Areas
  are separated by spacing first, then by a faint tint (`Color.dmBand`,
  `Color.dmHover`); tables have no outer border and no line between rows
  (`DMTableRow`); tab rows are pills, never underlined. A line is the last
  resort, drawn with `DMHairline`, and at most one per area.
- **A gesture lives only as long as the view it is attached to.** While a drag
  is held, never reorder views (`ForEach` order) or remove the view that holds
  it. Lift the dragged item with `.zIndex` and keep drag chrome alive with
  `@GestureState` (the Home canvas does this).
- **Never put a `Divider` inside a `ZStack`** — it becomes horizontal and greedy.
  Use `Rectangle().frame(width:1)` / `.frame(height:1)`.
- Numbers shown to the user go through `Text(verbatim:)` with explicit formatting.
  Never `Text("\(intValue)")` — SwiftUI localizes it (pt-BR renders `5.182`,
  `740,31M`). This bug already shipped once; don't repeat it.
- A central page must fill the center (`.frame(maxWidth:.infinity, maxHeight:.infinity)`),
  never float at intrinsic size. Its content uses the whole width too: no
  `maxWidth` cap on a page body (Settings had one, and the owner asked twice
  for it to reach the edge).
- **A running job is a `BGTask` card, never a strip inside a layout.** Whatever
  the app is doing — the workspace sweep, deleting sessions, sending an image,
  adding a subdomain — registers through `AppModel.beginTask/bumpTask/setTask/
  finishTask` and is drawn by `DMToastCard` in the bottom-right stack. A strip
  that appears and disappears inside a `VStack` has no fixed height, so it
  pushes everything below it down and back on every tick; the sidebar's old
  "Connecting…" bar did that on every 60s sweep. A job counted in bytes sets
  `showsCount = false` (the bar alone); while its size is unknown (a folder
  download, packed as it travels) it keeps `total` 0 and puts the bytes so
  far in `detail` (`BGTask.showBytes`). One that ends at once uses
  `dropTask` so it does not blink a finished card. The small
  `ProgressView().controlSize(.small)` inside a panel stays what it is: that
  panel loading its own content, not a job. A `devmachine` run against a
  machine is a machine job instead (see Machine jobs). A widget's own poll is the
  exception: it is the widget's content (see Home widgets).
- **A sheet dims the window under it, corner cards included.** A sheet open
  while a job runs (New scheduled task setting up a workspace) draws the
  cards over itself with `.showsProgressCards()`; the corner leaves them
  out while `sheetsShowingProgress` is above zero.
- **`.clipped()` / `.clipShape` do NOT clip hit-testing.** A `scaledToFill` image
  overflows its container and its invisible overflow still swallows clicks over
  neighboring views (this once killed the sidebar's right edge for a whole day).
  Every decorative full-bleed view (wallpaper, gradients, shadows) gets
  `.allowsHitTesting(false)`. Never rely on clipping to contain hit regions.
- SwiftUI `Button` + `.contextMenu` on the same view in a `ScrollView` fires
  once then goes stale on macOS. Rows use `.onTapGesture` (modifiers via
  `NSEvent.modifierFlags`) + `.contentShape(Rectangle())` + `.contextMenu`.
- Never `makeFirstResponder` on an embedded AppKit view (terminal) during mount —
  it steals focus from SwiftUI and makes sidebar clicks flaky. Focus is
  request-driven instead: an explicit user action (opening or stacking a session)
  calls `TerminalRegistry.requestFocus(_:)`, and the pane hands the request back
  on the next runloop once the view is in a key window (`viewDidAttach`).
- When clicks die "in a region" and nothing looks wrong: dump the AppKit
  hierarchy + `hitTest` from inside the app (walk `window.contentView.superview`,
  log class/frame per view). A platform view wider than its container is the tell.

## Window toolbar
- The main window keeps a unified toolbar (`.windowToolbarStyle(.unified(showsTitle: false))`)
  only for its height: macOS then places the window buttons with more room.
  Never move them by hand. The bar is see-through (`titlebarAppearsTransparent`,
  set by `WindowButtonsReader`), so each mode's own surface runs up under it
  and Home's wallpaper reaches the top edge.
- The sidebar toggle (`SidebarToggleButton`, ⌘B) is drawn over the band, on
  the window buttons' line, read from where macOS put them
  (`WindowButtonsReader`): at the sidebar's right edge while it is open, right
  after the buttons while it is closed (`SidebarTogglePlacement`). A toolbar
  item cannot follow the sidebar's edge.
- The sidebars run under the band. Their title row keeps the same space under
  the window buttons as the New row keeps before the list
  (`SidebarHeaderSpacing.blockGap`; change that one constant and both move). The `.clipped()` sidebar takes
  `SidebarUnderTitlebar` outside the clip, or the header is cut off. A
  terminal starts below the band only while the sidebar is closed; Home always
  runs under it.
- The window server drags the window from any part of the band that no view
  claims, before the app sees the click, so a terminal line under the band
  moved the window instead of selecting. `SelectingTerminalView` claims its
  bounds through AppKit's private `_opaqueRectForWindowMoveWhenInTitlebar`
  (NSButton does the same; there is no public API). Moving the terminal
  below the band instead left an empty strip and was rejected.
- A SwiftUI control under the band never gets its tap, so the tab strip's
  chips did nothing. Two things take the click first: the window server
  (any spot no AppKit view claims drags the window) and, inside the app, the
  toolbar's `NSToolbarView`, which sits over the content and is what a click
  in the band hits. It passes a click on only to the claimed spots it knew
  when it last measured them, so a tab opened later stayed dead until the
  terminal was touched. A control under the band takes `.titlebarClick`
  (`TitlebarClickTarget`): an NSView over it that claims its bounds, gets the
  press from `TitlebarClickRouter` (a local event monitor) and runs the
  action itself on release, with a right-click menu. Forwarding the press to
  SwiftUI's hosting view was tried and the tap never fired. Claim the
  controls, not the whole strip, so its empty part still drags.
- **Full screen hides the toolbar** (`WindowButtonsReader`, on will-enter;
  shown again on will-exit). A visible toolbar stays on screen there as an
  opaque grey band that pushes every column down. The window buttons then live
  in the title bar's own window, so their converted place means nothing: the
  reader keeps the windowed place (`SidebarHeaderSpacing.fallbackButtons` when
  the window opened in full screen), or the sidebar header, its list and the
  context tabs drop to the middle of the screen.
- Demo frames capture the window's frame view (`SnapshotChrome.capturedView`);
  the window buttons come out grey (the window is never key) and are painted
  again where the window put them (`SnapshotChrome.measure`).

## Scroll bars
- The app always uses the thin overlay scroll bar that shows only while
  scrolling, in every window: `ScrollBarStyle.apply()` runs first in the app's
  `init`, before any window exists, and puts `AppleShowScrollBars =
  WhenScrolling` in the argument domain. That domain ranks above the system's,
  so it wins at launch and after every System Settings change or mouse
  plug-in (AppKit re-reads the same key). No view sets a scroller style.
- `DEVMACHINE_DEMO_SCROLL_BARS=Always` registers "Always" below it, standing
  in for that System Settings choice; `DEVMACHINE_DEMO_WALK=scroll-bars`
  renders views that scroll (Code, the Files tab, the Files window, the file
  viewer, Settings, Chats) to check that none draws a track.

## Right panel
- The context panel (Context, Preview, Files, Git) runs under the
  see-through title bar like the sidebars (`SidebarUnderTitlebar`); its tab
  row is centred on the window buttons' line (`\.titleLine`, from
  `SidebarHeaderSpacing.line(buttons:)`), the same line as the sidebar
  toggle. The collapsed strip's icon sits on that line too.
- **With floating panels, Preview, Files and Git sit on the Context tab's
  cards** (`.dmContextCard()`, the stack's own `StackCard`, with a
  `DMSectionTile` before the title). The joined panel is the old code path,
  untouched: a new look goes behind `\.floatingPanels`.
- **The Files tab reads git only while panels float** (the letters beside
  the files, `FileTreeChanges`), through a `GitStore` of its own: sharing
  the Git tab's let one tab's `onDisappear` stop the other's read.

## Interface font
- With floating panels on, `Font.dm` draws in Geist and Geist Mono (`Resources/Fonts`, SIL Open Font License), registered by `DMFontFiles`; without the files, or with panels off, it is the system font. Never name a font family in a view.
