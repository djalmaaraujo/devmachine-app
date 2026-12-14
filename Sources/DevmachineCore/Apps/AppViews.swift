import Foundation

/// A views screen as `devmachine apps list` prints it: a closed set of
/// parts the app draws itself. The CLI's `docs/reference/app-format.md` is
/// the format; nothing here adds to it.
public struct AppViews: Equatable, Sendable, Decodable {
    public var sources: [String: Source]
    public var tabs: [Tab]
    public var details: [String: Detail]?
    public var forms: [String: Form]?

    public struct Source: Equatable, Sendable, Decodable {
        public var run: String
        public var items: String?
        public var every: String?

        /// Whether the command takes this from the list that reads it, such
        /// as `list.search` or `filter.installed`.
        public func takes(_ name: String) -> Bool { run.contains("{" + name + "}") }

        /// The seconds between two reads while the source is on screen.
        public var interval: TimeInterval? {
            guard let every, let unit = every.last, let count = Double(every.dropLast()) else { return nil }
            switch unit {
            case "s": return count
            case "m": return count * 60
            case "h": return count * 3600
            default: return nil
            }
        }
    }

    public struct Tab: Equatable, Sendable, Decodable, Identifiable {
        public var id: String
        public var title: String
        public var badge: Count?
        public var view: String
        public var source: String
        public var search: Bool?
        public var filters: [Filter]?
        /// The rows of one page: the list then reads a page at a time.
        public var pageSize: Int?
        public var group: String?
        public var row: Row?
        public var open: String?
        public var empty: Empty?
        public var fields: [Line]?
        public var actions: Actions?

        public var isList: Bool { view == "list" }

        enum CodingKeys: String, CodingKey {
            case id, title, badge, view, source, search, filters, group, row, open, empty, fields, actions
            case pageSize = "page_size"
        }
    }

    public struct Count: Equatable, Sendable, Decodable {
        public var source: String
        public var when: String?

        public init(source: String, when: String?) {
            self.source = source
            self.when = when
        }
    }

    public struct Option: Equatable, Sendable, Decodable, Hashable {
        public var value: String
        public var title: String
        /// A filter option's own condition, used in place of the field.
        public var when: String?

        public init(value: String, title: String, when: String? = nil) {
            self.value = value
            self.title = title
            self.when = when
        }

        private enum CodingKeys: String, CodingKey { case value, title, when }

        /// The format takes an option as `{value, title}` or as the bare
        /// value, which is then its title too.
        public init(from decoder: Decoder) throws {
            if let bare = try? decoder.singleValueContainer().decode(String.self) {
                self.init(value: bare, title: bare)
                return
            }
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let value = try container.decode(String.self, forKey: .value)
            self.init(
                value: value,
                title: try container.decodeIfPresent(String.self, forKey: .title) ?? value,
                when: try container.decodeIfPresent(String.self, forKey: .when))
        }
    }

    public struct Filter: Equatable, Sendable, Decodable {
        public var field: String?
        public var title: String?
        public var style: String?
        public var options: [Option]
        public var `default`: String?

        /// What the chosen values are kept under: the field, else the title.
        public var key: String { field ?? title ?? "filter" }
        public var isSegmented: Bool { style == "segmented" }

        /// Whether an item shows with this value chosen. No value shows all.
        public func passes(_ value: String, item: AppViewContext) -> Bool {
            guard !value.isEmpty, let option = options.first(where: { $0.value == value }) else { return true }
            if let when = option.when { return item.holds(when) }
            return field.map { item.lookup($0) == value } ?? true
        }
    }

    public struct Row: Equatable, Sendable, Decodable {
        public var title: String
        public var detail: String?
        public var icon: String?
        public var badges: [Badge]?
    }

    public struct Badge: Equatable, Sendable, Decodable {
        public var text: String
        public var tones: [String: String]?
        public var when: String?
    }

    public struct Empty: Equatable, Sendable, Decodable {
        public var title: String
        public var detail: String?
    }

    public struct Actions: Equatable, Sendable, Decodable {
        public var primary: Action?
        public var row: [Action]?
    }

    public struct Line: Equatable, Sendable, Decodable {
        public var title: String
        public var value: String
        public var copy: Bool?
        public var secret: Bool?
        public var when: String?
    }

    public struct Detail: Equatable, Sendable, Decodable {
        public var title: String
        public var source: String?
        public var fields: [Line]?
        public var lists: [Sublist]?
        public var actions: [Action]?
    }

