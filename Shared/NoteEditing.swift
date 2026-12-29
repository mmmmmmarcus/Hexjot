import Foundation

/// Reading state belongs to a particular device, not to a version of the note.
@MainActor
final class NotePositions {
    private let defaults: UserDefaults
    init(defaults: UserDefaults) { self.defaults = defaults }

    private func key(_ id: UUID) -> String { "note.position." + id.uuidString }

    func save(_ id: UUID, caret: Int, scroll: CGFloat) {
        guard caret != NSNotFound, scroll.isFinite else { return }
        defaults.set([Double(caret), Double(max(0, scroll))], forKey: key(id))
    }

    func reset(_ id: UUID) { defaults.removeObject(forKey: key(id)) }

    func read(_ id: UUID, in text: String) -> (caret: Int, scroll: CGFloat) {
        guard let pair = defaults.array(forKey: key(id)) as? [Double], pair.count == 2, !text.isEmpty
        else { return (0, 0) }
        let string = text as NSString
        var caret = Int(max(0, min(Double(string.length), pair[0])))
        if caret < string.length { caret = string.rangeOfComposedCharacterSequence(at: caret).location }
        return (caret, CGFloat(pair[1]))
    }
}

extension NoteEngine {
    /// The smallest replacement that turns `old` into `new`, so applying a command does not relay out the whole Note.
    static func difference(from old: String, to new: String) -> (range: NSRange, replacement: String) {
        let before = old as NSString
        let after = new as NSString
        let limit = min(before.length, after.length)
        var prefix = 0
        while prefix < limit, before.character(at: prefix) == after.character(at: prefix) { prefix += 1 }
        var suffix = 0
        while suffix < limit - prefix,
            before.character(at: before.length - 1 - suffix) == after.character(at: after.length - 1 - suffix)
        {
            suffix += 1
        }
        // Never split a surrogate pair: an edit has to begin and end on whole characters.
        while prefix > 0, UTF16.isLeadSurrogate(before.character(at: prefix - 1)) { prefix -= 1 }
        while suffix > 0, UTF16.isTrailSurrogate(before.character(at: before.length - suffix)) { suffix -= 1 }
        return (
            NSRange(location: prefix, length: before.length - prefix - suffix),
            after.substring(with: NSRange(location: prefix, length: after.length - prefix - suffix))
        )
    }

