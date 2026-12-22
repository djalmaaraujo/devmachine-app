# Home: layout and widgets

Part of the devmachine-app guidelines. `CLAUDE.md` is the index and
holds the rules that apply everywhere; this file is binding for its area.

## Home layout
- **The default Home board is laid out for the canvas it opens on**
  (`DefaultBoard.make(harnesses:canvasWidth:machines:)`). `HomeCanvasView`
  opens the board only once the canvas has a width, so a missing `home.yml`
  is written for the real window; 1280 is the fallback. Every machine sits
  side by side in one row at the top (sized from `MachineStatsCard.width` and
  `MachinesWidgetView`'s spacing, for the machine count `StatsStore` knows, 3
  when none), one `devmachine-app/usage` per enabled harness under it (two
  across from two harnesses, 336-480 wide), and on the right edge a 336-416
  column with the clock and the summary pill under it. Machines, usage and
  the summary are `size: auto` (no `h` in their frame): they are as tall as
  their content. `DefaultBoard.layout` also gives the height it reserved for
  each one (machines: its rows; usage: 600, because the full card with a
  typical snapshot measures 591 at any width; summary: 160) so the rows under
  them are spaced; those heights only space the stored `y`, and the push-down
  (below) fixes any overrun on screen. The clock stays fixed. The pill sits at
  the top of its widget so it reads as part of the clock.
  `DefaultHomeBoardTests` pins the frames; `DefaultHomeBoardFitTests` draws the
  real cards against the reserved heights. The `HomeLayout` notes below
  describe the pre-widget view.
- **`HomeLayout.plan` decides from Home's width alone**; showing or hiding
  the sidebar only changes that width. The clock sits in the middle of all of
  Home when, there, it still clears the cards column by the gap
  (`HomeClockPlacement`, Core, with the clock's width estimated at 2.8 times
  its scaled point size); otherwise in the middle of the column beside the
  cards. Its height never changes: it is laid across the same row.
- **The button that reopens a collapsed sidebar floats over the centre**, so
  Home moves its cards (stacked: everything) down until they start below it
  plus a gap (`FloatingButtonClearance`, Core). ContentView measures the
  button in its `window` coordinate space and hands it down as
  `\.collapsedSidebarButtonFrame` (nil while the sidebar shows); HomeView
  measures itself in the same space. It once covered the first card's name.

## Several Homes (`HomePage`, `HomePages`, `HomePageDots`)
- **The first Home is `boards/home.yml`; every other is
  `boards/home/<name>.yml`, with `surface: home`.** The file name is the
  page's name on screen. The contract and the board format did not change:
  the CLI edits a page other than the first with `--page` (from v0.19.0);
  with an older CLI only the app does.
- **The disk is the list.** Every `.yml` in `boards/home/` is a page,
  whatever its name; a name the app makes is lower-case letters, digits and
  `-`, at most 32 (`HomePages.slug`), and never `home`.
  `Application Support/Devmachine/home-pages.json` (`HomePagesFile`) keeps
  only the order and the current page; a page it does not list goes last, a
  listed page with no file is dropped. Nothing is kept in demo mode or under
  XCTest.
- **A page seen stays open; only the current one runs.** Every page shown
  since launch keeps its `BoardStore`, its watcher, its own
  `WidgetSourceController` and its drawn canvas (`openPages`,
  `store(for:)`, `sources(for:)`), a canvas width off screen. Turning the
  page slides to what is already there: nothing is fetched or drawn again,
  and a web page is not loaded again. A page that is not current reports
  every widget as off screen (`isCurrent`), so its polls and streams stop and
  its last values stay; a web widget does not reload there
  (`\.homePageIsCurrent`). Only the current page sets the runtime driver's
  jobs. `show(_:)` flushes the page it leaves. Sparkline history is kept
  under the page's id (`keepHistory(under:)`); the first page keeps `home`.
- **A web view with `border: false` is the page alone** (contract field of
  `web`, default true): no card, no title row, the page to the edges of its
  frame. The hover handle still moves it. The editor has the toggle.
- **Only the first page gets the default board and `places`.** A new page is
  an empty board. The gallery, the editor and reset act on the current page.
- **A page whose file is gone is left without a flush**
  (`leaveAMissingPage`): a pending write would bring the file back.
- **Delete moves the file to the Trash**, after asking. The first page is
  never renamed, moved or deleted.
- **Turning the page**: the dots under Home (44 pt targets, "+" makes a
  page, right click renames, moves and deletes), a sideways drag of 60 pt
  that did not move or resize a widget, a two-finger scroll of 80 pt
  (`ScrollSwipeReader`, which never takes the event), ⌃⌘← and ⌃⌘→, and the
  palette. `HomeSwipe.step` decides; there is no wrap at either end.

## Home widgets
- **Home is `<config>/boards/home.yml`, nothing else** (and the pages above). `<config>` is what
  `devmachine --format json config path` answers (`DevmachineCLI.configPath()`,
  called by `HomeBoardController.start()` off the main thread; it honours
  `DEVMACHINE_CONFIG`), never `AppSettings.opsRepoPath`.
  The app, `devmachine widgets add/remove` and agents edit the same file.
  `BoardStore` reloads it on every change. The app never creates the config
  folder: with no folder, nothing is written.
- **The CLI writes by rename, so `BoardFileWatcher` watches the `boards/`
  folder.** A watch on the file alone goes blind after the first CLI write,
  because the rename swaps the inode. The file is watched too, for editors that
  write in place. Bursts settle for 150 ms, so one save is one reload.
- **What is on disk wins.** A write waits 300 ms (`BoardStore.writeDelay`) and
  is dropped when the file changed since the store last read it: the CLI's
  edit replaces the app's pending one. An invalid file keeps the last good
  layout on screen, the banner names the line, and nothing is written until it
  is valid again: someone is fixing it by hand. An edit still waiting when the
  file turns invalid is dropped, and the last good layout comes back. Reset is
  the one write allowed then: it saves `home.yml.bak` first. With no config
  folder it writes nothing, keeps the placements and shows an error.
