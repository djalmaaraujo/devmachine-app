import DevmachineCore
import SwiftUI

/// The end of a log, filtered: how many lines matched on top, and under it
/// the lines kept, the newest at the bottom, each match marked.
struct LogWidgetView: View {
    let view: WidgetView
    /// Oldest first, as the source gave them.
    let lines: [String]
    let density: WidgetDensity
    @Environment(\.dmMetrics) private var m

    var body: some View {
        switch Result(catching: { try LogFilter(pattern: view.pattern, ignoreCase: view.ignoreCase) }) {
        case let .success(filter):
            content(filter.apply(lines, tail: view.tail))
        case let .failure(error):
            SourceErrorView(state: SourceErrorPresentation.state(title: "This pattern cannot be read", error: error), density: density)
        }
    }

    private func content(_ model: LogModel) -> some View {
        VStack(alignment: .leading, spacing: m.space.xxs) {
            Text(verbatim: model.summary)
                .font(.dm(10, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Color.dmMuted)
                .lineLimit(1)
            if !model.lines.isEmpty {
                ScrollView(.vertical) {
                    Text(Self.attributed(model))
                        .font(.dm(11, design: .monospaced))
                        .foregroundStyle(Color.dmInk.opacity(0.9))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .defaultScrollAnchor(.bottomLeading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }

    /// A match is tinted and heavier: the weight says it where a colour
    /// does not.
    static func attributed(_ model: LogModel) -> AttributedString {
        var result = AttributedString()
        for (index, line) in model.lines.enumerated() {
            if index > 0 { result.append(AttributedString("\n")) }
            let text = line.text as NSString
            var cursor = 0
            for match in line.matches where match.lowerBound >= cursor && match.upperBound <= text.length {
                if match.lowerBound > cursor {
                    result.append(AttributedString(text.substring(with: NSRange(location: cursor, length: match.lowerBound - cursor))))
                }
                var piece = AttributedString(text.substring(with: NSRange(location: match.lowerBound, length: match.count)))
                piece.backgroundColor = Color.dmWarning.opacity(0.3)
                piece.foregroundColor = Color.dmInk
                piece.inlinePresentationIntent = .stronglyEmphasized
                result.append(piece)
                cursor = match.upperBound
            }
            if cursor < text.length { result.append(AttributedString(text.substring(from: cursor))) }
        }
        return result
    }
}