    /// A short list inside a detail panel: what a source prints for the
    /// panel's item. Its rows are read, not pressed.
    public struct Sublist: Equatable, Sendable, Decodable {
        public var title: String
        public var source: String
        public var row: Row
        public var empty: Empty?
    }

    public struct Form: Equatable, Sendable, Decodable {
        public var title: String
        public var steps: [Step]?
        public var submit: Action

        public init(title: String, steps: [Step]?, submit: Action) {
            self.title = title
            self.steps = steps
            self.submit = submit
        }
    }

    public struct Step: Equatable, Sendable, Decodable {
        public var title: String?
        public var when: String?
        public var pick: Pick?
        public var fields: [Input]?
        public var fieldsFrom: String?
        public var note: String?
        /// Read when a note's step opens, for its `{step.field}`.
        public var source: String?

        enum CodingKeys: String, CodingKey {
            case title, when, pick, fields, note, source
            case fieldsFrom = "fields_from"
        }
    }

    public struct Pick: Equatable, Sendable, Decodable {
        public var source: String
        public var title: String
        public var detail: String?
        public var search: Bool?
    }

    public struct Input: Equatable, Sendable, Decodable, Identifiable {
        public var id: String
        public var title: String
        public var type: String
        public var required: Bool?
        /// Text, or from a command a list of the values a multi-select
        /// starts with.
        public var `default`: AppJSON?
        public var placeholder: String?
        public var help: String?
        public var options: [Option]?
        public var when: String?

        public var isSecret: Bool { type == "secret" }
    }

    public struct Action: Equatable, Sendable, Decodable {
        public var title: String
        public var icon: String?
        public var style: String?
        public var when: String?
        public var confirm: Confirm?
        public var run: String?
        public var await: Await?
        public var open: String?
        public var url: String?
        public var copy: String?
        public var refresh: [String]?

        public var isPrimary: Bool { style == "primary" }
        public var isDestructive: Bool { style == "destructive" }
    }

    public struct Confirm: Equatable, Sendable, Decodable {
        public var title: String?
        public var detail: String?
        public var destructive: Bool?
    }

    public struct Await: Equatable, Sendable, Decodable {
        public var run: String
        public var until: String
        public var every: String?
        public var timeout: String?

        static func seconds(_ text: String?, fallback: TimeInterval) -> TimeInterval {
            Source(run: "", items: nil, every: text).interval ?? fallback
        }

        public var interval: TimeInterval { Self.seconds(every, fallback: 3) }
        public var limit: TimeInterval { Self.seconds(timeout, fallback: 300) }
    }

    /// Every command the screen can run, sorted: what a person is asked to
    /// allow, and what the answer is remembered for.
    public var commands: [String] {
        var lines = sources.values.map(\.run)
        func add(_ action: Action?) {
            guard let action else { return }
            if let run = action.run { lines.append(run) }
            if let wait = action.await { lines.append(wait.run) }
        }
        for tab in tabs {
            add(tab.actions?.primary)
            tab.actions?.row?.forEach(add)
        }
        details?.values.forEach { $0.actions?.forEach(add) }
        forms?.values.forEach { add($0.submit) }
        return Array(Set(lines)).sorted()
    }
}

/// Where an action is written, as `devmachine apps run` names it.
public enum AppActionPath {
    public static func primary(tab: String) -> String { "tabs.\(tab).primary" }
    public static func row(tab: String, index: Int) -> String { "tabs.\(tab).row.\(index)" }
    public static func detail(_ name: String, index: Int) -> String { "details.\(name).\(index)" }
    public static func submit(form: String) -> String { "forms.\(form).submit" }
}

/// One row of a list: the item, and what the screen made of it.
public struct AppViewRow: Equatable, Sendable, Identifiable {
    public let id: String
    public let item: AppJSON
    public let title: String
    public let detail: String
    public let icon: String
    public let badges: [AppViewBadge]
    public let group: String
    /// The action drawn as a button on the row, and the rest, for its menu.
    /// Each carries its place in the screen's list of row actions.
    public let button: (index: Int, action: AppViews.Action)?
    public let menu: [(index: Int, action: AppViews.Action)]

