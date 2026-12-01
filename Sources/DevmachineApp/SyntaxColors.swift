import DevmachineCore
import HighlightSwift

/// The colours highlighted code is drawn with under a theme. A theme with
/// no `syntax` block gets highlight.js's Atom One for its appearance.
enum SyntaxColors {
    static func highlight(for theme: DMTheme) -> HighlightColors {
        guard let syntax = theme.syntax else {
            return theme.appearance == .light ? .light(.atomOne) : .dark(.atomOne)
        }
        return .custom(css: css(syntax))
    }

    static var current: HighlightColors { highlight(for: ThemeRuntime.shared.current) }

    /// `CodeText` picks between two sets by the colour scheme; the theme
    /// already decided, so both are the same.
    static var codeText: CodeTextColors {
        let colors = current
        return .custom(dark: colors, light: colors)
    }

    /// highlight.js class names grouped under the theme's nine colours.
    static let classes: [(ThemeSyntaxToken, [String])] = [
        (.comment, ["comment", "quote"]),
        (.keyword, ["keyword", "doctag", "formula", "selector-tag", "meta .hljs-keyword"]),
        (.string, ["string", "regexp", "addition", "attribute", "meta .hljs-string"]),
        (.number, ["number", "literal", "bullet", "symbol"]),
        (.type, ["type", "built_in", "title.class_", "class .hljs-title"]),
        (.function, ["title", "title.function_", "section", "link", "meta"]),
        (.variable, ["variable", "template-variable", "name", "deletion", "subst", "attr"]),
        (.constant, ["selector-class", "selector-id", "selector-attr", "selector-pseudo", "params"])
    ]

    static func css(_ syntax: [ThemeSyntaxToken: ThemeColor]) -> String {
        func hex(_ token: ThemeSyntaxToken) -> String {
            let color = syntax[token] ?? ThemeColor(red: 0.5, green: 0.5, blue: 0.5)
            return String(format: "#%06x", color.rgbHex)
        }
        var rules = ["pre code.hljs{display:block;overflow-x:auto;padding:1em}", ".hljs{color:\(hex(.text))}"]
        for (token, names) in classes {
            let selector = names.map { ".hljs-" + $0 }.joined(separator: ",")
            rules.append("\(selector){color:\(hex(token))}")
        }
        rules.append(".hljs-emphasis{font-style:italic}.hljs-strong{font-weight:700}")
        return rules.joined()
    }
}
