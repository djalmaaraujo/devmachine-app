# Apps: places a person or a package adds to the rail

Part of the devmachine-app guidelines. `CLAUDE.md` is the index and
holds the rules that apply everywhere; this file is binding for its area.

## What an app is
- **People call the rail "the sidebar".** Nobody outside the code knows the
  word rail, so every string a person reads says sidebar: the dialogs, the
  menus, ⌘K, Settings, the Operator's prompt, and the CLI's key (`sidebar`),
  flag (`--sidebar`) and help. `AppRail`, `rail` properties and this file
  keep the word, for the column of icons as opposed to the workspaces list
  beside it.
- **An app is a named place that opens one full-page screen**: a web page
  that stays logged in (`web`) or a board of widgets (`board`). The CLI owns
  them: a person's are `<config>/apps/<name>.yml`, written by `devmachine
  apps add|edit|remove`, and a package ships its own under `apps:`. The
  format is the CLI's `docs/reference/app-format.md`. The built-in places
  (`AppRail.Place`) are not apps.
- **The app reads `devmachine apps list --format json`, nothing else**
  (`DevmachineCLI.appsList()`, `AppCatalog`, `AppCatalogStore`). It never
  parses an app file: the CLI resolves every default, so a web screen always
  carries its `profile` and a board screen its `page`, its `board` file and
  the package's `default_board`. `AppCatalog.shown` drops an app whose package
  is not in use (`available: false`) and one whose screen kind this build
  does not know; an unknown kind never fails the list.
- **The golden fixture is the CLI's file.**
  `Tests/DevmachineCoreTests/Fixtures/apps-list-format-1.json` is a copy of
  `internal/apps/testdata/apps-list.json` in the CLI repo. Change one, copy
  it to the other.
- **The last list is kept** (`UserDefaults` `appCatalog`), so the rail is
  whole at launch before the CLI answers. A read that fails, a CLI with no
  `apps` command (`appsList()` answers nil) and a list in another `format`
  all change nothing. Nothing is kept in demo mode or under XCTest.
- **The store watches `<config>/apps/` itself** (`BoardFileWatcher` on the
  folder): the CLI writes an app by rename inside it, which
  `ConfigDirectoryWatcher` does not see. It also reloads on
  `ConfigDirectoryWatcher.changed`, which is how the folder's creation and a
  package added to a machine are noticed.

## Where apps show
- **On the rail after the built-in places**, in the CLI's order, the ones
  with `sidebar: true` (`rail` in the first CLI that listed apps; `AppEntry` reads both) (`AppRail.appItem`). With floating panels off they are
  rows after "All in one" (`SidebarNavView.appRow`). Every app, on the rail
  or not, is a "Go to" in ⌘K (`CommandRegistry.appCommands`, `go.app.<id>`):
  that is the only way to an app with `sidebar: false`.
- **One place is lit at a time** (`AppPlaces.selection`). A web app is lit
  on its page. A board app is lit while Home shows its page, and Home is
  then not; pressing Home there goes back to the first page.
- **The rail scrolls its places, never the bottom group.** The built-in
  places, the apps and the plus are in one `ScrollView`; Stats, Publish and
  Settings stay put under it.

## Icons (`RailIcon`, `AppPlaces.icon`, `AppFaviconStore`)
- **`icon` is an SF Symbol somebody picked, or empty.** Empty means the app
  finds its own: a web app shows its site's favicon, and until one is there,
  or for a board, a tile with the title's initials (`AppInitials`). A picked
  symbol wins over the favicon; a name macOS does not have draws the tile.
  The CLI writes no `icon` key for an app that picked none.
- **The rail never waits for the network.** `AppFaviconStore.image(for:)`
  answers at once with what is in memory and starts the rest in a task: the
  PNG on disk first (`Application Support/Devmachine/app-icons/`, one file
  per scheme, host and port), then the site. The page is read for
  `<link rel="icon">` and `apple-touch-icon` (`AppFavicon.candidates`,
  Core), `/favicon.ico` last, on an ephemeral `URLSession` with no cookies:
  it never touches the app's own login. An icon is asked for again after a
  week, a site with none after a day, and a failed refresh keeps the old
  icon. Nothing is fetched under XCTest, nor in demo mode unless
  `DEVMACHINE_DEMO_APP_URL` points the demo at a page of its own.
- **A row and ⌘K take only a symbol** (`AppPlaces.symbol`,
  `fallbackSymbol`): with floating panels off, and in the palette, an app
  with no picked symbol shows its screen kind's own.

## Adding, editing and removing (`AppSheet`, `AppFormSheet`, `AppDraft`)
- **The app writes through `devmachine apps add|edit|remove`, never the
  files** (`AppModel.runAppCommand`, `DevmachineCLI.apps`). `AppDraft`
  (Core) turns the form into the arguments: the name is a slug of the title
  with a number when taken, `https://` is assumed, an edit sends only what
  changed, and `--icon ""` goes back to the app's own icon. What the CLI
  refuses is shown in the dialog. The list is read again after each write.
