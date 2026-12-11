import AppKit
import ContinentCore
import SwiftUI

/// A plain-text editor that draws Markdown as you type: a large title line, headings, bold,
/// italics, bullets and checklists. What's saved is still the plain Markdown.
struct MarkdownEditor: NSViewRepresentable {
    @Binding var text: String

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        guard let textView = scroll.documentView as? NSTextView else { return scroll }
        textView.delegate = context.coordinator
        textView.drawsBackground = false
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.textContainerInset = NSSize(width: 0, height: 2)
        textView.insertionPointColor = .white
        textView.typingAttributes = Coordinator.base
        textView.string = text
        Coordinator.restyle(textView)
        // The panel turns key as Notes appears; put the cursor in the note once it has.
        DispatchQueue.main.async { textView.window?.makeFirstResponder(textView) }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let textView = scroll.documentView as? NSTextView, textView.string != text else { return }
        // Another note opened, or the file changed outside Continent.
        textView.string = text
        Coordinator.restyle(textView)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>

        init(text: Binding<String>) { self.text = text }

        static let bodySize: CGFloat = 13
        static var base: [NSAttributedString.Key: Any] {
            [.font: NSFont.systemFont(ofSize: bodySize), .foregroundColor: NSColor.white.withAlphaComponent(0.92)]
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            text.wrappedValue = textView.string
            Self.restyle(textView)
        }

        static func restyle(_ textView: NSTextView) {
            guard let storage = textView.textStorage else { return }
            let whole = NSRange(location: 0, length: storage.length)
            storage.beginEditing()
            storage.setAttributes(base, range: whole)
            for span in MarkdownStyler.spans(in: storage.string) where NSMaxRange(span.range) <= storage.length {
                storage.addAttributes(attributes(for: span.kind, at: span.range, in: storage), range: span.range)
            }
            storage.endEditing()
            textView.typingAttributes = base
        }

        private static func attributes(for kind: MarkdownSpan.Kind, at range: NSRange,
                                       in storage: NSTextStorage) -> [NSAttributedString.Key: Any] {
            switch kind {
            case .title:
                return [.font: NSFont.systemFont(ofSize: 16, weight: .bold)]
            case .heading(let level):
                let size: CGFloat = level == 1 ? 17 : (level == 2 ? 15 : 14)
                return [.font: NSFont.systemFont(ofSize: size, weight: .bold)]
            case .bold:
                let current = storage.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont
                return [.font: NSFontManager.shared.convert(current ?? .systemFont(ofSize: bodySize), toHaveTrait: .boldFontMask)]
            case .italic:
                let current = storage.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont
                return [.font: NSFontManager.shared.convert(current ?? .systemFont(ofSize: bodySize), toHaveTrait: .italicFontMask)]
            case .marker:
                return [.foregroundColor: NSColor.white.withAlphaComponent(0.35)]
            case .done:
                return [.foregroundColor: NSColor.white.withAlphaComponent(0.45),
                        .strikethroughStyle: NSUnderlineStyle.single.rawValue]
            }
        }
    }
}
