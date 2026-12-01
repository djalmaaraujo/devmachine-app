import AppKit
import SwiftUI
import DevmachineCore

enum FocusAttachment: Sendable {
    case file(URL)
    case image(Data)

    /// Files first: an image copied in Finder is a file and keeps its name.
    /// Text wins over a bitmap, since apps put a picture of copied text on
    /// the pasteboard too.
    static func read(from pasteboard: NSPasteboard) -> [FocusAttachment] {
        if let urls = pasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            return urls.map(FocusAttachment.file)
        }
        if pasteboard.string(forType: .string) != nil { return [] }
        if case let .bitmap(data)? = FileUploadService.pastedImage(from: pasteboard) { return [.image(data)] }
        return []
    }
}

/// The answer field: Return sends, Shift-Return or Option-Return starts a
/// new line, and a pasted file or image goes to `onAttach` instead of the
/// text. SwiftUI's own field offers none of the three.
struct FocusAnswerEditor: NSViewRepresentable {
    @Binding var text: String
    @Binding var contentHeight: CGFloat
    let fontSize: CGFloat
    let onSubmit: () -> Void
    let onAttach: ([FocusAttachment]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let textView = AnswerTextView()
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.font = .systemFont(ofSize: fontSize)
        textView.textColor = NSColor.dm(.ink)
        textView.insertionPointColor = NSColor.dm(.ink)
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.documentView = textView
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scroll.documentView as? AnswerTextView else { return }
        textView.onSubmit = onSubmit
        textView.onAttach = onAttach
        if textView.string != text {
            textView.string = text
            textView.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
            context.coordinator.measure(textView)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: FocusAnswerEditor

        init(_ parent: FocusAnswerEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.text = textView.string
            measure(textView)
        }

        func measure(_ textView: NSTextView) {
            guard let manager = textView.layoutManager, let container = textView.textContainer else { return }
            manager.ensureLayout(for: container)
            let height = manager.usedRect(for: container).height
            if abs(parent.contentHeight - height) > 0.5 {
                DispatchQueue.main.async { self.parent.contentHeight = height }
            }
        }
    }
}

final class AnswerTextView: NSTextView {
    var onSubmit: (() -> Void)?
    var onAttach: (([FocusAttachment]) -> Void)?
    private var tookFocus = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, !tookFocus else { return }
        tookFocus = true
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window else { return }
            window.makeFirstResponder(self)
        }
    }

    override func keyDown(with event: NSEvent) {
        let isReturn = event.keyCode == 36 || event.keyCode == 76
        guard isReturn, !hasMarkedText() else { return super.keyDown(with: event) }
        if event.modifierFlags.contains(.shift) || event.modifierFlags.contains(.option) {
            insertNewlineIgnoringFieldEditor(nil)
        } else {
            onSubmit?()
        }
    }

    override func paste(_ sender: Any?) {
        let attachments = FocusAttachment.read(from: .general)
        if attachments.isEmpty {
            pasteAsPlainText(sender)
        } else {
            onAttach?(attachments)
        }
    }
}
