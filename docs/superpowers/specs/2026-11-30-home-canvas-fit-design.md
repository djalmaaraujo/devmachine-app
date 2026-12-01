# Home keeps its arrangement when the canvas changes size

## Why

Moving the window to another monitor, or resizing it, leaves Home's widgets
out of place. The person arranged them once and expects that arrangement to
hold on any screen.

## How it works today

- `home.yml` stores each widget's `x, y, w, h` in board points. Nothing
  records the canvas size those numbers were arranged on.
- `CanvasLayout.aligned` moves groups of touching widgets along x, but only
  between "sidebar open" and "sidebar hidden" (`referenceWidth` in
  `HomeCanvasView`). With the sidebar open, `from == to` and nothing moves.
- A window or monitor change gets no adaptation on either axis. Only
  `CanvasBounds.onCanvas` (pull inside) and `CanvasLayout.pushedDown` (stack
  on collision) run, which is what reads as "out of place".

## Goals

- One arrangement. It keeps its shape on a canvas of any size, on both axes.
- A group at an edge stays at that edge. A centred group stays centred. Any
  other group keeps its share of the free space.
- Gaps inside a group never change. Widget sizes never change.

## Non-goals

- A separate arrangement per monitor.
- Resizing or scaling widgets or text.
- Any change to the `home.yml` format, the widget contract or the CLI.

## Anti-goals

- An arrangement that drifts after the window shrinks and grows back.
- Writing `home.yml` because the window changed size. Only a move, a resize
  or an add by the person writes it.

## Approaches

1. **Adapt on both axes (picked).** Extend the rule `aligned` already applies
   along x to y, and apply both against the canvas size the arrangement was
   made on. Small, no format change. Not pixel identical across screens, and
   a very small canvas still falls back to clamp and push-down.
2. **One arrangement per monitor.** Exact on each screen, but changes the
   `home.yml` format (CLI release first), and a new widget needs a place in
   every arrangement.
3. **Scale the whole canvas.** Exact relative places, but text and widgets
   change size and a different aspect ratio leaves empty bands.

Picked 1: it fixes the missing half with the rule the person already sees
along x, and touches no shared format.

## Design

- **Reference size.** The app records the canvas size (board points, sidebar
  open, below the top inset) the stored frames were arranged on. It lives in
  an app-owned file under `Application Support/Devmachine/`, beside
  `widget-placements.json`, because `home.yml` refuses unknown keys and the
  CLI shares that format. *(builder's call, mine)*
- **Missing reference.** First run after the update, or a deleted file: the
  current canvas becomes the reference, so nothing moves. Same after "reset
  Home".
- **Drawing.** Each widget's place is `aligned` from the reference size to
  the current canvas on x and on y. The sidebar-hidden case becomes one more
  current width, not a special path. Clamp and push-down still run after, as
  the fallback for a canvas too small to hold the arrangement.
- **Vertical groups.** Same grouping (`touchingGroups`) and same shift rule
  as x, using the top and bottom margins. Heights are the drawn heights, so
  a widget that grows with its content counts at its drawn height.
- **Saving a move or resize.** What is on screen becomes the truth: the app
  stores the shown places of the widgets and sets the reference to the
  current canvas. *(my call: simpler than mapping back to an old reference,
  and no drift)*
- **Adding a widget** (app or CLI `widgets add`): placed in stored
  coordinates as today, then drawn through the same mapping.

## Left to the builder

- File name and shape of the reference record.
- Whether x and y share one generic function or `aligned` gains an axis.
- Debounce while the window is being dragged between screens.

## Tests

- `CanvasLayout`: vertical edge, centre and proportional cases; round trip
  `from → to → from` gives the stored places back.
- A canvas smaller than the arrangement still shows every widget's grab
  strip (clamp and push-down unchanged).
- `HomeBoardController`: a size change writes nothing; a drop writes the
  shown places and the new reference; a missing reference adopts the current
  canvas.
- By hand: arrange Home on the built-in display, move the window to an
  external monitor and back, with the sidebar open and hidden.