- **A failed `widget-placements.json` save is not silent.** The placement
  stays in memory, the error goes to the `widgets` log and to
  `HomeBoardController.placementsError`; the next good save clears it. If the
  CLI's config path is unknown at launch, the next reload asks again.
- **Yams reads, our code writes.** Three writers produce the file (the app, the
  CLI, a person or agent), so the reader must accept any YAML style. A
  hand-made parser would call valid files invalid, and that blocks every write.
  The writer (`BoardCodec.encode`) stays ours because the spec fixes the key
  order and the flow-style `frame`. It quotes text with the rules in
  `YAMLScalarStyle.swift`, kept compatible with the CLI's `yaml.v3`. Cross-writer
  tests guard that: change the quoting and they fail.
- **The golden fixture is the CLI's file.**
  `Tests/DevmachineCoreTests/Fixtures/widget-contract-1.10.json` must stay
  byte-identical to `internal/widgets/testdata/contract.json` in the CLI repo.
  Change one, copy it to the other. `widgets schema --json` prints the same
  document re-indented, so the live test compares it as sorted-key JSON.
- **A view measures its box back with `DMMetrics.base`, never `x / m.pt(1)`.**
  `pt` snaps to half points, so `m.pt(1)` is 1 at 110% and 1.5 at 125%: a
  layout made from it was drawn 10% wider than its card (the grid's last
  column over the border), or a sixth narrower. Parts laid side by side in a
  box are drawn with `m.fit`, which snaps down, so their widths never add up
  to more than it. A count of rows, or a threshold for showing controls,
  takes `m.room` instead: rows do not shrink in step below 100%, so there it
  is the box as it is. A source card also clips its content to its rounded shape
  (`SourceWidgetContent.card`): a last line of defence, not the layout.
  `MetricWidgetViewsTests` draws the grid and the heatmap alone, with no card
  to clip them, at every step of the text size slider; the preset fit tests
  only ever ran at 100%.
- **Frames are points at 100% text size** (`CanvasLayout`). The canvas
  multiplies by the text scale to draw and divides to store, so the file reads
  the same at any setting. A window smaller than the layout moves widgets in on
  screen only.
- **A widget is never lost** (`CanvasBounds`, Core). Every widget is drawn
  fully inside the canvas when it fits, else pinned top-left so its top
  shows; push-down stops where the top 44 pt (`CanvasBounds.grab`) is still
  on screen. A drag stays on the canvas, a resize stops at its edge. Every
  widget is drawn and resized at least to its declared minimum raised to
  160x80 (`CanvasBounds.floor`; a growing view only to 44 high), placeholders
  and failed cards included. Clamping is display only: the file changes only
  on a move or resize, so a window that shrinks and grows back shows the
  saved layout, and an old file with a widget far off screen draws it in view.
- **While a widget is held, the canvas shows where it can go**: a dashed
  edge around the whole canvas, which is the limit of a drop, and a solid
  edge around the held widget at the frame it would take. Both go away on
  release (`BoardCanvasLayer.guides`).
- **The top 44 pt of a card drags it** (`WidgetChromeLayout.moveStrip`), on
  any content, error and placeholder cards included; buttons in that strip
  still win their clicks. The hover handle's grip and ⋯ are 44 pt high too.
  A web page eats its own mouse events, so over a web widget only the handle
  drags.
- **A stored `x` is a place on Home with the sidebar open**
  (`CanvasLayout.aligned`). With the sidebar hidden the canvas is wider, and
  `HomeCanvasView` draws each widget from the sidebar-open width to the real
  one: widgets that touch (8 pt or less apart) move as one group, a group
  within the margin (24 pt) of an edge stays at that edge, any other keeps its
  share of the free space between the margins (a centred group stays centred).
  The rule is its own inverse when the groups are the same, so a drop with the
  sidebar hidden aligns back from where the widgets are drawn, before clamping
  and push-down, and stores the x of the dropped widget's whole group: a widget
  dropped beside a group joins it, and the group keeps its place on screen.
  With the sidebar open nothing moves.
  The file format did not change: the CLI rejects unknown keys in a board.
