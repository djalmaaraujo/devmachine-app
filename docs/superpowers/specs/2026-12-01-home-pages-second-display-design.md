# Several Homes, and Home in its own window

## Why

The owner has a small touch display under the main monitor. It should work
as a control panel: a Home that stays visible while the main window shows a
session. One Home is not enough for that. The owner wants several, like
desktops on a computer, and moves between them with a sideways swipe.

The All in one page (`AppPage.focus`) should be able to leave the main
window too, for the same reason: it is something to glance at.

A widget that is a button comes later, as its own project.

## Order of work

1. **Windows first, app only.** Home and All in one can each live in their
   own window. No CLI change, no file format change. The owner uses this
   while the rest is built.
2. **Pages in the app.** Several Homes, the dots and the swipe.
3. **Pages in the CLI.** `--page`, then a CLI release.

This branch starts from the owner's uncommitted All in one work, committed
first as its own commit, so no finished feature is left out of a build.

## How it works today

- Home is one file, `<config>/boards/home.yml`, with `surface: home`.
  `HomeBoardController.shared` holds its one `BoardStore`, its
  `WidgetRuntimeDriver` and its `WidgetSourceController`.
- `HomeCanvasView` is mounted in the main window's centre only while nothing
  is selected and no page is open. Its `onAppear` and `onDisappear` start
  and stop the widget polls.
- Widgets hold no connection. App widgets read the app-wide stores
  (`StatsStore`, `HarnessUsageStore`, `PRStore`). A source widget starts one
  `devmachine run` process per poll.
- The CLI finds a board by file name and refuses a file whose name is not
  its surface (`internal/widgets/board.go`). The surface list is fixed by
  the widget contract, shared byte for byte with the app.
- The app has no touch or swipe handling, and no window other than the main
  one, Files and the menu bar panel.

## Goals

- Several Homes ("pages"). Each is its own arrangement of widgets.
- A swipe, a click on a dot, a shortcut or the palette moves between pages.
- Home can leave the main window and live in its own window, on any
  display. The owner turns this on and off. All in one can do the same, in
  a window of its own, so both can be out at once on different displays.
- Only one Home canvas, and one All in one page, is alive at a time, so
  nothing polls or reads twice.
- Usable by touch: targets of 44 pt or more for everything this adds.

## Non-goals

- A button widget, or any new widget view. Next project.
- Two Home pages on screen at once (one in each window).
- A second main window, or moving any other page (Stats, Settings, a
  session's terminal) to its own window.
- Fitting one arrangement to canvases of different sizes. That is the
  canvas-fit spec (`2026-11-30-home-canvas-fit-design.md`, not yet committed
  or built). This ships without it: a page arranged in the main window is
  only clamped and pushed down on the touch display, as any small window
  does today. A page arranged on the touch display fits the touch display.
  When canvas-fit is built, its reference size is kept per page. *(my call)*
- Touch access to a widget's own hover controls (drag handle, resize
  corner, "..."). Editing a layout by mouse stays as it is.
- Any change to the widget contract or to the board file format.

## Anti-goals

- A second window that polls the same widgets again.
- A page that the owner can lose: by a delete with no confirmation, or by an
  app-owned index that hides a file that exists on disk.
- A layout written to disk because the page or the window changed.

## Approaches

1. **A folder of pages, same surface (picked).** `boards/home.yml` stays
   the first page. Every other page is `boards/home/<name>.yml`, all with
   `surface: home`. Order and current page live in app state. The contract
   does not change, and the app works before any CLI release. Until the CLI
   learns `--page`, it edits only the first page.
2. **A family of surfaces** (`home`, `home-2`, ...). Each page is a surface
   in the contract. Needs a CLI release before the app, changes the golden
   fixture, and fixes the page names.
3. **Pages in app state only**, outside `boards/`. Fastest, but the extra
   pages leave Git and the CLI for good.

The owner picked 1.

## Design

### Pages on disk

- The first page is `boards/home.yml`, named `Home`. It cannot be renamed
  or deleted, and it is the only page that gets the default board and the
  once-only `places`.
