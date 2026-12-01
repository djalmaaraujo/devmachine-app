# All in one (Focus)

Part of the devmachine-app guidelines. `CLAUDE.md` is the index and
holds the rules that apply everywhere; this file is binding for its area.

## Focus (`AppPage.focus`, `FocusPage`, `FocusStore`)
- **The person sees "All in one"; code keeps `focus`.** It is the fourth row
  of the sidebar's places (`SidebarNavView.allInOneRow`), a page and not an
  `AppMode`, and ⌘K lists it under the same name.
- **One page for what the coding agents ask.** It reads the screen of every
  session that runs a harness with a screen reader (`AgentScreenReaders`,
  Core; Claude Code only for now) and turns it into `working`, `asking` or
  `idle`. Each `asking` session is a card, questions before finished
  turns, oldest first. The page itself lists every card ("Waiting for you")
  and every session; the first card opens over it as a dialog on a dimmed
  page (`FocusDialog`), and answering or skipping it brings the next one.
  "See all", Escape or a click on the dim closes the dialog; a click on a
  waiting tile opens it on that card, and it opens again by itself once the
  list has emptied and something new asks.
- **Only what needs the person is a card** (`AgentAsk.needsPerson`): every
  menu, and a turn that ended only when its last two paragraphs ask
  something (a `?` or "needs input"). A turn that just reports stays in
  Sessions as "Turn ended"; a click there opens the dialog on it by hand
  (`FocusStore.card(forSession:)`), outside the queue.
- **A session tile says what goes on in it** (`AgentScreenReading`): its
  state (the spinner's verb and time while it works), the agent's own status
  line, the person's last message and the end of the transcript as the terminal
  shows it, as many lines as the tile has room for. The tiles are a grid
  that fills the page with no scroll (`FocusPage.gridShape`): the fewest
  columns that fit every session in the height, side by side from two
  sessions on, scrolling only when a tile would get shorter than its minimum. Waiting sessions come first, then working, ended,
  idle. A remote read reaches 300 lines back (`RemoteCommands.scrollback`):
  a long answer starts above the visible screen, and a session read without
  its start showed as Idle.
- **The screen is the source, not the bell.** `SessionIndicators.attention`
  needs the agent to ring the terminal bell and only exists for remote
  sessions. Focus reads the text: this Mac through `zmx history`, a remote
  workspace through `RemoteCommands.captureScreens`, every session of that
  workspace in one login.
- **`ClaudeScreenReader` knows three shapes**: a numbered menu with a `❯`
  cursor on one option (AskUserQuestion, a permission prompt, leaving plan
  mode), a spinner line (`✽ Verb… (12s · …)`) or `esc to interrupt` near the bottom
  (working; a narrow pane cuts the hint off, so the spinner alone counts), and the input box
  under the last `⏺` block (the turn ended; the mark is `●` on Linux). A numbered list inside an answer
  has no cursor and is never a menu. Claude Code's own "How is Claude doing
  this session?" survey is dropped from the screen before any of this
  (`isSurvey`): it is optional and never a card. Fixtures are invented screens.
- **The page can live in its own window** (`DetachedPlace.focus`, see
  `ui.md`). The sidebar row, the palette and the island's "Open All in one"
  then bring that window forward (`AppModel.showPage`) instead of setting
  `activePage`. `FocusPage` is mounted in one window only, so `begin` and
  `end` still pair, and a detached page reads at the page's rate.
- **Reading follows the polling rules.** With the page on screen
  (`begin`/`end`): local sessions every 3 s, remote workspaces every other
  tick, one ssh at a time. With only the island watching
  (`setWatching`): every second tick, and remote every third read (18 s).
  With the island off and no page, nothing reads. A paused or held workspace is not read; a failed
  read holds that workspace for 60 s and goes through
  `AppModel.noteSSHFailure`.
- **Home's agent widgets are viewers too** (`app.agent-approvals`,
  `app.agent-sessions`; see `home.md`). Each takes one viewer with `begin`
  while it is drawn on the Home page in front and gives it back with `end`
  (`FocusViewerHold`, `ViewerLease` in Core): a page kept off screen, a
  minimized widget and the chrome's unseen measuring copy read nothing.
  They add no rate of their own: with one on screen the store reads at the
  page's rate, and with none the island's rule decides as before.
  `FocusStore.viewerCount` is what the tests hold them to.
- **Answering types into the session.** An option sends its number with no
  Return. Typed text on a menu first presses the option that opens a text
  input (`AgentAsk.freeTextOption`), or Escape when the menu has none, then
  sends the text. Typed text on a finished turn is sent as it is. Return goes
  0.4 s after the text (`RemoteCommands.submitKeys`, `HostRunner.submit`):
  text and Return landing together read as a paste, and the answer stayed
  in the input box unsent. An answered
  card hides for 8 s so it does not flash back before the screen changes.