- **A widget is as tall as what it shows (engine 1.7).** A view with
  `"grows": true` in the contract (summary, machines, harness usage, text,
  number, status, list, markdown, uptime, top, agent approvals, agent sessions, scheduled tasks, pull request checks) has a natural height; the others (clock,
  gauge, sparkline, stat, progress, grid, timeseries, heatmap, log, web, terminal, pull-requests panel, usage panel, agent usage summary, quick prompt) do not.
  The rules are `CanvasLayout`, pure and tested:
  - `size: auto` on Home, with `frame: {x, y, w}` and no `h` (`BoardWidget.isAuto`;
    `frame.h` is 0 in memory, and the encoder writes nothing). A written `h` next
    to `auto` is read and dropped. Without `auto`, `h` is required
    (`<id>: frame needs h unless size is auto`); `auto` on a view that does not
    grow is refused with the sidebar's own message (`BoardCodec` for an inline
    widget, `WidgetResolution` for a typed one).
  - Drawn height = `auto ? content : min(content, max(h, 40))`
    (`drawnHeight`). A stored `h` on a growing view is a **cap**, never a
    floor: an old `custom` 160 pt summary draws at its pill. A growing view has
    no preset height minimum (one `stack_row`, 40 pt, when set by hand); its
    minimum width is the smallest preset width. Other views keep today's minimum.
  - The content height is measured by the view, not guessed. `WidgetChromeView`
    draws an `auto` widget with `hugs: true` (every growing view then reports
    its natural height: no `maxHeight: .infinity`, no `ScrollView`, no
    `GeometryReader`; machines draw every card, list every row) and reads its
    size with `onGeometryChange`. A widget with a cap draws in its box as
    before and keeps an invisible hugging copy only to learn the content
    height. `HomeCanvasView` stores the measure per id in board points; it is
    never written to the file. **Never give a hugging view `size.height`:** it
    would feed the last height back as the next offer and the widget could
    never grow.
  - **Push-down is display only** (`CanvasLayout.pushedDown`). Widgets are
    taken by stored `y`, then `x`; a widget's drawn `y` is `max(stored y,
    drawn bottom + 8 of every earlier widget whose columns overlap)`. It never
    pulls up, and stored frames do not change until the person moves the
    widget. A widget dragged is not pushed while it is held.
  - **Resize**: width as before; for a growing view the stored `h` is the
    height drawn at release, `min(dragged, content)`; within one snap (8 pt) of
    the content the entry becomes `size: auto` (`resizedGrowing`).
    The "..." Size picker lists Auto first for a growing view.
  - **Reset size** ("..." menu, and a double-click on the resize corner)
    returns a growing widget to `auto` at the width of its `default_size`, a
    fixed one to its `default_size` preset (`CanvasLayout.reset`,
    `HomeBoardController.resetSize`).
  - New widgets (gallery, `WidgetPlacer.newInstance`, inline
    `InlineEntryPlacement`) and the default board are `auto` for a growing
    view. The spot search cannot measure, so an `auto` widget occupies the
    height of its `default_size` (inline: 160), as the CLI's `widgets add`
    does.
  - `ImageRenderer` does not lay out a `ScrollView`, so the natural-height
    tests (`WidgetAutoHeightFitTests`, `DMFitCheck`) draw the `hugs: true`
    views, which have none.
- **Home is never blank while it has no catalog** (`HomeCatalogNotice`): a
  first read shows "Fetching the packages release…" (`DMStatusView`), and a
  network failure is read again on `RetryPolicy.downloads` while it stays
  `.loading`, even when no board waits for the catalog. Only then the
  "Could not fetch packages" card with Retry. A failure that is not the
  network's (no CLI) shows the card at once and is not retried, so an app
  without the CLI stays quiet.
- **A widget's meaning comes from the CLI catalog** (`widgets list --format
  json`, `WidgetCatalogStore`). The app ships no `widget.yml`. An entry the
  catalog cannot resolve keeps its place as a placeholder, so a missing
  package never loses a layout. `DemoData.widgetCatalog` is for demo
  screenshots only.
- **`places` adds a widget once.** `widget-placements.json` in Application
  Support (`WidgetPlacementsFile`) remembers it, so a removed widget does not
  come back. Placement is generic (`WidgetPlacer.place`): a widget that
  places itself and has one single-value `choice` input is placed once per
  option of its source, and the placements file keys each copy
  `<type>#<option>` (for usage: `devmachine-app/usage#claude`). A usage
  widget is placed only for a harness turned on in Settings, and never for a
  harness the board already shows (the default board's `devmachine-app/usage`
  entries, or an older `claude-code/usage` or `codex/usage` entry).
- **Stats keep their own schedule.** A widget never starts its own `stats`
  ssh; it reads `StatsStore`. Usage refreshes per harness on the widget's
  interval. A minimized widget, or one scrolled out of sight, refreshes
  nothing.
- **Compatibility fails open.** `WidgetAppManifest.current` names the CLI and
  packages release this build needs. The corner card shows only when one is
  readable and older. A `dev` CLI is never "behind". Newer releases are the
  update toasts' job, not this card's.
- Test hooks: `DEVMACHINE_CLI=<binary>` runs another CLI,
  `DEVMACHINE_WIDGET_PLACEMENTS=<file>` moves the placements file, and
  `DEVMACHINE_DEMO_BOARDS=<folder>` keeps a demo board across restarts.