- Another page is `boards/home/<name>.yml` with `surface: home`. `<name>`
  is lower-case letters, digits and `-`, 1 to 32 characters, and is the
  page's name on screen. *(my call: the file name is the name, so no second
  place can disagree with the disk)*
- The name rule holds for names the app or the CLI make. A file already in
  `boards/home/` with any other name is still a page, shown under its file
  name, and can be renamed to a valid one. `home` is reserved. *(my call:
  no file on disk is hidden)*
- A new page is written as an empty board (`widgets: []`). The app creates
  the `boards/home/` folder when the first page is made, and never creates
  the config folder itself.
- The disk is the list. The app lists `boards/home/*.yml` and watches that
  folder, so a page made or removed by hand or by the CLI shows up.
- Each page file follows every rule `home.yml` follows today: disk wins,
  300 ms write, no write over an invalid file, watcher on the folder.
- Deleting a page asks first, then moves the file to the Trash. *(my call:
  recoverable, and no `.bak` files pile up in the config repo)*
- Renaming a page renames its file.

### App state

- `Application Support/Devmachine/home-pages.json` keeps the order of the
  pages, the current page, and whether Home is in its own window. It is
  never in the config folder.
- A page on disk that the file does not list goes to the end of the order.
  A listed page with no file is dropped. A missing or broken file means:
  first page current, pages in name order, Home in the main window.

### One live page

- `HomeBoardController` keeps one `store`, for the current page. Changing
  page swaps the store and the watcher; the job list and the source entries
  are rebuilt from the new board, as they are today when the board changes.
  A pending write of the page being left is flushed first.
- So one runtime driver and one `WidgetSourceController` serve every page,
  and a page that is not current runs nothing.
- Widget ids may repeat across pages. Anything keyed by surface and id
  (source context, sparkline history, catalog waits) is keyed by page too.
  The first page keeps today's keys, so nothing it has stored is lost.
  Approvals stay as they are: they are keyed by what runs, not by page.
- The gallery, the editor sheet and "reset Home" act on the current page.
  Reset on a page other than the first empties it, after saving a `.bak`
  as today. The editor sheet names the real file.

### Moving between pages

- A row of dots sits at the bottom centre of the canvas, one per page, with
  the current page's name beside it. Each dot is a 44 pt target. A "+" at
  the end makes a page and asks for its name. A long press or right click
  on a dot offers Rename, Move left, Move right and Delete. The row is
  hidden while there is only one page, except for a small "+" on hover or
  touch at the bottom edge. *(my call)*
- A sideways swipe changes page: a two-finger scroll on a trackpad, or a
  one-finger drag on the touch display (macOS delivers it as a mouse drag).
  The drag must start outside a widget's move strip and resize corner, move
  at least 60 pt sideways and more sideways than up or down. A web widget
  keeps its own events, so a swipe does not start on one.
- The new page slides in from the side the swipe came from. The swipe does
  not wrap around at either end.
- Shortcuts: ⌃⌘← and ⌃⌘→. The palette gets Next Home, Previous Home, New
  Home, and one "Go to Home: <name>" per page.

### Home in its own window

