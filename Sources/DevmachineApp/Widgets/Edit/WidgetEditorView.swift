import SwiftUI
import DevmachineCore

/// The new-widget and edit form, for every area. Each problem shows under
/// its field; a problem with no field shows above the buttons.
struct WidgetEditorView: View {
    @ObservedObject var model: WidgetEditorModel
    let target: WidgetEditTarget
    let onDone: () -> Void
    @State private var choosing: ChoiceInput?
    @Environment(\.widgetOptionSources) private var options
    @Environment(\.dmMetrics) private var m

    var body: some View {
        if let choosing, case let .typed(form) = model.form {
            WidgetChoiceView(
                request: WidgetChoiceRequest(entryID: form.entry.id, input: choosing, title: model.heading),
                current: form.choices[choosing.name], options: options.options(choosing.source),
                onSave: { selection in
                    var next = form
                    next.choices[choosing.name] = selection.value
                    model.form = .typed(next)
                    self.choosing = nil
                },
                onCancel: { self.choosing = nil })
        } else {
            VStack(alignment: .leading, spacing: m.space.md) {
                Text(verbatim: model.heading).font(.dm(13, weight: .semibold))
                ScrollView {
                    VStack(alignment: .leading, spacing: m.space.md) { fields }
                }
                .frame(maxHeight: m.pt(420))
                if let message = model.formProblem {
                    DMBanner(message: message, lineLimit: 4) { EmptyView() }
                }
                HStack {
                    Spacer()
                    DMButton("Cancel", variant: .outline, size: .small, action: onDone)
                    DMButton("Save", variant: .primary, size: .small) { if model.save(to: target) { onDone() } }
                }
            }
            .padding(m.space.lg)
            .frame(minWidth: 0, idealWidth: m.card.sheet, maxWidth: m.card.sheet)
        }
    }