- **The answer field is an `NSTextView`** (`FocusAnswerEditor`), because a
  SwiftUI field does none of this: Return sends, Shift-Return or
  Option-Return starts a new line, it is four lines tall and grows to a cap,
  and ⌘V of a file or an image uploads it to the machine that runs the
  session (`FocusStore.attach`, the same `FileUploadService` and
  `UploadStoragePolicy` a pane uses) and puts the quoted path in the text. A
  new line reaches the agent as a line feed, which Claude Code reads as a new
  line and not as send. It takes the keyboard once, when it enters the window.
- **Quick replies** show on a finished turn only. They start as
  `FocusQuickReplies.defaults` and live in `UserDefaults`
  (`focus.quickReplies`): the + beside the field keeps the typed text as a
  button, a right-click removes one.
- **Suggested answers come from a model** (`FocusSuggestions`, Core;
  `LiveFocusSuggester`): for the finished card on screen, one print-mode run
  of the Claude CLI on this Mac (`haiku`, no tools, MCP, hooks, skills or
  saved session) reads the last message and returns up to 4 short replies,
  drawn before the saved quick replies with a sparkle. Asked once per card,
  as soon as the card is read (`apply`), so the answers are there when the
  person opens it; two runs at a time at most. A menu brings its own options
  and gets none. Tests
  and demo have no suggester.
- Skip hides a card until that session's screen asks something else.
- A multi-select menu is drawn as a plain menu: a number toggles its box and
  nothing submits. Not handled yet.

## The island (`FocusIslandController`, `FocusIslandView`, `FocusIsland` in Core)
- **It shows only while a card waits**, on the screen in use
  (`NSScreen.main`), over every app and Space. A screen with a notch gets a
  black band the notch's height with a wing on each side (agent icon left,
  count right); any other screen gets a pill under its top edge that also
  names the session and the question. `FocusIsland.frame` is the geometry.
- **A click answers without bringing Devmachine forward**: a non-activating
  panel covers that screen with a dim and the page's own `FocusDialog`
  (`FocusAnswerOverlay`). Escape, a click on the dim or the last answer
  closes it and gives the keyboard back to the app that had it. "Open
  session" and "All in one" bring the app forward. The right-click menu has
  the same actions and "Hide the island".
- **It is a switch** (`focus.island` in `UserDefaults`, on by default; the
  button in the page's header). It is what keeps the store reading with the
  page closed, so off also stops the reads.
- The window sits above the menu bar level and overrides
  `constrainFrameRect`, or AppKit pushes it out of the menu bar.
- **Both panels take their content through `FocusIslandController.host`**,
  an `NSHostingView` with no sizing options. With the default ones the
  content's smallest size becomes the window's: a card with a long text grew
  the answer panel far past the screen, and the dialog, centred in that
  window, sat off centre or left the screen.
- **A card must be true now.** The session open in the app's window while
  the app is in front has no card (`FocusStore.setViewed`,
  `FocusIslandController.viewed`), and after the person leaves it the card
  stays out until that screen is read again: they may have answered there.
  Leaving it also asks for a read at once. An ask not read again for 45 s
  (`staleAfter`: a failed or held workspace) turns Idle instead of waiting
  on old text.

## Claude Code's hooks (`AgentHookState`, `FocusHooks`, `FocusHooksInstaller`)
- **A hook says what the screen can only suggest.** `FocusHooks.script`
  runs on `UserPromptSubmit`, `PreToolUse`, `PostToolUse`,
  `PermissionRequest`, `Stop` and `SessionEnd` and keeps the newest event's
  payload in `~/.local/state/devmachine/focus/<session>.json` (the session
  is `ZMX_SESSION`, or the tmux session of `TMUX_PANE`); `SessionEnd`
  removes the file. It prints nothing and always exits 0: a hook's output
  reaches the agent.
- **Read with the screen, in the same read**: this Mac from the file, a
  remote workspace after a `<GS>` in `captureScreens`' output
  (`AgentCapture`). `Stop` gives the turn's last message whole
  (`last_assistant_message`), and `AskUserQuestion` its question and options.
- **The screen wins when it shows a menu or a spinner**
  (`AgentHookState.applied`): the menu has the numbers an answer types, a
  hook's last word can be an answer old, and an interrupted turn fires no
  hook. A session with no hook file is read from the screen alone.
- **Setting it up is the person's act, per machine** (`FocusHooksRow`,
  behind a confirm): it writes the script and merges the hook into
  `~/.claude/settings.json` on the Mac (`FocusHooks.merged`), keeping
  `settings.json.before-devmachine`. A remote machine gets both files as
  base64 in one login. The page checks each machine once per run and offers
  only where the hook is missing. Sessions already running report after
  Claude Code restarts in them. Tests use `FocusHookFiles` fakes and run the
  script with `sh` in a temporary home.