- A window of its own, built by hand (`NSWindow` with an `NSHostingView`),
  not a `Window` scene: the island and the model open it too, and neither
  can call `openWindow`. *(builder's call)* The owner asked for a separate
  window, which is the case `docs/claude/ui.md` allows; that file gains the
  exception. Until pages add `home-pages.json`, which places are detached is
  kept in `UserDefaults`.
- "Open Home in its own window" (View menu, palette, and a button on Home
  beside "+") opens it and marks Home as detached. Closing that window, or
  "Bring Home back", ends it. The state is kept across launches.
- While detached, the main window draws a placeholder where Home was: a
  line saying Home is in its own window, and a "Bring Home back" button.
  The canvas is not mounted there, so there is one live canvas, and the
  start and stop of the polls on `onAppear` and `onDisappear` stay correct.
  Detached, Home is always on screen, so its polls keep running while the
  main window shows a session.
- The window remembers its frame and display. On the first open it goes to
  a display other than the main window's, when there is one, and fills that
  display's visible area. The standard full-screen mode works.
- The title bar is transparent with full-size content, and keeps its
  window buttons. The canvas starts below that strip (a top inset, the way
  it already clears the floating buttons), so no widget sits under the
  buttons and the strip drags the window. "Move Home to the next display"
  (View menu, palette) cycles the window through the displays. *(my call)*
- In that window there is no sidebar: the reference width is the canvas
  width, and the collapsed-sidebar button frame is nil. The window gets the
  same environment objects the main scene gets.
- A click that selects a session from a widget still acts on the main
  window and brings it to the front.
- If the display goes away, macOS moves the window; Home stays detached.

### All in one in its own window

- A second window of the same kind, with the same rules
  as Home's window: opened and closed by "Open All in one in its own
  window" and "Bring All in one back" (View menu, palette, a button on the
  page), state kept across launches, frame and display remembered, the
  same title strip, and "Move All in one to the next display".
- While detached, `AppPage.focus` in the main window draws the same kind
  of placeholder, and `FocusPage` is mounted only in its window. So
  `FocusStore.begin` and `end` are still called once each, and the reading
  schedule in `docs/claude/focus.md` does not change: detached, the page
  is on screen, so it reads at the page's rate.
- The sidebar's All in one row, the palette's "All in one" and the
  island's "Open All in one" bring that window forward while it is
  detached, instead of setting `activePage`.
- "Open session" from a card or a tile acts on the main window and brings
  it forward. The dialog over a dimmed page opens in the window the page
  is in.
- The two windows share one small mechanism (which places are detached,
  the placeholder, the window commands). Home's canvas geometry is the
  only part that is Home's alone.

### CLI

- `devmachine widgets add|remove|set` take `--page <name>` with
  `--board home`. The path is `boards/home/<name>.yml`. Without `--page`
  everything is as today. `widgets list` is the catalog and takes no page.
- `add --page <name>` on a page that does not exist makes it, as an empty
  board, never the default board. `remove` and `set` on a missing page are
  errors. *(my call)*
- `widgets validate` with no path also checks `boards/home/*.yml`.
- A file inside `boards/<surface>/` is valid with `surface: <surface>`;
  the "file name is the surface" check applies only to `boards/*.yml`.
  Only a canvas surface has pages; `--page` on another board is an error.
- `devmachine widgets pages` lists the pages of Home, by reading the folder.
- The contract and its golden fixture do not change. The CLI is released
  after the app works; the app needs no minimum CLI for pages.
- The `edit-devmachine-boards` skill learns `--page` after that release.

## Left to the builder

- Whether the page list and state live in `HomeBoardController` or in a
  small type beside it.
- The shape of `home-pages.json`.
- How the swipe is recognised (SwiftUI gesture, or an AppKit view for the
  scroll wheel), as long as the rules above hold.
- The exact key used to tell pages apart in source context and history.
- Placeholder copy and icon, within the component library.

## Tests

- Core: page name rules; listing pages from a folder; merging the disk
  list with the stored order; the path of a page.
- Controller: changing page swaps the board and rebuilds jobs; a pending
  write lands in the page it belongs to; a new page is empty and gets no
  `places`; delete and rename act on the right file; two pages with the
  same widget id keep separate history keys.
- Visibility: with Home detached, the main window shows the placeholder
  and mounts no canvas; the same for All in one and `FocusPage`. The
  sidebar row and the palette command pick the window while detached.
- CLI: `--page` reads and writes `boards/home/<name>.yml`; a page file
  validates; `--page` on a stack board fails; no `--page` is unchanged.
- No test runs ssh, the real CLI or the real config folder.
- By hand: detach All in one, let an agent ask, answer from its window,
  and open the session from a card.
- By hand: detach Home to the touch display, select a session in the main
  window, and watch a polling widget keep updating; swipe by touch and by
  trackpad; bring Home back.