- **A widget written in the board runs only after "Allow".** An inline
  `command`, `prompt` or `session` widget (the contract's `approval: true`)
  shows `WidgetApprovalCard` until the owner allows it. The decision is kept
  by SHA-256 (hex) of the canonical JSON (keys sorted, no spaces) of what
  runs, taken at run time with the area's real context
  (`ApprovalSubject.hash(for:context:)`): kind, run/script/args, shell,
  target, harness, prompt, permission mode (only when set, so older approvals stay valid), session, and for `shell: true` the `DM_` values it
  reads (only the `$DM_CONTEXT_<KEY>` the line names is exported and hashed) — never `every`, `timeout`, `mode`, `keep` or `parse`. The card and
  the stored summary read `ApprovalPrompt`, built from that same filled
  source and `DM_` values, so the owner approves exactly what the hash
  covers, never the raw templates. The runner
  checks the hash again right before every run (`SourceApprovalGate`). It
  lives in `Application Support/Devmachine/widget-approvals.json`, never in
  the config folder: whoever can write a board must not be able to approve
  it. Any change to what runs asks again; Deny pauses and keeps the widget,
  with "Allow" to change your mind. Every area keeps its own copy of the
  decisions, so a decision is merged onto what the file holds now
  (`WidgetApprovalsFile.record`, read, change, atomic write), never saved
  from the stale copy, and then announced (`WidgetApprovalsFile.didChange`,
  object = the file URL); every `WidgetSourceController` on that file
  reloads and runs what was allowed. An unreadable file means everything
  waits again. A package widget asks only when its package is third-party
  (see Package providers and third-party widgets); `url` and app providers
  never ask.
- **A value is never part of a shell line** (`ArgvBuilder`, the one place a
  widget argv or shell line is built; templates are filled once, at run
  time, with the area's real context). `shell: true` takes no templates in `run` and
  no `args`: the line reads its values as `$DM_INPUT_<NAME>` and
  `$DM_CONTEXT_<KEY>` environment variables. Without `shell`, templates go
  only in `args`, never in `run`: the program is named in `run`, found on the
  PATH here and started directly — never through `/usr/bin/env` or a shell,
  which would read a value-like word as an option or as code. Prompts run
  `claude -p -- <prompt>` and `codex exec --skip-git-repo-check -- <prompt>`
  (the `--` keeps a prompt that starts with `-` from being a flag).
- **A widget on a machine or workspace runs only through `devmachine run`**,
  with the argv of the CLI plan's Appendix B: `--machine` before `run`,
  `--workspace` after it, `--no-log`, then `--argv -- <words>` (a shell line
  is `--argv -- /usr/bin/env NAME=value … /bin/sh -c <line>`, each pair one
  word) or `--package <p> --script <s> -- <args>`, or, for a package
  provider, `--package <p> -- <command> --<key> <value> …`. `--config` is never passed:
  the process inherits `DEVMACHINE_CONFIG`. The app never opens its own ssh
  for a widget. stdin is `/dev/null`; exit 255 is "never ran" with the CLI's
  last `error:` line; exit 1 with `unknown flag` and no stdout asks for a
  newer CLI. `target: local` runs on this Mac in the home folder, with the
  known tool folders added to PATH (`LocalPATH`), `/bin/sh -c` for
  `shell: true`.
- **Home's polls follow a count of canvases** (`MountCount`, Core;
  `HomeBoardController.canvasAppeared`/`canvasDisappeared`). Home can move to
  its own window (see `ui.md`), and the window it leaves may unmount its
  canvas after the other mounted: a plain start and stop left the new canvas
  with no polls. In its own window Home is always on screen, so it polls
  while the main window shows a session. There, `referenceWidth` is the
  canvas width: no sidebar is beside it.
- **One run in flight per widget; polls only while Home is on screen.**
  `SourceSchedule` runs a poll on its interval (floors: command and url 5s,
  session 2s, prompt 15m; prompt defaults to manual), a manual widget only on
  ▶, and a stream only while it is on screen and not minimized. Hiding,
  minimizing or removing it, or leaving Home (`onDisappear` →
  `WidgetSourceController.stop()`), sends SIGTERM, and that exit is never
  shown. A stream that ends on its own waits for ▶. A timeout or more than
  1 MB of output ends the process; the last good value stays with the error
  beside it. Demo mode never runs a source; a demo walk may give a widget
  an invented answer to draw instead (`DemoWidgetSeed`, see `testing.md`),
  which is no approval and is ignored outside demo mode.
- **A widget poll is not a machine job.** It draws in its own card and never
  registers a `BGTask` or a `MachineJobCenter` job (unlike sync, Prepare and
  the other runs against a machine).
- **Session widgets read, never type.** A remote session is
  `tmux capture-pane -p -e`, a local one `zmx history <session> --vt`; the
  terminal view is a parsed `AttributedString`, not a SwiftTerm view. A click
  selects the session (workspace or local); a machine's admin session is not
  clickable.
- **Web widgets** share one non-persistent `WKWebsiteDataStore` for the app
  run (not the preview browser's), allow http(s) in the main frame only, open
  no popups, and reload on `every` only while the view exists. The address
  comes from `URLSourceRunner.address(of:context:)`, the fill a `url` fetch
  uses; one that is not http(s) shows its error in the card, never a blank page.
- **Control widgets are a tile to press, not an output to read**
  (`ControlViews`, Core; `ControlWidgetViews.swift`). The whole card is the
  control, so it draws no title row: `SourceWidgetContent` hands a control
  view to `ControlWidgetView` instead of the card. Home also lives on a
  touch display, so a control never depends on hover and every target is at
  least 44 pt (`ControlTileLayout.touchTarget`). `ControlTileLayout` (Core)
  decides the look from the frame alone: icon and words side by side under
  120 pt on either side (the 160x80 minimum), stacked and growing with the
  frame above it, capped at a 96 pt icon. Colours are `Color.dm*` and
  `WidgetLevelColor` only. A tile shows its last run in the top corner
  (`TileStatus`, Core): a spinner while it runs, a check for 3 s after a
  success, and a warning that stays after a failure; pressing the warning
  opens the error (`DMErrorStateView` in a popover, with Try again).
  `icon` is an SF Symbol name; a name the system does not have draws the
  view's own icon (`ControlSymbol`). `label` defaults to the title.
  - **`button`** sits on a `command` source with `every: manual` and runs it
    on a press, through the same `runNow`, runner and approval as ▶. Any
    other schedule, or a stream, is refused by the reader. The first line of
    the answer shows under the label when the tile is at least 150 pt high.
  - **`hold: true` makes a button fire only after a 1 s hold**
    (`HoldToConfirm`, Core), for a command that ends or removes something.
    The tile fills from the left as the hold goes on and says "Hold to
    run" at every size; letting go early runs nothing. It is a field, not a
    second view kind. `hold` is in the approval hash (only when true, so
    older approvals stay valid): an edit that drops it from an approved
    button asks again. Icon and label never ask again.
  - **`toggle`** reads on or off from its source (text, number or JSON
    with `value`; `is_on` is a status rule, and with none the words `on`,
    `true`, `yes`, `1` or a number above 0 read as on:
    `ToggleModel.isOn`) and a press runs `turn_on` or `turn_off`, whichever
    leaves the state shown. Before the first answer a press reads the state
    instead of guessing. The key is `is_on`, never `on`: YAML 1.1 reads a
    bare `on` as true.
  - **`buttons`** is several buttons in one card, over `source: {kind:
    none}`: a source that reads nothing, because the view only acts. Each
    button has `label` (required), `icon`, `hold` and its own command
    fields; at most 12. `ButtonGridLayout` (Core) picks the columns that
    give the largest cells unless `columns` (1-6) says; a cell is never
    under 44 pt, so a grid that does not fit scrolls. Each button shows its
    own last press. The approval's `actions` hold every button by its place,
    with its `label` and (when true) `hold`: editing one, removing one,
    reordering, relabelling or dropping a hold asks again. Icons and
    `columns` never do.
  - **`launcher`** opens something and runs nothing, over `source: {kind:
    none}`: `url` (http or https only, to the default browser, the rule a
    list item's link follows), `session` with `workspace` (selected like a
    session widget's click) or alone (a session on this Mac), or
    `workspace` alone (its sessions side by side, `openSessionGrid`).
    `LauncherTarget.read` (Core) allows one thing to open and no template.
    It has no actions, so it never asks for approval and draws in demo
    mode. `AppModel.openLauncher` is the one place a press lands; a board
    hands it down as `onLaunch` (Home, the sidebars, the menu bar popover).
  - **`slider`** sets a number through a command (`SliderModel`, Core;
    `SliderWidgetView`). Its source reads the value now, like a toggle's
    state (text that is a number, a number, or JSON with `value`), and
    `set` runs once, when the handle is let go, never while it moves.
    `min` (0), `max` (100) and `step` (1) are the view's range; the reader
    refuses `max` not above `min`, a `step` of 0 or less and a `step`
    wider than the range. **The value never enters a shell line**:
    `ArgvBuilder.command(…value:)` is the one place it is added, as
    `$DM_INPUT_VALUE` in the environment of a `shell: true` line, or as
    one more argv word after `args`. `ResolvedSource.action(_:context:
    value:)` puts it on the range and the step first
    (`SliderModel.Range.snapped`, written by `GoFloat.json`: digits, a
    point and a sign), so a value outside what was approved cannot run,
    and `set` without a value is refused. The track is a 44 pt strip at
    every size and takes a press anywhere on it; its drag is a child
    gesture, so it wins over the card's move strip, and the words above it
    still drag the card. The handle shows the chosen value until the state
    read after the press answers; a press the board did not take (no
    approval yet) puts it back after 0.6 s. VoiceOver adjusts by one
    step.
  - **`select`** is one of several named options (`SelectModel`, Core;
    `SelectWidgetView`). `options` holds 2 to 12, each a `label`, an
    optional `value` and its own command fields; its source reads which
    one is the current one. An option is the current one when the state
    reads as its `value`, else as its label, without case, and a number
    matches as a number (`1` is `1.0`); a state no option reads as marks
    none, never the nearest. Two options that read the same state are
    refused by the reader. `SelectLayout` (Core) draws the options side
    by side while each gets 44 pt and room for its words (estimated at
    7 pt a letter, since Core measures no text), else one 44 pt button
    that opens the options in a popover of 44 pt rows: a native menu's
    rows are half a touch target. The marked option is the one the state
    names after the read that follows a press, never the one pressed; the
    mark is a fill and an outline. The approval's `actions` hold every
    option by its place with its `label`, as a grid's do; an option's
    `value` only marks, so it is in no hash (`SelectTests`).
- **Dashboard views read a number at a glance** (`MetricViews`, Core;
  `MetricWidgetViews.swift`). They are value views: a card with its title
  row, over any source that gives what the view accepts. The maths is pure
  and in Core (`StatModel`); the view only draws. Colours are `Color.dm*`
  through `MetricColor`, and a colour is never the only cue: an arrow says
  which way a number moved. They came with engine 1.9, as the control
  views did.
- **`painel.*` views draw a family's data another way** (`PainelViews`,
  `PainelData`, Core; `PainelWidgetViews.swift`). Engine 1.10 added one
  kind for each PainelKit component no older view uses. Each clones its
  family's `ViewSpec` (`PainelViews.adding`) and may add a field: `labels`
  for the series views (each item's value a list), `detail` and `time` for
  the event and pipeline lists, `icon` for the cards. Parsing, history,
  approvals, the control rules and the editor ask for `view.family`, never
  the kind, so a new painel kind needs no change there. The golden contract
  is `widget-contract-1.10.json`; the CLI clones the same specs.
  - **`warn` and `crit` read in the order written** (`ThresholdLevel`):
    `warn` below `crit` means a high value is the bad one, `crit` below
    `warn` means a low one is. With neither, nothing is coloured. `gauge`
    keeps its own older rule (high is bad).
  - **`stat`** is one big number with its unit drawn smaller
    (`StatModel.split`), the change against the oldest point its history
    holds inside `window` (default 1h, 1m to 24h) as an amount and a percent
    with an arrow, and the history as a sparkline under it. `good: up | down
    | none` says which way is good news and colours the change; a change
    from 0 has no percent. With fewer than two points in the window it says
    "Collecting history…" instead of inventing a change, and the label
    names the real age of the older point ("in 12m"), never the window it
    has not filled yet. It does not grow: the chart takes the height the
    frame has (`StatLayout`: one line under 44 pt of content, value over
    change under 96, the chart above).
  - **`progress`** is a value against a goal: a ring with the percent in
    the middle (`ProgressModel`). `goal` is a number above 0, or one
    `{{json.path}}` template read out of the same answer (contract type
    `amount`); neither means 100. The ring stops at full while the percent
    stays real (150%); a goal that is 0 or less at run time draws an empty
    ring and "–", never a division by zero. `warn` and `crit` judge the
    percent, not the value, so they hold whatever the goal is. The ring is
    the accent colour while nothing judges it. It does not grow
    (`ProgressLayout`: a bar under 44 pt, the caption "3 of 8" beside the
    ring in a wide frame, inside it from 150 pt).
  - **`uptime`** is a strip of slices over `window` (default 24h, 10m to
    168h; `slices` 4 to 120, default 48) with the share of checks that
    were up (`UptimeModel`). Each run is one check: `ok` and `warn` are a
    status view's rules; with none a URL is up below 400 and anything else
    reads by `StateWords` (ok, up, running, true, a number above 0; a few
    words for a warning; the rest is down). **A run that fails is a check
    that was down**, and so is a value the view cannot pick out. The
    percent counts checks, not slices, and is cut, never rounded up, so
    "100%" means no check was down. A slice is down when half its checks
    were, a warning when any was down or a warning, empty with none.
    Slices follow the clock (`floor(time / slice)`), so a stored point is
    exactly one slice. A slice that was not all up is shorter as well as
    another colour, and a press names it in the line above ("45m ago: 1 of
    3 checks up"): no hover. The bar draws from its history alone, so
    after a failed check it stays, with the header's warning badge; only
    with no history does the error show in its place. It grows: the strip
    is 24 pt under the percent, and a cap under 44 pt of content puts the
    percent beside the strip.
  - **`grid`** is one coloured cell per item of a JSON array
    (`StatusGridModel`), with how many are up, a warning or down. `items`
    names the array (`{{json.services}}`; without it the answer is the
    array, `ItemList`), `name` and `state` read one item (defaults
    `{{item.name}}`, `{{item.state}}`), and `ok` / `warn` are status rules
    on the state; with neither, `StateWords` reads it, and an item no rule
    passes is down. The frame decides the cells (`StatusGridLayout`):
    cells at least 88 pt wide carry their name on a tint with a symbol;
    otherwise they are the largest squares that fit (64 pt at most, 10 at
    least), and a frame too small for every item at 10 pt ends in a "+N"
    count that takes three cells. A press on a cell puts its name and
    state where the counts are, and a second press brings the counts back;
    nothing depends on hover. The counts carry a shape per level, so they
    read without colour. It does not grow: the cells fill the frame, and
    under 44 pt of content the counts sit beside one block of cells.
  - **`top`** is the items of a JSON array by their number
    (`TopModel`): `value` is required and read once per item
    (`{{item.cpu}}`; for this one view `value` is an item template, not a
    `{{json.path}}`), `name` defaults to `{{item.name}}`, `sort` is `desc`
    (default), `asc` or `none`, and `limit` (1 to 50, default 5) cuts after
    sorting. Equal values keep the list's order. Each row is the name, the
    number in the view's `format` and `unit`, and a bar as long as its
    share of `max`, or of the largest row drawn. An item whose value is
    not a number is left out, never drawn as zero; when no item has one
    the card says so. `warn` and `crit` colour each row. It grows: it is
    as tall as its rows (30 pt each), and a cap draws the rows that fit
    over "+N more" (`SourceWidgetLayout.listFit`, the list view's rule);
    under one row's height it draws the first row without its bar.
  - **`timeseries`** is one value's history as a line chart with a range
    to pick: `1h`, `24h` or `7d` (`TimeSeriesRange`, `TimeSeriesModel`,
    Core; `TimeSeriesWidgetView`). `range` is where it opens; the pick is
    the view's own `@State` and is never written to the board, which the
    CLI or an agent may be editing. Points are placed by time
    (`TimeSeriesShape`), so a gap is a straight stretch as wide as the
    gap. Only the points inside the range set the scale, and the lowest,
    highest and last value are written out; "last" is what the run just
    gave. With fewer than two points it says "Collecting history…", and
    while the history reaches less far than the range the header says so
    ("12m of 24h"). It does not grow (`TimeSeriesLayout`: the value beside
    a small line under 44 pt of content, the value and "low – high" over
    the chart under 100 pt or 240 pt wide, and from there a row of three
    44 pt range buttons with the value, over the chart).
  - **`heatmap`** is activity by day from a JSON list (`HeatmapDate`,
    `HeatmapData`, `HeatmapModel`, `HeatmapLayout`, Core;
    `HeatmapWidgetView`). `items` names the array as a grid's does;
    `date` and `value` are item templates (defaults `{{item.date}}`,
    `{{item.value}}`; like `top`, `value` here is never a `{{json.path}}`).
    **This past comes from the source**: the view keeps no history. A date
    is a day (`2026-03-01`, taken as written in any time zone), an ISO
    8601 moment with or without a zone or fractions, or a Unix time in
    seconds or milliseconds, placed in `Calendar.current`; a day no
    calendar has (February 30) is not rolled into the next month, it is
    unread. An item with no value counts as 1, so a list of bare times is
    a count of events; an unread date, or a value that is there and is not
    a number, leaves the item out and the legend says "N not read"; with
    no item readable the card says so. Bins step by calendar day, never by
    86 400 s, so a 23 or 25 hour day is one cell and days run straight
    across the end of a month or a year (`HeatmapTests`). The frame
    decides the mode: one row of the last days under 68 pt of content (11
    days at 160x80), then columns of weeks ending with this week (cells 8
    to 18 pt, at most 53 weeks), and from 420 pt wide, when some item
    carries a time, the last 7 days by hour. Days and hours not yet here
    are gaps and set no scale. Levels are quarters of the highest cell,
    which the legend names. A press, or a finger slid across the cells,
    outlines the cell under it and puts its date and value where the
    legend is: the whole grid is the target, so a cell smaller than 44 pt
    still reads on a touch display, and nothing needs a hover. Each level
    is one path, not a view per cell. It does not grow.
- **`log` is the end of an output filtered by a pattern** (`LogFilter`,
  `LogModel`, Core; `LogWidgetView`). It takes what a `text` view takes
  (`text`, `lines`, `ansi`, or a stream's kept lines) and splits it with
  the same `TextTail.lines`. With `pattern` only the matching lines are
  drawn, each match marked; `tail` (default 200) cuts **after** the
  pattern, from the end, and the count above the lines ("3 of 500 lines
  match") is of everything the source gave. `ignore_case` is the option.
  Colour codes are out (`LogText.plain`) before the pattern is tried, a
  line is read up to 2000 characters, and a match of nothing (`a*`) picks
  the line and marks nothing. **A pattern that cannot be read is refused
  by the reader, never a filter that fails open**: at most 200 characters,
  it must compile, and a lookahead, a lookbehind or a backreference is
  refused although `NSRegularExpression` reads them, because the CLI
  checks the same text with Go's engine, which does not. A match is
  tinted and heavier, so weight says it where colour does not. The filter
  is how the output is drawn, so no approval covers it: editing the
  pattern never asks again. It does not grow: it fills its frame and
  follows the newest line, like a terminal view. `ImageRenderer` draws no
  `ScrollView`, so a test image shows the count and no lines.
- **Agent widgets are the app's own views over its own stores**
  (`AgentWidgetViews.swift`; the pure rules in Core, `Focus/AgentWidgets.swift`).
  Each is an app widget (`source: {kind: provider, name: app/<name>}`, view
  `app.<name>`, `layouts: ["canvas"]`): it opens no connection of its own
  and only reads a shared store. They came with engine 1.9, as the
  control and dashboard views did, and `AppHomeWidgets` says so
  (`requiresEngine: ">= 1.9"`, the same as the package's `widget.yml`).
  - **They are built in, so Home can add them before any CLI knows them**
    (`AppHomeWidgets`, `HomeCatalog`, Core). `HomeCatalog.merged` adds each
    one the CLI's catalog does not list; a catalog entry of the same name
    wins. `HomeBoardController.resolution(of:)` and the "+" gallery read
    the merged catalog, so the gallery lists them even while the catalog
    loads or failed, and a built-in entry resolves with no catalog at all
    (any other typed entry still waits, never "Widget not found"). The
    board keeps a typed entry (`type: devmachine-app/agent-approvals`),
    never an inline one: a type the CLI does not know is not a board
    problem there (`ValidateBoard`), while an inline `app/…` provider it
    does not know would make the whole board invalid for every CLI edit.
    They have no `places`: nothing puts one on a board by itself.
  - **Every agent widget draws in `AgentWidgetCard`** and presses through
    `AgentTouchButton` (at least 44 pt, as wide as its row; nothing depends
    on hover). Under 200 pt wide or 132 pt high (`AgentWidgetDensity`) a
    widget says one line and the card opens what it is about: a row with a
    44 pt target does not fit the 160x80 minimum. A press that opens a
    session or a page goes through `AgentWidgetOpen`, which brings the main
    window forward from a detached Home (a panel that never takes key).
  - **`app.agent-approvals`** (`devmachine-app/agent-approvals`, grows) is
    `FocusStore.cards` as rows, in the store's order (questions before
    finished turns, oldest first): kind, session, workspace, how long it
    has waited (`FocusStore.waitingSince`), what is asked
    (`AgentAskCopy.asked`) and one button per option of a menu. A finished
    turn has no buttons; a press anywhere else on a row opens the session
    in the main window. Answering is `FocusStore.choose`, the All in one
    page's own path; the widget types nothing else.
  - **A stray touch never approves** (`AnswerConfirm`, `AnswerTap`,
    `ArmedAnswer`, Core; `AgentWidgetsTests`). An option goes out on one
    tap only when it plainly refuses (its label starts with no, cancel,
    deny, reject, decline, don't, stop, skip, keep planning, not now,
    abort, dismiss or never, and names no action such as yes, allow, run,
    delete or proceed) or is the one that opens a text input
    (`AgentAsk.freeTextOption`), which sends nothing. **Every other option
    is armed by the first tap and sent only by a tap on Confirm**, a
    different button in a different place: the screen's text cannot prove
    an option is harmless, so the rule confirms when in doubt ("Don't
    allow" is confirmed too, because it names allow). Confirm counts from
    0.6 s after the arm (a touch that bounces is not a decision) to 8 s,
    then the arm is dropped. The arm names the card's id, which carries
    the screen's text: a session that asks something else, or another
    session, matches nothing. A second tap on the armed option keeps the
    first tap's time and never sends.
  - **`app.agent-sessions`** (`devmachine-app/agent-sessions`, grows) is
    every session `FocusStore` reads, one 44 pt row each: a symbol and a
    colour per state (`AgentStateKind`: waiting, working, ended, idle; the
    shape reads without the colour), the name, the workspace and what it
    is doing (`AgentStateCounts.detail`: the spinner's own verb and time
    while it works). The counts sit on top, waiting sessions come first
    and the store's order holds within a state. A press on a row opens the
    session; the title opens All in one. It is as tall as its rows; a cap
    draws the rows that fit over "+N more" (`AgentRowFit`), and under the
    row size it says the counts in one line.
  - **`app.agent-usage-summary`** (`devmachine-app/agent-usage-summary`,
    does not grow) is the numbers-only companion of `app.harness-usage`,
    not a second copy of it: the usage card is one coding agent's limit
    windows with their bars, and needs 240 pt before it shows a token;
    this one is tokens alone, added across every agent
    (`AgentUsageSummary`, Core): today, the last seven days, then one row
    per agent (when there are two) and per model, as many as the frame
    has room for (`rowLimit`). At 160x80 it is the two totals. **There is
    no cost**: `HarnessUsageStore` holds tokens and no prices, so the
    widget shows none rather than inventing one. Seven days are the day
    keys from `weekStart` on, so an agent that reports a month still
    counts seven; models come only from the agents that report them
    (Claude). Its provider only nudges `HarnessUsageStore.refresh`, which
    keeps its own 60 s rule.
  - **`app.scheduled-tasks`** (`devmachine-app/scheduled-tasks`, grows) is
    `ScheduledStore.rows`, the next to run first, one 44 pt row each: the
    last run's result as a symbol and a colour, the name, the workspace,
    how the last run ended and when (`ScheduledStore.lastRun`), and the
    next run from now (`ScheduledTaskLine`, Core: "In 30m", "Paused",
    "Done", "Due"). It shows only what `scheduled list` answers: no run
    history and no output. A press on a row selects that task
    (`selectedID`) and opens Schedule; the title opens Schedule alone. A
    failed read with nothing to show says the store's `loadError`.
  - **Its read is `devmachine scheduled list`, one login per workspace, so
    it is rationed** (`AppWidgetProviders.refreshScheduled`,
    `ScheduledWidgetRefresh`): the widget's `every` is 5m, and whatever a
    board sets, a timer asks at most once a minute counted from the last
    attempt (`ScheduledStore.attemptedAt`, so a read that keeps failing is
    not asked faster) and never while a machine of a listed workspace
    refuses this Mac's login (`LoginHoldCenter`). Refresh in the widget's
    menu always asks. `AppWidgetProviders.scheduled` is nil under XCTest
    and in demo mode.
  - **`app.quick-prompt`** (`devmachine-app/quick-prompt`, does not grow)
    sends one prompt as a new chat: a text field, a coding agent picker
    and a place picker (the Chats lists: `ChatStore.settings.harnesses`,
    `workspaces` and This Mac; the defaults are the CLI's), and Send.
    `QuickPromptSender` calls `ChatStore.send(_:harness:place:selects:
    false)`, the quick panel's own path, so the chat is in Chats and the
    Chats selection does not move. The line under the controls always
    names the agent and the place (`QuickPrompt.line`, Core: where a
    prompt would go, the CLI's status, "answered on acme. It is in
    Chats.", why it failed), with as many lines of the answer as the
    frame has room for (`excerptLines`; none at 160 high); a press there,
    or on the title, opens that chat in the main window. Every send is a
    new chat: continuing one is Chats' job. **It is not a twin of
    `devmachine-app/ask`**: Ask is bound to the selected session (its
    provider needs `context.session`, it lives in the Context tab and
    reads that session's transcript), and Home has no session. Under
    240x160 (`QuickPrompt.showsControls`) the card is one press that
    opens a new chat. Its provider refreshes nothing. `ImageRenderer`
    draws an AppKit text field as a yellow bar: that is the test image,
    not the widget.
  - **`app.pull-request-checks`** (`devmachine-app/pull-request-checks`,
    grows) is `PRStore.forest` sorted by the state of the checks
    (`PullRequestChecks`, Core): failing, running, no checks, passing, the
    store's order inside a state, with the count of each state on top and
    one 44 pt row per pull request (a symbol and a colour per state, the
    title, `repo #n`, the state in words). A press on a row opens the pull
    request in the default browser, and only a web address. **It is not a
    twin of `app.pull-requests-panel`**: the panel is `PRsView` as the
    menu bar draws it (stacks, an owner picker, large or tall only), and
    this one is the checks-first glance that still says "2 of 6 failing"
    at 160x80, where a press opens the pull request that most needs a
    look. "No checks" is its own state, sorted before passing and never
    drawn green. `PRStore` keeps one rolled-up `CIState` per pull request,
    so the widget shows that and not one row per check. It opens no
    connection: `PRStore` keeps its own 60 s schedule, and the provider
    only asks for a refresh when the menu's Refresh is pressed.
  - **Reading follows `focus.md`**: a widget is one viewer of `FocusStore`
    only while it is drawn on the Home page in front (`.focusViewer`,
    `FocusViewerHold`, `ViewerLease`). The begin and end pair whatever the
    order of appearing, turning the page (`\.homePageIsCurrent`),
    minimizing (the content is gone) and removing; the unseen copy the
    chrome keeps to measure a capped widget (`\.widgetIsMeasureCopy`)
    never reads.
- **A view with a past keeps one bounded history** (`SparklineHistory`,
  120 points, one file per widget under `widget-history/`, keyed by Home
  page; `WidgetHistoryRule` says which views keep one). A sparkline keeps
  every value. A view with a window keeps one point per hundredth of it
  (`append(_:at:every:)`: a value landing in the last point's bucket takes
  its place), so 120 points always reach back the whole window however
  often the widget polls. **History is written only when a run answers, and
  a widget runs only while it is on screen**: a page that is not current, a
  minimized widget or a closed app leaves a gap, and nothing fills it in
  later. An uptime bar keeps one point per slice instead of one per
  check: the point counts its checks (`samples`, `warn`, `down`, optional
  keys an older history file simply lacks), so the same 120 points hold a
  week. A bar started an hour ago says "over 1h", never 24h.
- **A time series keeps one layer per range, 120 points each**
  (`SparklineHistory.layers`, `append(sample:at:)`,
  `WidgetHistoryRule.keepsLayers`): a 30 s bucket for the hour, 12 min for
  the day, 84 min for the week, each holding the last value read in it. So
  a widget never holds more than 360 points and every range reaches back
  its whole span whatever the poll interval. `layers` is an optional key
  beside `points` in the same file: a file written before it reads as a
  history with no layers, an older app reading a newer file ignores the
  key, and a layer longer than 120 or of a range this app does not draw is
  cut when read. The rule above holds here too: nothing is recorded while
  the widget is off screen, and nothing fills the gap later, so a week of
  history is a week with the widget on screen.
- **`every` cannot be overridden on a control that runs only when
  pressed**: a typed entry of a `button` widget, or of one over `kind:
  none`, refuses it (`EntryOverrideRules.everyProblem`), as the CLI does.
- **A control view's own commands are view actions** (`ViewAction`,
  `WidgetView.actions`): `turn_on` and `turn_off` are mappings with `run`,
  `args`, `shell`, `target` and `timeout`, read by
  `WidgetSourceReader.readAction` with every rule of a command source (no
  `script`, `every` or `parse`). `ArgvBuilder` still builds the argv
  (`ResolvedSource.action(_:context:)`), and `CommandSourceRunner` runs it
  when `SourceRunRequest.action` names its key.
- **One approval covers every command a widget can run.** The hash of a
  widget with view actions adds `"actions"` to the canonical JSON: each
  command by key with its args, run, shell, target and, for a shell line,
  the `DM_` values it reads (`ApprovalSubject.viewSubject`). An edit to any
  one of them, or swapping on and off, asks again, and until then no press
  runs, the untouched command included: `SourceApprovalGate` checks the
  whole widget's hash before a press. A source that never asked (a `url`)
  asks once it sits under a view with actions; its subject is then
  `{"kind": "url", "actions": …}`. A widget with no actions hashes as
  before, so no stored approval was lost. The card lists every command on
  its own line ("State:", "On:", "Off:"), with the place on each line when
  they differ (`ApprovalCopy.listed`). **A slider's approval covers its range and
  never its value**: the subject adds `"range": {min, max, step}` beside
  `"actions": {"set": …}`, the default range hashes like the same range
  written, and the card says how the value arrives ("with DM_INPUT_VALUE
  set to a number from 0 to 100 in steps of 5"). Moving the handle never
  asks; widening the range does (`SliderTests`). `ControlApprovalTests` and
  `ControlPressTests` guard all of this.
- **A press** (`WidgetSourceController.runAction`) keeps one run in flight
  per widget: it takes the place of a state read, and a second press waits
  for the first. After a press that worked the state is read again at
  once, and the press shows as running until that read answers
  (`awaitedReads`), so a toggle never shows its old position as the
  result. A failed press stays on the tile. Demo mode never runs one.
- **Inline entries are written back as they were read** (`YAMLTree`: flow or
  block, quoting kept), in the order `id, title, source, view, sizes, fits,
  frame, size, minimized, z`, byte-identical to the CLI's writer; a
  cross-writer test (`testAnInlineWidgetSurvivesARewriteByteForByte`) guards it.
- **Unit tests never run a widget for real**: no real CLI, no ssh, no
  network, no real config folder, Application Support or keychain — fakes
  and temp folders. The one exception is opt-in:
  `DEVMACHINE_WIDGETS_E2E=<binary>` runs `WidgetSourceLiveTests` through that
  CLI against a temp config whose only machine is `here` (`self: true`, this
  Mac), with `DEVMACHINE_KEYCHAIN=off`. It never targets a remote machine.
  The same variable runs `StackBoardLiveTests`, `MenubarBoardLiveTests` and
  `WidgetEditLiveTests`.