    public static func == (a: AppViewRow, b: AppViewRow) -> Bool {
        a.id == b.id && a.item == b.item && a.title == b.title && a.detail == b.detail && a.badges == b.badges
            && a.button?.index == b.button?.index && a.menu.map(\.index) == b.menu.map(\.index)
    }
}

public struct AppViewBadge: Equatable, Sendable {
    public let text: String
    public let tone: String
}

public struct AppViewSection: Equatable, Sendable, Identifiable {
    public let title: String
    public let rows: [AppViewRow]
    public var id: String { title }
}

/// A list tab's rows for what its source printed, what is typed in the
/// search field and what the filters are set to.
/// What a list hands to its source instead of doing it here.
public struct AppViewRemote: Equatable, Sendable {
    /// The source searches: the app sends the text and does not narrow.
    public let searches: Bool
    /// The filters the source applies, by their key.
    public let filters: Set<String>
    /// The rows of one page, nil for a list read whole.
    public let pageSize: Int?

    public init(tab: AppViews.Tab, source: AppViews.Source?) {
        searches = source?.takes("list.search") ?? false
        filters = Set((tab.filters ?? []).map(\.key).filter { source?.takes("filter." + $0) ?? false })
        pageSize = tab.pageSize
    }

    public var isRemote: Bool { searches || !filters.isEmpty || pageSize != nil }

    /// What is sent for one read: the page, and what narrows it.
    public func context(search: String, chosen: [String: String], page: Int, limit: Int?, cursor: String) -> AppViewContext {
        var context = AppViewContext()
        var list: [String: AppJSON] = ["search": .string(searches ? search.trimmingCharacters(in: .whitespaces) : "")]
        if let limit {
            list["page"] = .number(Double(page))
            list["limit"] = .number(Double(limit))
            list["cursor"] = .string(cursor)
        }
        context.list = list
        context.filter = chosen.filter { filters.contains($0.key) }
        return context
    }

    /// The rows with one replaced by what an action said it is now, or
    /// dropped. A row that is not there is left alone.
    public static func replacing(_ items: [AppJSON], with item: AppJSON?, removing removed: String?) -> [AppJSON] {
        var out = items
        if let removed { out.removeAll { $0.value(at: "id")?.text == removed } }
        if let item, let id = item.value(at: "id")?.text, let index = out.firstIndex(where: { $0.value(at: "id")?.text == id }) {
            out[index] = item
        }
        return out
    }
}

public enum AppViewList {
    public static func rows(_ tab: AppViews.Tab, items: [AppJSON]) -> [AppViewRow] {
        guard let row = tab.row else { return [] }
        return items.enumerated().map { offset, item in
            let context = AppViewContext(item: item)
            let actions = Array((tab.actions?.row ?? []).enumerated()).filter { context.holds($0.element.when ?? "") }
            let button = actions.first { $0.element.isPrimary }
            let badges = (row.badges ?? []).compactMap { badge -> AppViewBadge? in
                let text = context.fill(badge.text)
                guard context.holds(badge.when ?? ""), !text.isEmpty else { return nil }
                return AppViewBadge(text: text, tone: badge.tones?[text] ?? "neutral")
            }
            let id = context.lookup("id")
            return AppViewRow(
                id: id.isEmpty ? "row-\(offset)" : id, item: item, title: context.fill(row.title),
                detail: context.fill(row.detail ?? ""), icon: context.fill(row.icon ?? ""), badges: badges,
                group: tab.group.map(context.lookup) ?? "",
                button: button.map { ($0.offset, $0.element) },
                menu: actions.filter { $0.offset != button?.offset }.map { ($0.offset, $0.element) })
        }
    }

    /// The rows a search and the chosen filter values leave. A filter with
    /// no value chosen leaves every row.
    public static func narrowed(
        _ rows: [AppViewRow], search: String, filters: [String: String], definitions: [AppViews.Filter] = []
    ) -> [AppViewRow] {
        let words = search.lowercased().split(separator: " ")
        return rows.filter { row in
            let context = AppViewContext(item: row.item)
            for (key, value) in filters where !value.isEmpty {
                if let filter = definitions.first(where: { $0.key == key }) {
                    if !filter.passes(value, item: context) { return false }
                } else if context.lookup(key) != value {
                    return false
                }
            }
            guard !words.isEmpty else { return true }
            let text = ([row.title, row.detail] + row.badges.map(\.text)).joined(separator: " ").lowercased()
            return words.allSatisfy(text.contains)
        }
    }