- **The plus is the slot after the last place on the rail**, drawn only
  under the pointer (`RailAddButton`); ⌘K has "Add App…" too, which is the
  way in with floating panels off. A right click on an app, on the rail or
  in the sidebar's list, offers Open, Edit and Remove (`AppContextMenu`).
  A package's app is the package's file: its menu says so and offers
  neither.
- **A custom app goes to the Operator** (`AppModel.askOperator`,
  `OperatorAsk.plan`, `HarnessPrompt.newApp`). The request is typed at its
  prompt, not sent, when the Operator is up; it is the first message when
  the Operator starts on a saved coding agent that takes one; otherwise it
  goes to the clipboard, a toast says so, and the Operator opens the usual
  way. With `operatorSessionEnabled` off the dialog says so and the button
  is off.
- The dialogs are mounted by `AppSheetPresenter` on `ContentView` in
  `DevmachineApp`, not in `ContentView`'s own chain, which the type checker
  no longer gets through with one more modifier.

## Web apps
- **`AppPage.app(id)` is a page like any other**, drawn by `AppScreenView`.
  The browser is a `PreviewPage`, the same engine wrapper the previews use
  (dialogs, downloads, logins, camera, Safari's user agent,
  `PreviewURLPolicy`), under `AppWebToolbar`: back, forward, reload, the
  address read from the web view, the way back to the app's own address, and
  "Open in browser". `PreviewPageBody` is shared with the preview tab.
- **Each web app has a data store of its own, on disk**
  (`WKWebsiteDataStore(forIdentifier: profile)`, macOS 14, the deployment
  target). That is what keeps it logged in across launches and apart from
  every other app. **Web widgets and previews stay on
  `WKWebsiteDataStore.nonPersistent()`**; never give them a persistent store.
- **The web view lives as long as the app is listed, not as long as its
  page is on screen** (`AppWebViews`, `AppWebSession`). `PreviewWebViewHost`
  re-parents it, so leaving the place and coming back reloads nothing. The
  address is loaded once, the first time the place opens
  (`loadIfNeeded`), through `PreviewPage.show(.ready(url))` so Reload and
  "Try again" load it even when the first load never got anywhere. A changed `url` moves the kept page; a changed `profile`
  makes a new browser.
- **A window the page opens sits over it** (`AppWebSession.popups`), built
  from the configuration WebKit hands over so `window.opener` works and an
  OAuth window can answer. `window.close()`, or "Close window", takes it
  away.
- **Removing an app removes its cookies and storage**
  (`AppCatalogStore.forgetOrphans`, `AppProfiles.orphans`,
  `AppWebViews.forget`). The profiles seen are kept in `UserDefaults`
  (`appWebProfiles`); one the list no longer names is removed with
  `WKWebsiteDataStore.remove(forIdentifier:)`, after its browser is closed.
  **Only a whole list forgets**: with any entry in `problems` an app may be
  missing because its file does not read, and nothing is removed. An app
  that is only unavailable keeps its profile, and so does one whose address
  this build refuses. A profile leaves `appWebProfiles` only when WebKit
  says the data is gone, so a refused removal is asked for again with the
  next list.
