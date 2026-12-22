import DevmachineCore
import Foundation
import PainelKit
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

    /// PainelKit's log viewer: the lines the pattern kept, each read for its
    /// time, source and level, the matches marked, the newest at the bottom.
    private func content(_ model: LogModel) -> some View {
        let matches = Dictionary(model.lines.map { ($0.text, $0.matches) }, uniquingKeysWith: { first, _ in first })
        return PainelLogViewer(
            model.lines.map { PainelLogLine.parse($0.text, id: $0.id) }, filterable: false, summary: model.summary,
            marks: { text in
                (matches[text] ?? []).compactMap { Range(NSRange(location: $0.lowerBound, length: $0.count), in: text) }
            })
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .painelHosted(m)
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
