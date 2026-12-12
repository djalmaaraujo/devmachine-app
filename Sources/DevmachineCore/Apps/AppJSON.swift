import Foundation

/// A JSON value as a views screen reads it: what a source printed, what a
/// form holds, what a command answered.
public indirect enum AppJSON: Equatable, Sendable, Codable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case list([AppJSON])
    case object([String: AppJSON])

    public init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if value.decodeNil() {
            self = .null
        } else if let bool = try? value.decode(Bool.self) {
            self = .bool(bool)
        } else if let number = try? value.decode(Double.self) {
            self = .number(number)
        } else if let string = try? value.decode(String.self) {
            self = .string(string)
        } else if let list = try? value.decode([AppJSON].self) {
            self = .list(list)
        } else {
            self = .object(try value.decode([String: AppJSON].self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .null: try value.encodeNil()
        case let .bool(bool): try value.encode(bool)
        case let .number(number): try value.encode(number)
        case let .string(string): try value.encode(string)
        case let .list(list): try value.encode(list)
        case let .object(object): try value.encode(object)
        }
    }

    public var object: [String: AppJSON]? {
        if case let .object(object) = self { return object }
        return nil
    }

    public var list: [AppJSON]? {
        if case let .list(list) = self { return list }
        return nil
    }

    /// The value as a screen shows and compares it. The same words as the
    /// CLI's `TextOf`, so a `when` reads alike on both sides.
    public var text: String {
        switch self {
        case .null: return ""
        case let .bool(bool): return bool ? "true" : "false"
        case let .number(number):
            return number == number.rounded() && abs(number) < 1e15 ? String(Int64(number)) : String(number)
        case let .string(string): return string
        case let .list(list): return list.map(\.text).joined(separator: ", ")
        case .object:
            let data = (try? JSONEncoder().encode(self)) ?? Data()
            return String(data: data, encoding: .utf8) ?? ""
        }
    }

    /// The value a dotted name reaches, nil when it is not there.
    public func value(at name: String) -> AppJSON? {
        var at = self
        for part in name.split(separator: ".") {
            guard let next = at.object?[String(part)] else { return nil }
            at = next
        }
        return at
    }
}

/// What a screen has at hand when it draws text or runs a command: the item
/// it is about and, in a form, the values typed into it.
public struct AppViewContext: Equatable, Sendable, Encodable {
    /// The row an action or a form was opened on.
    public var item: AppJSON
    public var values: [String: AppJSON]
    /// What a form's pick step chose: a plain `{field}` then reads it, and
    /// `{item.field}` still reads the row.
    public var pick: AppJSON?
    /// What a note step's source printed, read as `{step.field}`. It is the
    /// app's own and is never sent to a command.
    public var step: AppJSON?
    /// What a list asks its source for: the text typed, the page, the rows
    /// of one page and the cursor; and the value chosen in each filter.
    public var list: [String: AppJSON]?
    public var filter: [String: String]?

    private enum CodingKeys: String, CodingKey { case item, values, pick, list, filter }

    public init(item: AppJSON = .object([:]), values: [String: AppJSON] = [:], pick: AppJSON? = nil, step: AppJSON? = nil) {
        self.item = item.object == nil ? .object([:]) : item
        self.values = values
        self.pick = pick
        self.step = step
    }

    /// The text of a field: of the item at hand, or by its prefix of the
    /// form's values, the row, the pick or a note's source.
    public func lookup(_ name: String) -> String {
        let parts = name.split(separator: ".", maxSplits: 1).map(String.init)
        // The whole of the form, the row or the pick is never text.
        if ["form", "item", "pick", "step", "list", "filter"].contains(name) { return "" }
        if parts.count == 2 {
            switch parts[0] {
            case "form": return AppJSON.object(values).value(at: parts[1])?.text ?? ""
            case "item": return item.value(at: parts[1])?.text ?? ""
            case "pick": return pick?.value(at: parts[1])?.text ?? ""
            case "step": return step?.value(at: parts[1])?.text ?? ""
            case "list": return list?[parts[1]]?.text ?? ""
            case "filter": return filter?[parts[1]] ?? ""
            default: break
            }
        }
        return (pick ?? item).value(at: name)?.text ?? ""
    }

    /// The same without these fields of the form: what a source is sent,
    /// which never includes a secret.
    public func without(_ fields: Set<String>) -> AppViewContext {
        var copy = self
        copy.values = values.filter { !fields.contains($0.key) }
        return copy
    }

    /// Text with every `{field}` filled in. A name that is not there is
    /// empty text.
    public func fill(_ text: String) -> String {
        var out = ""
        var rest = Substring(text)
        while let open = rest.firstIndex(of: "{") {
            out += rest[..<open]
            guard let close = rest[open...].firstIndex(of: "}") else {
                out += rest[open...]
                return out
            }
            out += lookup(rest[rest.index(after: open)..<close].trimmingCharacters(in: .whitespaces))
            rest = rest[rest.index(after: close)...]
        }
        return out + rest
    }

    /// Whether a condition is true here. An empty one is; one that does not
    /// read is not.
    public func holds(_ when: String) -> Bool {
        guard !when.trimmingCharacters(in: .whitespaces).isEmpty else { return true }
        guard let condition = AppViewWhen(when) else { return false }
        return condition.holds(lookup(condition.field))
    }
}

/// The whole language of a screen's conditions: a field, one of ==, != and
/// in, and the values it is compared with.
public struct AppViewWhen: Equatable, Sendable {
    public let field: String
    public let isNot: Bool
    public let values: [String]

    public init?(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let space = trimmed.firstIndex(of: " ") else { return nil }
        field = String(trimmed[..<space])
        let rest = trimmed[space...].trimmingCharacters(in: .whitespaces)
        func unquoted(_ value: Substring) -> String {
            value.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        }
        if rest.hasPrefix("== ") {
            isNot = false
            values = [unquoted(rest.dropFirst(3))]
        } else if rest.hasPrefix("!= ") {
            isNot = true
            values = [unquoted(rest.dropFirst(3))]
        } else if rest.hasPrefix("in "), case let list = rest.dropFirst(3).trimmingCharacters(in: .whitespaces),
                  list.hasPrefix("["), list.hasSuffix("]") {
            isNot = false
            values = list.dropFirst().dropLast().split(separator: ",").map(unquoted).filter { !$0.isEmpty }
            if values.isEmpty { return nil }
        } else {
            return nil
        }
        if field.isEmpty { return nil }
    }

    public func holds(_ value: String) -> Bool { values.contains(value) != isNot }
}
