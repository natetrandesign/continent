import Foundation

/// Where to style a note's Markdown as it's typed. The text itself stays plain Markdown;
/// these spans only say how to draw it.
public struct MarkdownSpan: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// The note's first line, when it isn't already a heading.
        case title
        case heading(level: Int)
        case bold
        case italic
        /// "#", "-", "**", "- [ ]" and other syntax, drawn dimmer.
        case marker
        /// A checked checklist item's text.
        case done
    }

    public var range: NSRange
    public var kind: Kind

    public init(_ range: NSRange, _ kind: Kind) {
        self.range = range
        self.kind = kind
    }
}

public enum MarkdownStyler {
    public static func spans(in text: String) -> [MarkdownSpan] {
        let ns = text as NSString
        var spans: [MarkdownSpan] = []
        var lineStart = 0
        var isFirstLine = true
        // Each pass consumes one line, newline included, so lineStart always moves forward.
        while lineStart < ns.length {
            let lineRange = ns.lineRange(for: NSRange(location: lineStart, length: 0))
            var contentLength = lineRange.length
            while contentLength > 0, let scalar = UnicodeScalar(ns.character(at: lineRange.location + contentLength - 1)),
                  CharacterSet.newlines.contains(scalar) {
                contentLength -= 1
            }
            let line = NSRange(location: lineRange.location, length: contentLength)
            spans += lineSpans(ns.substring(with: line), at: line.location, isFirstLine: isFirstLine)
            isFirstLine = false
            lineStart = NSMaxRange(lineRange)
        }
        return spans
    }

    private static func lineSpans(_ line: String, at offset: Int, isFirstLine: Bool) -> [MarkdownSpan] {
        let ns = line as NSString
        var spans: [MarkdownSpan] = []
        if let heading = match(#"^(#{1,3}) "#, in: line) {
            let level = heading.range(at: 1).length
            spans.append(MarkdownSpan(NSRange(location: offset, length: ns.length), .heading(level: level)))
            spans.append(MarkdownSpan(NSRange(location: offset, length: heading.range.length), .marker))
            return spans
        }
        if isFirstLine, ns.length > 0 {
            spans.append(MarkdownSpan(NSRange(location: offset, length: ns.length), .title))
        }
        if let check = match(#"^\s*[-*] \[([ xX])\] "#, in: line) {
            spans.append(MarkdownSpan(NSRange(location: offset, length: check.range.length), .marker))
            if ns.substring(with: check.range(at: 1)).lowercased() == "x" {
                let rest = NSRange(location: offset + check.range.length, length: ns.length - check.range.length)
                if rest.length > 0 { spans.append(MarkdownSpan(rest, .done)) }
            }
        } else if let bullet = match(#"^\s*(?:[-*]|\d+\.) "#, in: line) {
            spans.append(MarkdownSpan(NSRange(location: offset, length: bullet.range.length), .marker))
        }
        spans += inline(#"\*\*(?=\S)(.+?)(?<=\S)\*\*"#, kind: .bold, markerLength: 2, in: line, at: offset)
        spans += inline(#"(?<![*\w])[*_](?=\S)([^*_]+?)(?<=\S)[*_](?![*\w])"#, kind: .italic, markerLength: 1, in: line, at: offset)
        return spans
    }

    private static func inline(_ pattern: String, kind: MarkdownSpan.Kind, markerLength: Int,
                               in line: String, at offset: Int) -> [MarkdownSpan] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: line, range: NSRange(location: 0, length: (line as NSString).length)).flatMap { found in
            let whole = found.range
            return [
                MarkdownSpan(NSRange(location: offset + whole.location, length: whole.length), kind),
                MarkdownSpan(NSRange(location: offset + whole.location, length: markerLength), .marker),
                MarkdownSpan(NSRange(location: offset + NSMaxRange(whole) - markerLength, length: markerLength), .marker),
            ]
        }
    }

    private static func match(_ pattern: String, in line: String) -> NSTextCheckingResult? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        return regex.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length))
    }
}