- **`remove(forIdentifier:)` crashes before WebKit has a main run loop**
  (`WTF::RunLoop::dispatch` on a null loop), which is the case at launch,
  when the first list arrives before any web view exists.
  `AppWebViews.removeDataStore` makes a non-persistent store first. Keep it.

## Views apps (`AppViews`, `AppViewsStore`, `AppViewsScreen`)
- **A views screen is drawn by the app from a closed set of parts**: tabs,
  a list or the fields of one item, a row's badges and buttons, a detail
  panel, forms as sheets, a confirm, and a panel for output shown once. The
  format is the CLI's (`docs/reference/app-format.md`, `devmachine apps
  schema`); `AppViews` (Core) mirrors what `apps list` prints under
  `screen.views` and adds nothing. A part the format does not have is not
  added here: that screen is `kind: web`.
- **Every piece of data and every button goes through the CLI**
  (`AppViewsRunner`: `apps data <app> <source>` and `apps run <app> <action>
  [--await]`), with `{"item", "values"}` on the command's input
  (`DevmachineCLI.appsCall`). The app never runs a screen's command itself
  and never talks to a machine for one. It passes `--machine` when the list
  named one (`AppEntry.machine`), and the header shows it.
- **The example is the CLI's own package**:
  `Tests/DevmachineCoreTests/Fixtures/apps-list-views-1.json` is `apps list`
  for `internal/apps/testdata/packages/acme-hub`, and `DemoHub` holds the
  same listing with canned answers. Change the package, print both again.
- **Text and conditions are `AppViewContext`** (Core): `{field}` of the
  item, `{form.id}` of the form, and `when` as `==`, `!=` or `in [a, b]`,
  nothing else. `AppJSON.text` is the CLI's `TextOf`: keep the two alike, or
  a `when` holds on one side and not the other.
- **A row's button is the first `style: primary` action whose `when`
  holds** (`AppViewList.rows`); the rest are in the row's menu. Rows use
  `.onTapGesture`, never a `Button`, as every row with a menu in a
  `ScrollView` does.
- **Nothing blocks and nothing stale lands** (`AppViewsStore`): each read
  and each run is a task; a read that is no longer wanted is cancelled and
  dropped when it answers; a source is read once when its tab or its count
  is on screen, again after an action that names it (or all on screen when
  the answer names none), and on its `every` only while the screen is on
  screen (`appeared`/`disappeared`). The store lives while the app is listed
  with the same screen (`AppViewsStores`).
- **A list may ask its source for what it shows** (`AppViewRemote`): with
  `page_size` on the tab it reads a page at a time (`reload`, `loadMore`
  when the "Loading more" line comes on screen), and a source whose `run`
  takes `{list.search}` or `{filter.<field>}` searches and filters itself,
  so the app sends them (`AppViewContext.list`, `.filter`) and does not
  narrow again. The search field waits `searchDelay` (0.25 s) after the last
  key and cancels the read of what was typed before (`setSearch`). A refresh
  of such a list asks for as many rows as it holds (`keepingRows`), so it
  does not jump to the top, and the open panel stays. A tab without these
  is read whole and narrowed here, as before.
- **The rows are one `LazyVStack`** of headings and rows (`AppViewEntry`),
  and `rows(of:)` keeps what it made until the source's items change
  (`SourceState.generation`). A stack per section built every row at once:
  5,000 rows took 19 s to lay out in a debug build, and take 0.3 s now.
  Never put the rows back in a plain `VStack`, nor make them on every
  redraw.
- **An action may answer with the one row it changed** (`item`, `removed`):
  `replaceRow` swaps it where it is, in the tab on screen and its open
  panel, and nothing is read again unless the answer also names `refresh`.
- **A pick step's choices are kept apart** (`pickKey`) from a list of the
  same source: a form must not replace what a tab holds.
- **A form is a sheet of steps** (`AppViewFormSession`): the steps whose
  `when` holds for the row it was opened on, a `pick` replacing the item and
  deciding the later steps, `fields_from` read when its step opens.
  `required` is the only rule checked here (`AppViewFormState.missing`);
  everything else is the command's answer, `errors` by field drawn under
  each field, and the sheet goes to the first step that has one.
- **Which item a `{field}` means** (`AppViewContext.lookup`): the pick when
  a form has one, else the row; `{item.x}` is always the row, `{pick.x}` the
  pick, `{form.x}` a value, `{step.x}` what a note step's `source` printed.
  A source read for a form (`pick`, `fields_from`, a note's `source`) is
  sent the form's values without its secrets (`without`).
- **A filter is a menu, or with `style: segmented` a `DMTabStrip`**; an
  option with its own `when` is matched by that and not by the field
  (`AppViews.Filter.passes`). A detail panel's `lists` are read for its item
  when it opens and drawn as plain rows.
- **A secret is the command's once it is sent**: after any answer, yes or
  no, the secret fields are emptied (`submit`). The value only ever
  travels in the input of the CLI call, never in an argument.
- **`await` is the app's loop, the CLI's single look**: the first answer's
  `url` is opened in the browser, the sheet says it is waiting, and
  `apps run --await` is called on the action's `every` until `done`, the
  `timeout`, or Cancel (`closeForm` cancels the task).
- **Output shown once is a sheet of its own** (`AppViewResultSheet`): a
  secret line is hidden until asked for, and nothing of it is kept.
- **One of the person's own apps, and a third-party package's, asks before
  anything runs** (`AppViewConsent`), with the widget approvals file
  (`WidgetApprovalsFile`, Application Support, never the config folder). The
  decision is kept for the hash of the app's id and every command of the
  screen, so a changed command asks again. Until it is allowed no CLI call
  is made at all.
- **`chrome`**: a web app is drawn under `AppWebToolbar` only when
  `AppEntry.webChrome` is true, which the CLI sets: yes for the person's
  own, no for a package's. A window the page opened always has the bar.
- Demo walk `DEVMACHINE_DEMO_WALK=views` (`DemoViews`): `240`–`247` the
  window (list, a filter set, a row's panel, the other two tabs, no items, a
  failed source, the consent), `250`–`257` the sheets, `258` a search the source did and `259` the second and third page (every field type,
  errors by field, a note step, fields from a command, waiting, a pick, a
  confirm, a result). Run it with `DEVMACHINE_DEMO_THEME` and
  `DEVMACHINE_DEMO_UI_SCALE=1.1` too.

## Board apps
- **A board app is a page of Home with a place of its own**: its board is
  `<config>/boards/home/<page>.yml`, so `HomeBoardController`, the gallery,
  the editor and `devmachine widgets add --board home --page <page>` all
  work on it unchanged, and no engine or contract change was needed. The
  page also stays among Home's dots.
- **`AppModel.openApp` makes the page the first time**
  (`AppBoardPage.prepare`): a copy of the package's `default_board` when it
  reads as a `home` board, else an empty page. A file already there is never
  replaced, so a newer package does not undo what the person moved. With no
  configuration folder nothing is made and a toast says so.
- **Home may not be open yet** when an app is pressed:
  `HomeBoardController.show(pageNamed:)` remembers the page and
  `open(configDirectory:)` opens on it.

## Demo walk
- `DEVMACHINE_DEMO_WALK=apps` (`DemoApps`): `220` Home with two apps on the
  rail, `221` the web app, `222` the package's board as a page of Home,
  `223` the web app again (not reloaded), `224` the same with floating panels
  off, `225` the plus under the pointer, `226` more apps than fit, and
  `227`–`232` the dialogs, each drawn alone (add, a picked symbol, custom,
  custom with the Operator off, edit, remove). `DEVMACHINE_DEMO_APP_URL=<url>` points the web app at a page that
  answers, and `DEVMACHINE_DEMO_APP_FORGET=1` removes its data store first:
  with a local server that sets a cookie, two runs show the cookie outliving
  a launch and a third, with FORGET, shows it gone.