    @ViewBuilder
    private var fields: some View {
        switch model.form {
        case let .inline(form, old):
            inlineFields(form, old: old)
        case let .basics(form):
            field("Title", "title") {
                TextField("Title", text: Binding(get: { form.title }, set: { v in
                    var next = form
                    next.title = v
                    model.form = .basics(next)
                })).dmField()
            }
            if let every = form.every {
                everyField(every, label: form.everyLabel()) { v in
                    var next = form
                    next.every = v
                    model.form = .basics(next)
                }
            }
            Text(verbatim: "Edit the rest in \(model.fileName).").font(.dm(11)).foregroundStyle(Color.dmMuted)
        case let .typed(form):
            typedFields(form)
        case let .titleOnly(entry, title):
            field("Title", "title") {
                TextField(WidgetTitle.make(type: entry.type), text: Binding(
                    get: { title }, set: { model.form = .titleOnly(entry, title: $0) })).dmField()
            }
            Text(verbatim: "The packages release does not list this widget, so only its title can change here.")
                .font(.dm(11))
                .foregroundStyle(Color.dmMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func inlineFields(_ form: InlineWidgetForm, old: InlineWidget?) -> some View {
        let set = { (change: (inout InlineWidgetForm) -> Void) in
            var next = form
            change(&next)
            model.form = .inline(next, old: old)
        }
        field("Title", "title") { TextField("Title", text: Binding(get: { form.title }, set: { v in set { $0.title = v } })).dmField() }
        if form.fields.contains("view"), form.template != .command {
            field("Drawn as", "view") {
                Picker(selection: Binding(get: { form.view }, set: { v in set { $0.view = v } })) {
                    ForEach(form.template.drawings, id: \.self) { kind in
                        Text(verbatim: PainelViews.kind(kind)?.title ?? form.template.title).tag(kind)
                    }
                } label: {
                    EmptyView()
                }
            }
        }
        painelFields(form, set: set)
        switch form.template {
        case .command:
            commandFields(form, old: old)
            targetPicker(form.target) { v in set { $0.target = v } }
            everyField(form.every, label: form.everyLabel()) { v in set { $0.every = v } }
            field("Output", "parse") {
                Picker(selection: Binding(get: { form.parse }, set: { v in set { $0.parse = v } })) {
                    ForEach(["text", "lines", "number", "json", "ansi"], id: \.self) { Text(verbatim: $0).tag($0) }
                } label: {
                    EmptyView()
                }
            }
            viewPicker(form) { v in set { $0.view = v } }
            if form.fields.contains("pattern") {
                field("Only the lines that match (a regular expression; empty: every line)", "pattern") {
                    TextField("error|timeout", text: Binding(get: { form.pattern }, set: { v in set { $0.pattern = v } })).dmField()
                }
                field("Case", "ignoreCase") {
                    Toggle("Upper and lower case are the same", isOn: Binding(get: { form.ignoreCase }, set: { v in set { $0.ignoreCase = v } }))
                }
                field("Lines kept, 1 to 2000 (empty: 200)", "tail") {
                    TextField("200", text: Binding(get: { form.tail }, set: { v in set { $0.tail = v } })).dmField()
                }
            }
            if form.fields.contains("value") {
                field("Value", "value") {
                    TextField("{{json.used}}", text: Binding(get: { form.value }, set: { v in set { $0.value = v } })).dmField()
                }
            }
        case .stat:
            metricSourceFields(form, old: old)
            numberLookFields(form, old: old)
            field("Change since, 1m to 24h (empty: 1h)", "window") {
                TextField("1h", text: Binding(get: { form.window }, set: { v in set { $0.window = v } })).dmField()
            }
            field("A rise is", "good") {
                Picker(selection: Binding(get: { form.good }, set: { v in set { $0.good = v } })) {
                    Text(verbatim: "Good").tag(GoodDirection.up.rawValue)
                    Text(verbatim: "Bad").tag(GoodDirection.down.rawValue)
                    Text(verbatim: "Neither").tag(GoodDirection.none.rawValue)
                } label: {
                    EmptyView()
                }
                .pickerStyle(.segmented)
            }
            thresholdFields(form, old: old)
        case .progress:
            metricSourceFields(form, old: old)
            field("Goal: a number, or a field such as {{json.total}} (empty: 100)", "goal") {
                TextField("100", text: Binding(get: { form.goal }, set: { v in set { $0.goal = v } })).dmField()
            }
            numberLookFields(form, old: old)
            thresholdFields(form, old: old, of: "percent of the goal")
        case .uptime:
            metricSourceFields(form, old: old)
            ruleFields(form, old: old)
            field("Window, 10m to 168h (empty: 24h)", "window") {
                TextField("24h", text: Binding(get: { form.window }, set: { v in set { $0.window = v } })).dmField()
            }
            field("Slices, 4 to 120 (empty: 48)", "slices") {
                TextField("48", text: Binding(get: { form.slices }, set: { v in set { $0.slices = v } })).dmField()
            }
            Text(verbatim: "The history fills only while the widget is on screen.")
                .font(.dm(11))
                .foregroundStyle(Color.dmMuted)
        case .grid:
            metricSourceFields(form, old: old)
            itemsField(form, old: old)
            field("Name of each item (empty: {{item.name}})", "itemName") {
                TextField("{{item.name}}", text: Binding(get: { form.itemName }, set: { v in set { $0.itemName = v } })).dmField()
            }
            field("State of each item (empty: {{item.state}})", "itemState") {
                TextField("{{item.state}}", text: Binding(get: { form.itemState }, set: { v in set { $0.itemState = v } })).dmField()
            }
            ruleFields(form, old: old)
        case .top:
            metricSourceFields(form, old: old)
            itemsField(form, old: old)
            field("Name of each item (empty: {{item.name}})", "itemName") {
                TextField("{{item.name}}", text: Binding(get: { form.itemName }, set: { v in set { $0.itemName = v } })).dmField()
            }
            field("Number of each item", "value") {
                TextField("{{item.cpu}}", text: Binding(get: { form.value }, set: { v in set { $0.value = v } })).dmField()
            }
            field("Rows, 1 to 50 (empty: 5)", "limit") {
                TextField("5", text: Binding(get: { form.limit }, set: { v in set { $0.limit = v } })).dmField()
            }
            field("Order", "sort") {
                Picker(selection: Binding(get: { form.sort }, set: { v in set { $0.sort = v } })) {
                    Text(verbatim: "Largest first").tag(TopSort.desc.rawValue)
                    Text(verbatim: "Smallest first").tag(TopSort.asc.rawValue)
                    Text(verbatim: "As listed").tag(TopSort.none.rawValue)
                } label: {
                    EmptyView()
                }
                .pickerStyle(.segmented)
            }
            numberLookFields(form, old: old)
            thresholdFields(form, old: old)
        case .heatmap:
            metricSourceFields(form, old: old)
            itemsField(form, old: old)
            field("Day or time of each item (empty: {{item.date}})", "itemDate") {
                TextField("{{item.date}}", text: Binding(get: { form.itemDate }, set: { v in set { $0.itemDate = v } })).dmField()
            }
            field("Number of each item (empty: {{item.value}}; an item with none counts as 1)", "value") {
                TextField("{{item.value}}", text: Binding(get: { form.value }, set: { v in set { $0.value = v } })).dmField()
            }
            numberLookFields(form, old: old)
        case .timeseries:
            metricSourceFields(form, old: old)
            numberLookFields(form, old: old)
            field("Opens on", "range") {
                Picker(selection: Binding(get: { form.range }, set: { v in set { $0.range = v } })) {
                    Text(verbatim: "The last hour").tag(TimeSeriesRange.hour.rawValue)
                    Text(verbatim: "The last 24 hours").tag(TimeSeriesRange.day.rawValue)
                    Text(verbatim: "The last 7 days").tag(TimeSeriesRange.week.rawValue)
                } label: {
                    EmptyView()
                }
                .pickerStyle(.segmented)
            }
        case .urlStatus, .webPage:
            field("Address", "url") {
                TextField("https://example.com", text: Binding(get: { form.url }, set: { v in set { $0.url = v } })).dmField()
            }
            everyField(form.every, label: form.everyLabel()) { v in set { $0.every = v } }
            if form.template == .webPage {
                field("Zoom", "zoom") { TextField("1", text: Binding(get: { form.zoom }, set: { v in set { $0.zoom = v } })).dmField() }
                field("Border", "border") {
                    Toggle("Show the card and its title around the page", isOn: Binding(get: { form.border }, set: { v in set { $0.border = v } }))
                }
            }
        case .prompt:
            field("Coding agent", "harness") {
                Picker(selection: Binding(get: { form.harness }, set: { v in set { $0.chooseHarness(v) } })) {
                    ForEach(WidgetContract.current.sources["prompt"]?.fields["harness"]?.values ?? [], id: \.self) {
                        Text(verbatim: $0).tag($0)
                    }
                } label: {
                    EmptyView()
                }
            }
            permissionModePicker(form) { v in set { $0.choosePermissionMode(v) } }
            field("Prompt", "prompt") {
                TextField("Summarise the log", text: Binding(get: { form.prompt }, set: { v in set { $0.prompt = v } }), axis: .vertical)
                    .lineLimit(3...8).dmField()
            }
            targetPicker(form.target) { v in set { $0.target = v } }
            everyField(form.every, label: form.everyLabel(), locked: form.everyLocked()) { v in set { $0.every = v } }
        case .session:
            targetPicker(form.target) { v in set { $0.target = v } }
            field("Session", "session") {
                TextField("main", text: Binding(get: { form.session }, set: { v in set { $0.session = v } })).dmField()
            }
            everyField(form.every, label: form.everyLabel()) { v in set { $0.every = v } }
        case .button:
            commandFields(form, old: old)
            targetPicker(form.target) { v in set { $0.target = v } }
            tileFields(form, old: old)
        case .launcher:
            field("Opens", "launchKind") {
                Picker(selection: Binding(get: { form.launchKind }, set: { v in set { $0.launchKind = v } })) {
                    Text(verbatim: "A web page").tag(LaunchKind.url)
                    Text(verbatim: "A session").tag(LaunchKind.session)
                    Text(verbatim: "A workspace").tag(LaunchKind.workspace)
                } label: {
                    EmptyView()
                }
                .pickerStyle(.segmented)
            }
            if form.launchKind == .url {
                field("Address", "url") {
                    TextField("https://example.com", text: Binding(get: { form.url }, set: { v in set { $0.url = v } })).dmField()
                }
            } else {
                field("Workspace", "launchWorkspace") {
                    Picker(selection: Binding(get: { form.launchWorkspace }, set: { v in set { $0.launchWorkspace = v } })) {
                        if form.launchKind == .session { Text(verbatim: "This Mac").tag("") }
                        ForEach(options.options(.workspaces)) { Text(verbatim: $0.label).tag($0.id) }
                        if !form.launchWorkspace.isEmpty, !options.options(.workspaces).contains(where: { $0.id == form.launchWorkspace }) {
                            Text(verbatim: "\(form.launchWorkspace) (not found)").tag(form.launchWorkspace)
                        }
                    } label: {
                        EmptyView()
                    }
                }
                if form.launchKind == .session {
                    field("Session", "session") {
                        TextField("main", text: Binding(get: { form.session }, set: { v in set { $0.session = v } })).dmField()
                    }
                }
            }
            tileFields(form, old: old)
        case .buttons:
            ForEach(Array(form.gridButtons.enumerated()), id: \.element.id) { index, button in
                field("Button \(index + 1)", InlineWidgetForm.buttonField(index)) {
                    HStack(spacing: m.space.sm) {
                        TextField("Label", text: Binding(get: { button.label }, set: { v in set { $0.gridButtons[index].label = v } })).dmField()
                        TextField("Icon", text: Binding(get: { button.icon }, set: { v in set { $0.gridButtons[index].icon = v } })).dmField()
                    }
                    TextField("Shell line, such as say hello", text: Binding(get: { button.line }, set: { v in set { $0.gridButtons[index].line = v } })).dmField()
                    HStack {
                        Toggle("Hold to run", isOn: Binding(get: { button.hold }, set: { v in set { $0.gridButtons[index].hold = v } }))
                        Spacer()
                        if form.gridButtons.count > 1 {
                            DMButton("Remove", variant: .ghostDanger, size: .small) { set { $0.gridButtons.remove(at: index) } }
                        }
                    }
                }
            }
            field("Buttons", "buttons") {
                DMButton("Add a button", systemImage: "plus", variant: .outline, size: .small) {
                    set { $0.gridButtons.append(GridButtonForm()) }
                }
                .disabled(form.gridButtons.count >= InlineWidgetForm.mostGridButtons)
            }
            field("Columns, 1 to 6 (empty: as fits best)", "columns") {
                TextField("", text: Binding(get: { form.columns }, set: { v in set { $0.columns = v } })).dmField()
            }
            targetPicker(form.target) { v in set { $0.target = v } }
        case .select:
            field("Shell line that prints the current option", "shellLine") {
                TextField("cat /tmp/fan", text: Binding(get: { form.shellLine }, set: { v in set { $0.shellLine = v } })).dmField()
            }
            ForEach(Array(form.gridButtons.enumerated()), id: \.element.id) { index, option in
                field("Option \(index + 1)", InlineWidgetForm.buttonField(index)) {
                    HStack(spacing: m.space.sm) {
                        TextField("Label", text: Binding(get: { option.label }, set: { v in set { $0.gridButtons[index].label = v } })).dmField()
                        TextField("The state reads (empty: the label)", text: Binding(get: { option.value }, set: { v in set { $0.gridButtons[index].value = v } })).dmField()
                    }
                    TextField("Shell line that chooses it, such as echo low > /tmp/fan", text: Binding(get: { option.line }, set: { v in set { $0.gridButtons[index].line = v } })).dmField()
                    if form.gridButtons.count > 2 {
                        DMButton("Remove", variant: .ghostDanger, size: .small) { set { $0.gridButtons.remove(at: index) } }
                    }
                }
            }
            field("Options", "buttons") {
                DMButton("Add an option", systemImage: "plus", variant: .outline, size: .small) {
                    set { $0.gridButtons.append(GridButtonForm()) }
                }
                .disabled(form.gridButtons.count >= InlineWidgetForm.mostGridButtons)
            }
            targetPicker(form.target) { v in set { $0.target = v } }
            everyField(form.every, label: form.everyLabel()) { v in set { $0.every = v } }
            tileFields(form, old: old)
        case .slider:
            field("Shell line that prints the value now", "shellLine") {
                TextField("cat /tmp/volume", text: Binding(get: { form.shellLine }, set: { v in set { $0.shellLine = v } })).dmField()
            }
            field("Shell line that sets it; the value is $DM_INPUT_VALUE", "setLine") {
                TextField("echo \"$DM_INPUT_VALUE\" > /tmp/volume", text: Binding(get: { form.setLine }, set: { v in set { $0.setLine = v } })).dmField()
            }
            HStack(alignment: .top, spacing: m.space.sm) {
                field("From (empty: 0)", "sliderMin") {
                    TextField("0", text: Binding(get: { form.sliderMin }, set: { v in set { $0.sliderMin = v } })).dmField()
                }
                field("To (empty: 100)", "sliderMax") {
                    TextField("100", text: Binding(get: { form.sliderMax }, set: { v in set { $0.sliderMax = v } })).dmField()
                }
                field("Step (empty: 1)", "sliderStep") {
                    TextField("1", text: Binding(get: { form.sliderStep }, set: { v in set { $0.sliderStep = v } })).dmField()
                }
            }
            field("Unit", "unit") {
                TextField("%", text: Binding(get: { form.unit }, set: { v in set { $0.unit = v } })).dmField()
            }
            targetPicker(form.target) { v in set { $0.target = v } }
            everyField(form.every, label: form.everyLabel()) { v in set { $0.every = v } }
            tileFields(form, old: old)
        case .toggle:
            field("Shell line that prints the state", "shellLine") {
                TextField("pmset -g | grep -c 'sleep 0'", text: Binding(get: { form.shellLine }, set: { v in set { $0.shellLine = v } })).dmField()
            }
            field("It is on when the output is", "isOn") {
                TextField("on, true, yes or 1; or a rule such as == \"up\" or > 0", text: Binding(get: { form.isOn }, set: { v in set { $0.isOn = v } })).dmField()
            }
            field("Shell line that turns it on", "turnOnLine") {
                TextField("caffeinate -d &", text: Binding(get: { form.turnOnLine }, set: { v in set { $0.turnOnLine = v } })).dmField()
            }
            field("Shell line that turns it off", "turnOffLine") {
                TextField("killall caffeinate", text: Binding(get: { form.turnOffLine }, set: { v in set { $0.turnOffLine = v } })).dmField()
            }
            targetPicker(form.target) { v in set { $0.target = v } }
            everyField(form.every, label: form.everyLabel()) { v in set { $0.every = v } }
            tileFields(form, old: old)
        }
    }

    @ViewBuilder
    private func commandFields(_ form: InlineWidgetForm, old: InlineWidget?) -> some View {
        let set = { (change: (inout InlineWidgetForm) -> Void) in
            var next = form
            change(&next)
            model.form = .inline(next, old: old)
        }
        Picker("Runs", selection: Binding(get: { form.commandStyle }, set: { v in set { $0.commandStyle = v } })) {
            Text(verbatim: "A program").tag(CommandStyle.program)
            Text(verbatim: "A shell line").tag(CommandStyle.shell)
        }
        .pickerStyle(.segmented)
        if form.commandStyle == .shell {
            field("Shell line", "shellLine") {
                TextField("df -h | tail -1", text: Binding(get: { form.shellLine }, set: { v in set { $0.shellLine = v } })).dmField()
            }
        } else {
            field("Program", "run") { TextField("df", text: Binding(get: { form.run }, set: { v in set { $0.run = v } })).dmField() }
            field("Arguments, one per line", "args") {
                TextField("-h", text: Binding(get: { form.args }, set: { v in set { $0.args = v } }), axis: .vertical)
                    .lineLimit(2...6).dmField()
            }
        }
    }

    /// A dashboard template's command: the Command form's own fields, with
    /// the outputs its view takes.
    @ViewBuilder
    private func metricSourceFields(_ form: InlineWidgetForm, old: InlineWidget?) -> some View {
        let set = { (change: (inout InlineWidgetForm) -> Void) in
            var next = form
            change(&next)
            model.form = .inline(next, old: old)
        }
        commandFields(form, old: old)
        targetPicker(form.target) { v in set { $0.target = v } }
        everyField(form.every, label: form.everyLabel()) { v in set { $0.every = v } }
        if form.fields.contains("parse") {
            field("Output", "parse") {
                Picker(selection: Binding(get: { form.parse }, set: { v in set { $0.parse = v } })) {
                    ForEach(form.template.metricParses, id: \.self) { Text(verbatim: $0).tag($0) }
                } label: {
                    EmptyView()
                }
            }
        }
        if form.fields.contains("value"), form.template != .top, form.template != .heatmap {
            field("Value", "value") {
                TextField("{{json.used}}", text: Binding(get: { form.value }, set: { v in set { $0.value = v } })).dmField()
            }
        }
    }

    @ViewBuilder
    private func numberLookFields(_ form: InlineWidgetForm, old: InlineWidget?) -> some View {
        let set = { (change: (inout InlineWidgetForm) -> Void) in
            var next = form
            change(&next)
            model.form = .inline(next, old: old)
        }
        field("Read as", "format") {
            Picker(selection: Binding(get: { form.format }, set: { v in set { $0.format = v } })) {
                ForEach(WidgetContract.current.views[form.view]?.fields?["format"]?.values ?? [], id: \.self) {
                    Text(verbatim: $0).tag($0)
                }
            } label: {
                EmptyView()
            }
        }
        if form.format == NumberFormat.plain.rawValue {
            field("Unit", "unit") {
                TextField("req/s", text: Binding(get: { form.unit }, set: { v in set { $0.unit = v } })).dmField()
            }
        }
    }

    @ViewBuilder
    private func thresholdFields(_ form: InlineWidgetForm, old: InlineWidget?, of what: String = "value") -> some View {
        let set = { (change: (inout InlineWidgetForm) -> Void) in
            var next = form
            change(&next)
            model.form = .inline(next, old: old)
        }
        field("Amber from this \(what)", "warn") {
            TextField("", text: Binding(get: { form.warn }, set: { v in set { $0.warn = v } })).dmField()
        }
        field("Red from this \(what) (below amber: a low one is the bad one)", "crit") {
            TextField("", text: Binding(get: { form.crit }, set: { v in set { $0.crit = v } })).dmField()
        }
    }

    /// Where the JSON array is, for a view that draws one item at a time.
    @ViewBuilder
    private func itemsField(_ form: InlineWidgetForm, old: InlineWidget?) -> some View {
        field("The list in the JSON (empty: the answer is the list)", "items") {
            TextField("{{json.services}}", text: Binding(get: { form.items }, set: { v in
                var next = form
                next.items = v
                model.form = .inline(next, old: old)
            })).dmField()
        }
    }

    /// The rules that read a state as up or as a warning; anything else is
    /// down.
    @ViewBuilder
    private func ruleFields(_ form: InlineWidgetForm, old: InlineWidget?) -> some View {
        let set = { (change: (inout InlineWidgetForm) -> Void) in
            var next = form
            change(&next)
            model.form = .inline(next, old: old)
        }
        field("It is up when (empty: ok, up, running, true, or a number above 0)", "okRule") {
            TextField("== \"up\" or < 300", text: Binding(get: { form.okRule }, set: { v in set { $0.okRule = v } })).dmField()
        }
        field("It is a warning when", "warnRule") {
            TextField("== \"degraded\"", text: Binding(get: { form.warnRule }, set: { v in set { $0.warnRule = v } })).dmField()
        }
    }

    @ViewBuilder
    private func tileFields(_ form: InlineWidgetForm, old: InlineWidget?) -> some View {
        let set = { (change: (inout InlineWidgetForm) -> Void) in
            var next = form
            change(&next)
            model.form = .inline(next, old: old)
        }
        field("Icon, an SF Symbol name", "icon") {
            TextField("play.fill", text: Binding(get: { form.icon }, set: { v in set { $0.icon = v } })).dmField()
        }
        field("Label", "label") {
            TextField(form.title.isEmpty ? "The title" : form.title, text: Binding(get: { form.label }, set: { v in set { $0.label = v } })).dmField()
        }
        if form.fields.contains("hold") {
            field("Hold", "hold") {
                Toggle("Run only after the tile is held for a second", isOn: Binding(get: { form.hold }, set: { v in set { $0.hold = v } }))
            }
        }
    }

    @ViewBuilder
    private func typedFields(_ form: TypedEntryForm) -> some View {
        let set = { (change: (inout TypedEntryForm) -> Void) in
            var next = form
            change(&next)
            model.form = .typed(next)
        }
        field("Title", "title") {
            TextField(WidgetTitle.make(type: form.entry.type), text: Binding(get: { form.title }, set: { v in set { $0.title = v } })).dmField()
        }
        field(form.everyLabel(catalog: target.editCatalog ?? WidgetCatalog(engine: WidgetContract.current.engine, packagesRelease: "", widgets: [])), "every") {
            TextField(form.everyPlaceholder, text: Binding(get: { form.every }, set: { v in set { $0.every = v } })).dmField()
        }
        ForEach(form.choiceInputs) { input in
            field(WidgetTitle.make(type: input.name), "input.\(input.name)") {
                HStack {
                    Text(verbatim: chosenText(form.choices[input.name], many: input.many)).font(.dm(12))
                    Spacer()
                    DMButton("Choose…", variant: .outline, size: .small) { choosing = input }
                }
            }
        }
        ForEach(form.plainInputs, id: \.name) { item in
            let name = item.name
            let input = item.input
            if input.type == "boolean" {
                Toggle(isOn: Binding(get: { form.flags[name] ?? false }, set: { v in set { $0.flags[name] = v } })) {
                    Text(verbatim: WidgetTitle.make(type: name))
                }
                .toggleStyle(.checkbox)
            } else {
                field(WidgetTitle.make(type: name), "input.\(name)") {
                    TextField(input.defaultValue?.text ?? input.summary, text: Binding(
                        get: { form.texts[name] ?? "" }, set: { v in set { $0.texts[name] = v } })).dmField()
                }
            }
        }
    }

    private func chosenText(_ value: BoardScalar?, many: Bool) -> String {
        guard let value else { return many ? "All" : "First available" }
        return value.listValue?.joined(separator: ", ") ?? value.text
    }

    /// A PainelKit view's own fields, beside its family's.
    @ViewBuilder
    private func painelFields(_ form: InlineWidgetForm, set: @escaping ((inout InlineWidgetForm) -> Void) -> Void) -> some View {
        let fields = form.fields
        if fields.contains("icon"), !form.template.isControl {
            field("Icon (an SF Symbol)", "icon") {
                TextField("chart.line.uptrend.xyaxis", text: Binding(get: { form.icon }, set: { v in set { $0.icon = v } })).dmField()
            }
        }
        if fields.contains("labels") {
            field("Labels of the points (a list; empty: 1, 2, 3…)", "labels") {
                TextField("{{json.hours}}", text: Binding(get: { form.labels }, set: { v in set { $0.labels = v } })).dmField()
            }
        }
        if fields.contains("itemDetail") {
            field("Detail of each item (empty: its state)", "itemDetail") {
                TextField("{{item.detail}}", text: Binding(get: { form.itemDetail }, set: { v in set { $0.itemDetail = v } })).dmField()
            }
        }
        if fields.contains("itemTime") {
            field("Time of each item", "itemTime") {
                TextField("{{item.time}}", text: Binding(get: { form.itemTime }, set: { v in set { $0.itemTime = v } })).dmField()
            }
        }
    }

    private func field<Content: View>(_ label: String, _ key: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: m.space.xxs) {
            Text(verbatim: label).font(.dm(11, weight: .semibold))
            content()
            if let message = model.problem(for: key) {
                Text(verbatim: message).font(.dm(11)).foregroundStyle(Color.dmDanger).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func everyField(_ value: String, label: String, locked: Bool = false, set: @escaping (String) -> Void) -> some View {
        field(label, "every") {
            TextField("60s", text: Binding(get: { value }, set: set)).dmField().disabled(locked)
            if locked {
                Text(verbatim: "A mode with no checks runs only when you press ▶.")
                    .font(.dm(11))
                    .foregroundStyle(Color.dmMuted)
            }
        }
    }

    private func targetPicker(_ value: WidgetTarget, set: @escaping (WidgetTarget) -> Void) -> some View {
        field("Runs on", "target") {
            Picker(selection: Binding(get: { value }, set: set)) {
                Text(verbatim: "This Mac").tag(WidgetTarget.local)
                ForEach(options.options(.machines)) { Text(verbatim: "Machine \($0.label)").tag(WidgetTarget.machine($0.id)) }
                ForEach(options.options(.workspaces)) { Text(verbatim: "Workspace \($0.label)").tag(WidgetTarget.workspace($0.id)) }
            } label: {
                EmptyView()
            }
        }
    }

    private func permissionModePicker(_ form: InlineWidgetForm, set: @escaping (String) -> Void) -> some View {
        field("Permission mode", "permissionMode") {
            Picker(selection: Binding(get: { form.permissionMode }, set: set)) {
                Text(verbatim: "Coding agent default").tag("")
                ForEach(form.permissionModes(), id: \.self) { mode in
                    Text(verbatim: PermissionModes.isDangerous(mode) ? "\(mode) (no checks)" : mode).tag(mode)
                }
            } label: {
                EmptyView()
            }
            if form.everyLocked(), let harness = PromptHarness(rawValue: form.harness) {
                DMBanner(
                    message: PermissionModes.warning(form.permissionMode, harness: harness),
                    systemImage: "exclamationmark.octagon.fill", tint: Color.dmDanger, lineLimit: 4
                ) { EmptyView() }
            }
        }
    }

    private func viewPicker(_ form: InlineWidgetForm, set: @escaping (String) -> Void) -> some View {
        let layout = WidgetContract.current.layout(of: model.surface)
        return field("Shown as", "view") {
            Picker(selection: Binding(get: { form.view }, set: set)) {
                ForEach(InlineWidgetForm.views(for: form.parse, layout: layout), id: \.self) { Text(verbatim: $0).tag($0) }
            } label: {
                EmptyView()
            }
        }
    }
}

/// The editor for one request on one board; nil model means nothing to edit.
struct WidgetEditorSheet: View {
    let target: WidgetEditTarget
    let onDone: () -> Void
    @StateObject private var model: WidgetEditorModelBox

    init(request: WidgetEditRequest, target: WidgetEditTarget, onDone: @escaping () -> Void) {
        self.target = target
        self.onDone = onDone
        _model = StateObject(wrappedValue: WidgetEditorModelBox(WidgetEditorModel(request: request, target: target)))
    }

    var body: some View {
        if let editor = model.model {
            WidgetEditorView(model: editor, target: target, onDone: onDone)
        } else {
            WidgetPlaceholderView(
                icon: "pencil.slash", title: "Nothing to edit",
                detail: "This widget is no longer on the board.",
                actionTitle: "Close", action: onDone)
        }
    }
}

@MainActor
final class WidgetEditorModelBox: ObservableObject {
    let model: WidgetEditorModel?
    init(_ model: WidgetEditorModel?) { self.model = model }
}

extension NewWidgetHandoff {
    /// The gallery's "New widget" action: hold the pick, close the popover.
    static func chooser(
        _ handoff: Binding<NewWidgetHandoff>, closing shows: Binding<Bool>
    ) -> (InlineWidgetTemplate) -> Void {
        { template in
            handoff.wrappedValue.choose(template)
            shows.wrappedValue = false
        }
    }

    static func drawnChooser(
        _ handoff: Binding<NewWidgetHandoff>, closing shows: Binding<Bool>
    ) -> (InlineWidgetTemplate, String) -> Void {
        { template, view in
            handoff.wrappedValue.choose(template, drawnAs: view)
            shows.wrappedValue = false
        }
    }
}

extension View {
    /// On the gallery popover's content: when it disappears, open the editor
    /// for the template picked in it, if any.
    func opensNewWidget(_ handoff: Binding<NewWidgetHandoff>, into editing: Binding<WidgetEditRequest?>) -> some View {
        onDisappear {
            if let request = handoff.wrappedValue.galleryGone() { editing.wrappedValue = request }
        }
    }
}