    // Consume inline code before matching highlight delimiters.
    static let highlightPattern = try! NSRegularExpression(pattern: #"`[^\n`]+`|(?<!=)==(?![=\s])([^\n=]+?)(?<!\s)==(?!=)"#)
    private static let task = try! NSRegularExpression(pattern: #"^[ \t]*[-*+] \[([ xX])\] "#)
    private static let list = try! NSRegularExpression(pattern: #"^([ \t]*)([-*+]|[0-9]+\.) "#)

    static func togglingTask(in text: String, selection: NSRange) -> NoteEditResult? {
        let source = text as NSString
        guard selection.location >= 0, selection.location <= source.length, selection.length <= source.length - selection.location else { return nil }
        let line = source.lineRange(for: NSRange(location: selection.location, length: 0))
        guard let marker = task.firstMatch(in: text, range: line)?.range(at: 1),
              !blockSpans(in: text).contains(where: { $0.kind == .codeBlock && NSLocationInRange(marker.location, $0.range) })
        else { return nil }
        let changed = source.replacingCharacters(in: marker, with: source.substring(with: marker) == " " ? "x" : " ")
        return NoteEditResult(text: changed, selection: selection)
    }

    /// Siblings are separated by their entire subtree. A blank, prose, fence or
    /// shallower indentation is a boundary. Carry each destination's line ending.
    static func movingListItem(in text: String, at caret: Int, by step: Int, to target: Int? = nil) -> NoteEditResult? {
        let source = text as NSString
        guard caret >= 0, caret <= source.length,
              source.lineRange(for: NSRange(location: caret, length: 0)).length > 0 else { return nil }
        let code = blockSpans(in: text).filter { $0.kind == .codeBlock }
        struct Row {
            let content: String
            let end: String
            let indent: Int
            let number: NSRange?
            let start: Int
        }
        var rows: [Row] = []
        var cursor = 0
        while cursor < source.length {
            var end = 0, bodyEnd = 0
            source.getLineStart(nil, end: &end, contentsEnd: &bodyEnd, for: NSRange(location: cursor, length: 0))
            let body = source.substring(with: NSRange(location: cursor, length: bodyEnd - cursor))
            let match = list.firstMatch(in: body, range: NSRange(location: 0, length: bodyEnd - cursor))
            let indent = match.map { (body as NSString).substring(with: $0.range(at: 1))
                .replacingOccurrences(of: "\t", with: listIndentUnit).count } ?? -1
            let number = match?.range(at: 2)
            rows.append(Row(content: body, end: source.substring(with: NSRange(location: bodyEnd, length: end - bodyEnd)),
                            indent: indent, number: (number?.length ?? 0) > 1 ? number : nil, start: cursor))
            cursor = end
        }
        guard let current = rows.lastIndex(where: { $0.start <= caret }), rows[current].indent >= 0,
              !code.contains(where: { NSLocationInRange(rows[current].start, $0.range) }) else { return nil }
        let level = rows[current].indent
        var low = current, high = current + 1
        while low > 0 && rows[low - 1].indent >= level { low -= 1 }
        while high < rows.count && rows[high].indent >= level { high += 1 }
        let starts = (low..<high).filter { rows[$0].indent == level }
        guard let from = starts.firstIndex(of: current) else { return nil }
        var to = from + step
        if let target {
            guard target >= rows[starts[0]].start, target < (high == rows.count ? source.length : rows[high].start),
                  let index = starts.lastIndex(where: { rows[$0].start <= target }) else { return nil }
            to = index
        }
        guard starts.indices.contains(to), from != to else { return nil }
        let bounds = starts + [high]
        var order = Array(starts.indices)
        order.insert(order.remove(at: from), at: to)
        var result = source.substring(to: rows[starts[0]].start)
        var offset = 0, slot = starts[0]
        var nextNumber: Int?
        for (position, index) in order.enumerated() {
            for rowIndex in bounds[index]..<bounds[index + 1] {
                let row = rows[rowIndex]
                var body = row.content
                if row.indent == level {
                    if let range = row.number {
                        let first = (body as NSString).substring(with: range).dropLast()
                        if nextNumber == nil {
                            let original = rows[starts[position]]
                            if let n = original.number {
                                nextNumber = Int((original.content as NSString).substring(with: n).dropLast())
                            }
                        }
                        if let n = nextNumber ?? Int(first), n < Int.max {
                            body = (body as NSString).replacingCharacters(in: range, with: "\(n).")
                            nextNumber = n + 1
                        }
                    } else { nextNumber = nil }
                }
                if rowIndex == current {
                    offset = result.utf16.count + max(0, caret - row.start + body.utf16.count - row.content.utf16.count)
                }
                result += body + rows[slot].end
                slot += 1
            }
        }
        if high < rows.count { result += source.substring(from: rows[high].start) }
        return NoteEditResult(text: result, selection: NSRange(location: offset, length: 0))
    }
}

/// A small, shared lexical colour pass for fenced snippets. It never rewrites source.
enum CodeInk {
    enum Token: Int { case comment = 1, string, keyword, number, type }
    private static let tokens = try! NSRegularExpression(pattern:
        #"(?m)(//[^\n]*|/\*[\s\S]*?\*/|^[ \t]*#[^\n]*)|("(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*')|\b(actor|as|async|await|break|case|catch|class|const|continue|def|default|do|else|enum|export|extension|false|for|from|func|function|guard|if|import|in|interface|let|new|nil|None|null|private|protocol|public|return|self|static|struct|switch|throw|throws|true|try|type|var|while|yield)\b|\b(0x[\da-fA-F]+|\d+(?:\.\d+)?)\b|\b([A-Z]\w*)\b"#)

    static func enumerate(_ text: String, in block: NSRange, apply: (Token, NSRange) -> Void) {
        let source = text as NSString
        let start = NSMaxRange(source.lineRange(for: NSRange(location: block.location, length: 0)))
        guard start < NSMaxRange(block) else { return }
        let range = NSRange(location: start, length: NSMaxRange(block) - start)
        for match in tokens.matches(in: text, range: range) {
            for index in 1..<match.numberOfRanges where match.range(at: index).location != NSNotFound {
                if let token = Token(rawValue: index) { apply(token, match.range(at: index)) }
            }
        }
    }
}

enum HistoryScrub {
    static let spacing: CGFloat = 14

    static func position(start: CGFloat, translation: CGFloat, count: Int) -> CGFloat {
        max(0, min(CGFloat(count - 1), start + translation / spacing))
    }

    static func index(start: Int, translation: CGFloat, count: Int) -> Int {
        Int(position(start: CGFloat(start), translation: translation, count: count).rounded())
    }
}