    /// The rows under their headings, in the order the headings first show.
    /// With no `group` there is one section with no heading.
    public static func sections(_ rows: [AppViewRow], grouped: Bool) -> [AppViewSection] {
        guard grouped else { return rows.isEmpty ? [] : [AppViewSection(title: "", rows: rows)] }
        var order: [String] = []
        var byGroup: [String: [AppViewRow]] = [:]
        for row in rows {
            if byGroup[row.group] == nil { order.append(row.group) }
            byGroup[row.group, default: []].append(row)
        }
        return order.map { AppViewSection(title: $0, rows: byGroup[$0] ?? []) }
    }

    /// The number on a tab: the items of its source, or those `when` holds for.
    public static func count(_ count: AppViews.Count, items: [AppJSON]) -> Int {
        items.filter { AppViewContext(item: $0).holds(count.when ?? "") }.count
    }
}

/// What `devmachine apps data` prints.
public struct AppViewData: Equatable, Sendable, Decodable {
    public let ok: Bool
    public let message: String?
    public let data: AppJSON?
    /// What a source read a page at a time says beside its rows.
    public let total: Int?
    public let more: Bool?
    public let next: String?

    public init(
        ok: Bool, message: String? = nil, data: AppJSON? = nil, total: Int? = nil, more: Bool? = nil, next: String? = nil
    ) {
        self.ok = ok
        self.message = message
        self.data = data
        self.total = total
        self.more = more
        self.next = next
    }

    /// Whether another page follows: what the source says, else whether
    /// this page came back full.
    public func hasMore(limit: Int) -> Bool {
        if let more { return more }
        if let next { return !next.isEmpty }
        return items.count >= limit
    }

    /// The items a list draws: the list itself, or one object as one item.
    public var items: [AppJSON] {
        if let list = data?.list { return list }
        if let data, data.object != nil { return [data] }
        return []
    }
}

/// What a command run by an action answered, as `devmachine apps run`
/// prints it.
public struct AppViewResult: Equatable, Sendable, Decodable {
    public var ok: Bool
    public var message: String?
    public var errors: [String: String]?
    public var refresh: [String]?
    public var result: Shown?
    public var url: String?
    /// One row as it is now, replaced in place; and the id of one that is
    /// gone.
    public var item: AppJSON?
    public var removed: String?

    public struct Shown: Equatable, Sendable, Decodable {
        public var title: String
        public var note: String?
        /// Nil from a command that only had a title and a note to show.
        public var fields: [AppViews.Line]?
    }

    public init(ok: Bool, message: String? = nil, errors: [String: String]? = nil) {
        self.ok = ok
        self.message = message
        self.errors = errors
    }

    /// The address to open in the browser, only when it is a web address.
    public var webURL: URL? {
        guard let url, let parsed = URL(string: url), ["http", "https"].contains(parsed.scheme?.lowercased() ?? "")
        else { return nil }
        return parsed
    }
}

/// What `devmachine apps run --await` prints.
public struct AppViewAwaited: Equatable, Sendable, Decodable {
    public let ok: Bool
    public let message: String?
    public let done: Bool?
    public let item: AppJSON?
}

/// A form as it is filled in: the steps that apply, the values typed, and
/// the errors a command sent back.
public struct AppViewFormState: Equatable, Sendable {
    public var values: [String: AppJSON] = [:]
    public var errors: [String: String] = [:]
    public var picked: AppJSON?

    public init() {}

    /// What a field starts as: its default, with the item's fields filled in.
    public static func initial(_ input: AppViews.Input, context: AppViewContext) -> AppJSON {
        let text = context.fill(input.default?.list.map { $0.map(\.text).joined(separator: ",") } ?? input.default?.text ?? "")
        switch input.type {
        case "toggle": return .bool(text == "true")
        case "multi-select": return .list(text.isEmpty ? [] : text.split(separator: ",").map { .string($0.trimmingCharacters(in: .whitespaces)) })
        default: return .string(text)
        }
    }

    /// The required fields of these that hold nothing, by id.
    public func missing(_ inputs: [AppViews.Input], context: AppViewContext) -> [String: String] {
        var out: [String: String] = [:]
        for input in inputs where input.required == true && context.holds(input.when ?? "") {
            let value = values[input.id] ?? .null
            let empty = value.list.map(\.isEmpty) ?? value.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if empty { out[input.id] = "\(input.title) is needed." }
        }
        return out
    }
}
