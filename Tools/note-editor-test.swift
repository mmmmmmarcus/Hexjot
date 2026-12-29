import AppKit
import SwiftUI

@main
@MainActor
struct NoteEditorTests {
    static var failures = 0
    static var checks = 0

    @MainActor final class Document {
        let id = UUID()
        var text: String
        init(_ text: String) { self.text = text }
        var editor: NoteMarkdownEditor {
            NoteMarkdownEditor(
                text: Binding(get: { self.text }, set: { self.text = $0 }), noteID: id,
                tint: nil, onNavigate: { _ in })
        }
    }

    static func expect(_ condition: Bool, _ message: String) {
        checks += 1
        if !condition { failures += 1; print("FAIL: \(message)") }
    }

    static func main() {
        _ = NSApplication.shared
        for (source, caret) in [("# 中文正文", 6), ("# 清单\n- 第一项\n- 第二项", 10), ("# **粗体**", 6)] {
            compositionSurvivesRefresh(source, caret: caret)
        }
        titleAndBody()
        tintCoverage()
        titlePrefixIsProtected()
        chineseTitleComposition()
        documentSwitch()
        pageFeatures()
        externalUpdate()
        emptyTitleCaret()
        listSplitting()
        listGeometry()
        listCopyPaste()
        linedPaper()
        print("\(checks - failures)/\(checks) passed")
        if failures > 0 { exit(1) }
    }

    static func tintCoverage() {
        for paper in [true, false] {
            let neutral = Theme.Colors.noteTintWash(nil, strength: 0.5, paper: paper).resolve(in: EnvironmentValues())
            let zero = Theme.Colors.noteTintWash(.red, strength: 0, paper: paper).resolve(in: EnvironmentValues())
            let full = Theme.Colors.noteTintWash(.red, strength: 1, paper: paper).resolve(in: EnvironmentValues())
            expect(abs(zero.red - neutral.red) < 0.001 && abs(zero.blue - neutral.blue) < 0.001,
                   "zero strength returns to neutral")
            expect(full.red - full.green > zero.red - zero.green, "tint adds color")
            expect(neutral.opacity == zero.opacity && zero.opacity == full.opacity, "tint preserves surface coverage")
        }
    }

    static func checkSelection(_ view: NSTextView, tint: NoteTint?) {
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            NSAppearance(named: name)!.performAsCurrentDrawingAppearance {
                let neutral: NSColor = name == .aqua ? .black : .white
                let accent = tint == .black ? NSColor.white : tint.map { NSColor(Theme.Colors.noteTintAccent($0)) }
                let caret = accent ?? neutral.withAlphaComponent(0.75)
                let highlight = accent?.withAlphaComponent(0.35)
                    ?? neutral.withAlphaComponent(name == .aqua ? 0.18 : 0.24)
                let background = view.selectedTextAttributes[.backgroundColor] as? NSColor
                func matches(_ actual: NSColor?, _ expected: NSColor) -> Bool {
                    guard let a = actual?.usingColorSpace(.sRGB),
                          let b = expected.usingColorSpace(.sRGB) else { return false }
                    return abs(a.redComponent - b.redComponent) < 0.001
                        && abs(a.greenComponent - b.greenComponent) < 0.001
                        && abs(a.blueComponent - b.blueComponent) < 0.001
                        && abs(a.alphaComponent - b.alphaComponent) < 0.001
                }
                expect(matches(view.insertionPointColor, caret), "caret follows note style in \(name)")
                expect(matches(background, highlight), "selection follows note style in \(name)")
            }
        }
    }

    static func titleAndBody() {
        let focus = NoteEditorFocus()
        let title = NoteTitleLine(title: "Title ✨", tint: .red, focus: focus, setTitle: { _ in })
        let host = NSHostingView(rootView: title)
        host.frame = NSRect(x: 20, y: 260, width: 400, height: 32)
        let document = Document("Body\nSecond line")
        var editor = document.editor
        editor.focus = focus
        let coordinator = editor.makeCoordinator()
        let scroll = editor.makeScrollView(coordinator: coordinator)
        scroll.frame = NSRect(x: 0, y: 0, width: 440, height: 250)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 300),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView?.addSubview(host)
        window.contentView?.addSubview(scroll)
        window.contentView?.layoutSubtreeIfNeeded()
        defer { withExtendedLifetime(window) {} }
        guard let field = focus.title, let view = focus.body else {
            expect(false, "title and body are installed")
            return
        }
        expect(field.usesSingleLineMode && !field.allowsEditingTextAttributes && !field.isBordered,
               "title is a single plain line without a border")
        window.makeFirstResponder(view)
        view.setSelectedRange(NSRange(location: 2, length: 0))
        checkSelection(view, tint: nil)
        var tinted = NoteMarkdownEditor(text: editor.$text, noteID: document.id, tint: .mint,
                                        focus: focus, onNavigate: { _ in })
        coordinator.update(from: tinted)
        checkSelection(view, tint: .mint)
        let black = NoteMarkdownEditor(text: editor.$text, noteID: document.id, tint: .black,
                                       focus: focus, onNavigate: { _ in })
        coordinator.update(from: black)
        checkSelection(view, tint: .black)
        tinted.showsTint = false
        coordinator.update(from: tinted)
        checkSelection(view, tint: nil)
        view.moveUp(nil)
        if let titleEditor = field.currentEditor() as? NSTextView {
            checkSelection(titleEditor, tint: .red)
            host.rootView = NoteTitleLine(title: title.title, tint: nil, focus: focus, setTitle: { _ in })
            host.layoutSubtreeIfNeeded()
            checkSelection(titleEditor, tint: nil)
        }
        expect(field.currentEditor()?.selectedRange.location == title.title.utf16.count, "Up enters the title at its end")
        (field.currentEditor() as? NSTextView)?.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        expect(window.firstResponder === view && view.selectedRange().location == 0, "Return starts the body")
        view.deleteBackward(nil)
        expect(field.currentEditor() != nil && view.string == document.text, "Backspace at the start leaves both lines intact")
        (field.currentEditor() as? NSTextView)?.doCommand(by: #selector(NSResponder.moveDown(_:)))
        expect(window.firstResponder === view && view.selectedRange().location == 0, "Down starts the body")
        expect(!view.usesFindBar, "the Mac editor does not install a find bar")
    }

    static func linedPaper() {
        let document = Document("# Paper\nline one\nline two\nline three")
        func editor(_ background: NoteBackgroundStyle) -> NoteMarkdownEditor {
            NoteMarkdownEditor(
                text: Binding(get: { document.text }, set: { document.text = $0 }),
                noteID: document.id, tint: nil, background: background, onNavigate: { _ in })
        }
        let coordinator = editor(.plain).makeCoordinator()
        let scroll = editor(.plain).makeScrollView(coordinator: coordinator)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 360),
                              styleMask: [.titled], backing: .buffered, defer: true)
        window.contentView = scroll
        defer { withExtendedLifetime(window) {} }
        let view = scroll.documentView as! NSTextView
        let layout = view.layoutManager!
        let source = view.string as NSString
        func line(_ text: String) -> (x: CGFloat, top: CGFloat, baseline: CGFloat, bottom: CGFloat) {
            layout.ensureLayout(for: view.textContainer!)
            let glyph = layout.glyphIndexForCharacter(at: source.range(of: text).location)
            let fragment = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let location = layout.location(forGlyphAt: glyph)
            let origin = view.textContainerOrigin
            return (origin.x + fragment.minX + location.x, origin.y + fragment.minY,
                    origin.y + fragment.minY + location.y, origin.y + fragment.maxY)
        }
        let plainX = line("line one").x
        let plainWidth = view.textContainer!.size.width
        let plainInset = view.textContainerInset
        let plainLineHeight = line("line two").top - line("line one").top

        coordinator.update(from: editor(.linedPaper))
        expect(line("line one").x > NotePaperLayout.marginX, "text clears the margin")
        let row = line("line two").top - line("line one").top
        let rules = NotePaperLayout.ruleOffsets(in: view.bounds, of: view).sorted()
        for text in ["line one", "line two", "line three"] {
            let metrics = line(text)
            expect(rules.contains { $0 > metrics.baseline && $0 <= metrics.bottom + 0.01 },
                   "\(text) has a rule below its baseline inside its row")
        }
        let below = rules.filter { $0 > line("line three").bottom }
        let last = rules.last { $0 <= line("line three").bottom }!
        expect(!below.isEmpty, "rules continue below the last line")
        expect(below.first.map { abs($0 - last - row) < 0.01 } == true, "the first continuation keeps the body pitch")
        expect(zip(below, below.dropFirst()).allSatisfy { abs($1 - $0 - row) < 0.01 }, "continuation rows are uniform")
        expect((rules.max() ?? 0) >= view.bounds.maxY - row, "the page is ruled to the bottom of the viewport")
        let dirty = NSRect(x: 0, y: 200, width: 440, height: 30)
        expect(NotePaperLayout.ruleOffsets(in: dirty, of: view).count < rules.count, "a dirty rect computes only its own rows")
        let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsWide) / view.bounds.width
        func alpha(_ x: CGFloat, _ y: CGFloat) -> CGFloat {
            bitmap.colorAt(x: Int(x * scale), y: Int(y * scale))?.alphaComponent ?? 0
        }
        let rule = NotePaperRules.snapped(below[0], scale: scale)
        expect(alpha(NotePaperLayout.marginX, rule + row / 2) < 0.01, "the scrolling editor leaves the page margin clear")
        expect(alpha(200, rule) > 0.9, "a continuation rule is painted")
        expect(alpha(200, rule + row / 2) < 0.01, "the page between rules stays clear for the window surface")

        coordinator.update(from: editor(.plain))
        let plainBaseline = line("line one").baseline
        let plainFont = view.textStorage?.attribute(.font, at: 9, effectiveRange: nil) as? NSFont
        let selection = NSRange(location: 9, length: 4)
        view.setSelectedRange(selection)
        for style in NoteBackgroundStyle.allCases {
            coordinator.update(from: editor(style))
            expect(view.string == source as String, "switching to \(style) preserves Markdown")
            expect(view.selectedRange() == selection, "switching to \(style) preserves the selection")
            expect(line("line one").x == plainX && view.textContainerInset == plainInset, "\(style) preserves insets")
            expect(view.textContainer!.size.width == plainWidth, "\(style) preserves wrapping width")
            expect(line("line one").baseline == plainBaseline, "\(style) preserves the baseline")
            expect(line("line two").top - line("line one").top == plainLineHeight, "\(style) preserves line spacing")
            expect(view.textStorage?.attribute(.font, at: 9, effectiveRange: nil) as? NSFont == plainFont,
                   "\(style) preserves the body font")
        }
    }

    static func listCopyPaste() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("spotter.note-paste-test.\(UUID())"))
        defer { pasteboard.releaseGlobally() }
        for (marker, copied) in [("- [ ] ", "- [x] **完成**\n  - [ ] 第二项"),
                                  ("- ", "- bullet"), ("2. ", "1. numbered"),
                                  ("  - [ ] ", "  - [ ] nested")] {
            let document = Document("# QA\n" + copied + "\n" + marker)
            let editor = document.editor
            let coordinator = editor.makeCoordinator()
            let scroll = editor.makeScrollView(coordinator: coordinator)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 360),
                                  styleMask: [.titled], backing: .buffered, defer: true)
            window.contentView = scroll
            defer { withExtendedLifetime(window) {} }
            let view = scroll.documentView as! NSTextView
            view.setSelectedRange((view.string as NSString).range(of: copied))
            let type = view.writablePasteboardTypes.first!
            pasteboard.declareTypes([type], owner: nil)
            expect(view.writeSelection(to: pasteboard, types: [type]), "copy exports the original Markdown")
            let before = view.string
            view.setSelectedRange(NSRange(location: before.utf16.count, length: 0))
            expect(view.readSelection(from: pasteboard, type: type), "native paste accepts the copied block")
            expect(view.string == "# QA\n" + copied + "\n" + copied, "paste preserves list state and nesting without a duplicate marker")
            expect(document.text == view.string, "pasted block reaches the persisted document binding")
            view.undoManager?.undo()
            expect(view.string == before, "list paste undoes in one step")
        }
        for (source, pasted) in [("# QA\n- [ ] ", "ordinary text"),
                                  ("# QA\n- [ ] existing", "- [ ] copied"),
                                  ("# QA\n```\n- [ ] ", "- [ ] literal")] {
            let caret = source.hasSuffix("existing") ? source.utf16.count - 8 : source.utf16.count
            expect(NoteEngine.listPasteReplacementRange(in: source,
                selection: NSRange(location: caret, length: 0), inserting: pasted) == nil,
                "plain text, occupied items and code fences retain normal paste semantics")
        }
    }

    static func emptyTitleCaret() {
        let document = Document("# ")
        let editor = document.editor
        let coordinator = editor.makeCoordinator()
        let scroll = editor.makeScrollView(coordinator: coordinator)
        let view = scroll.documentView as! NSTextView
        expect(view.selectedRange() == NSRange(location: 2, length: 0), "new title starts after H1 syntax")
        let font = view.textStorage?.attribute(.font, at: 1, effectiveRange: nil) as? NSFont
        expect(font?.pointSize == NSFont.preferredFont(forTextStyle: .largeTitle).pointSize,
               "empty title keeps a full height line and caret")
        expect((view.typingAttributes[.foregroundColor] as? NSColor) == .labelColor,
               "typing into empty title has visible ink")
    }

    static func listSplitting() {
        for (marker, next) in [("- ", "- "), ("12. ", "13. "), ("- [x] ", "- [ ] "),
                               ("  * [X] ", "  * [ ] "), ("  + ", "  + ")] {
            let document = Document("# 标题\n" + marker + "前半后半")
            let editor = document.editor
            let coordinator = editor.makeCoordinator()
            let scroll = editor.makeScrollView(coordinator: coordinator)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 360),
                                  styleMask: [.titled], backing: .buffered, defer: true)
            window.contentView = scroll
            defer { withExtendedLifetime(window) {} }
            let view = scroll.documentView as! NSTextView
            let caret = ("# 标题\n" + marker + "前半").utf16.count
            view.setSelectedRange(NSRange(location: caret, length: 0))
            view.insertNewline(nil)
            expect(view.string == "# 标题\n" + marker + "前半\n" + next + "后半",
                   "Return splits the middle of \(marker) into another list item")
            expect(document.text == view.string, "split reaches the document binding")
            view.undoManager?.undo()
            expect(view.string == "# 标题\n" + marker + "前半后半", "list split undoes in one step")
        }
    }

    static func listGeometry() {
        let document = Document("# Lists\n- bullet\n1. number\n- [ ] todo\n  - nested\n  2. nested\n  - [x] done")
        let editor = document.editor
        let coordinator = editor.makeCoordinator()
        let scroll = editor.makeScrollView(coordinator: coordinator)
        let view = scroll.documentView as! NSTextView
        scroll.frame = NSRect(x: 0, y: 0, width: 440, height: 360)
        view.frame.size.width = 440
        view.textContainer?.containerSize.width = 400
        view.layoutManager?.ensureLayout(for: view.textContainer!)
        let source = view.string as NSString
        func indent(_ text: String) -> CGFloat {
            let style = view.textStorage?.attribute(.paragraphStyle, at: source.range(of: text).location,
                                                    effectiveRange: nil) as? NSParagraphStyle
            return style?.headIndent ?? -1
        }
        func textX(_ text: String) -> CGFloat {
            let layout = view.layoutManager!
            let glyph = layout.glyphIndexForCharacter(at: source.range(of: text).location)
            return layout.location(forGlyphAt: glyph).x
                + layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minX
        }
        expect(abs(textX("bullet") - textX("number")) < 1,
               "rendered bullet and number text align")
        expect(abs(textX("bullet") - textX("todo")) < 1,
               "rendered bullet and todo text align")
        expect(abs(textX("nested") - textX("bullet") - 20) < 1,
               "rendered nested text moves twenty points")
        expect(abs(textX("Lists")) < 1, "heading syntax occupies no visible horizontal space: \(textX("Lists"))")
        let slot = indent("bullet")
        expect(slot == indent("number") && slot == indent("todo"), "all list markers share one content edge")
        expect(slot < 24, "one digit markers occupy a compact slot")
        expect(indent("nested") - slot == 20, "one nesting level advances twenty points")
        let color = view.textStorage?.attribute(.foregroundColor, at: source.range(of: "done").location,
                                                effectiveRange: nil) as? NSColor
        expect(color == .tertiaryLabelColor, "completed task text is subdued")
    }

    static func titlePrefixIsProtected() {
        let document = Document("# 标题\n正文")
        let editor = document.editor
        let coordinator = editor.makeCoordinator()
        let scroll = editor.makeScrollView(coordinator: coordinator)
        let view = scroll.documentView as! NSTextView
        view.setSelectedRange(NSRange(location: 0, length: (view.string as NSString).length))
        view.insertText("新标题", replacementRange: view.selectedRange())
        expect(view.string == "新标题", "replacing the whole body replaces it, with no title marker kept")
        expect(document.text == "新标题", "the replacement reaches the binding")
    }

    static func chineseTitleComposition() {
        let document = Document("")
        let editor = document.editor
        let coordinator = editor.makeCoordinator()
        let scroll = editor.makeScrollView(coordinator: coordinator)
        let view = scroll.documentView as! NSTextView
        view.setSelectedRange(NSRange(location: 0, length: 0))
        let unspecified = NSRange(location: NSNotFound, length: 0)
        view.setMarkedText(
            "biaoti", selectedRange: NSRange(location: 6, length: 0),
            replacementRange: unspecified)
        coordinator.update(from: document.editor)
        expect(view.hasMarkedText(), "a refresh preserves the Chinese input composition in an empty body")
        view.insertText("标题", replacementRange: unspecified)
        expect(view.string == "标题", "a Chinese commit in an empty body is the whole body")
        expect(document.text == "标题", "the Chinese commit reaches the binding")
    }

    static func compositionSurvivesRefresh(_ source: String, caret: Int) {
        let document = Document(source)
        let editor = document.editor
        let coordinator = editor.makeCoordinator()
        let scroll = editor.makeScrollView(coordinator: coordinator)
        let view = scroll.documentView as! NSTextView
        view.setSelectedRange(NSRange(location: caret, length: 0))
        let unspecified = NSRange(location: NSNotFound, length: 0)
        for candidate in ["n", "ni", "nihao"] {
            view.setMarkedText(
                candidate, selectedRange: NSRange(location: candidate.utf16.count, length: 0),
                replacementRange: unspecified)
            let draft = view.string
            let marked = view.markedRange()
            let selection = view.selectedRange()
            coordinator.update(from: document.editor)
            expect(view.string == draft, "refresh preserves \(candidate) in \(source)")
            expect(view.hasMarkedText() && view.markedRange() == marked, "refresh preserves marked range")
            expect(view.selectedRange() == selection, "refresh preserves candidate selection")
            guard view.string == draft, view.hasMarkedText() else { return }
        }
        view.insertText("你好", replacementRange: unspecified)
        let expected = (source as NSString).replacingCharacters(
            in: NSRange(location: caret, length: 0), with: "你好")
        expect(view.string == expected, "commit preserves surrounding text and line breaks")
        expect(document.text == expected, "commit reaches the document binding")
        coordinator.update(from: document.editor)
        expect(view.string == expected && !view.hasMarkedText(), "refresh after commit is stable")
    }

    static func pageFeatures() {
        let suite = "hexjot.editor.tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let positions = NotePositions(defaults: defaults)
        let first = Document(String(repeating: "第一个条目\n", count: 100))
        let next = Document("==text==\n`==literal==`\n```swift\nlet a = 1\n```\n- [ ] item")
        var a = first.editor, b = next.editor
        a.positions = positions
        b.positions = positions
        let coordinator = a.makeCoordinator()
        let scroll = a.makeScrollView(coordinator: coordinator)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 240),
                              styleMask: [.titled], backing: .buffered, defer: true)
        window.contentView = scroll
        defer { withExtendedLifetime(window) {} }
        let view = scroll.documentView as! NSTextView
        window.makeFirstResponder(view)
        let originalFrame = window.frame
        coordinator.refreshScroller()
        expect(scroll.hasVerticalScroller && window.frame == originalFrame, "long notes scroll within the window")
        view.setSelectedRange(NSRange(location: 111, length: 0))
        scroll.contentView.scroll(to: NSPoint(x: 0, y: 320))
        let y = scroll.contentView.bounds.minY
        expect(y > 100, "fixture is scrolled")
        coordinator.update(from: b)
        expect(view.selectedRange().location == 0 && scroll.contentView.bounds.minY == 0, "new note starts at top")
        expect(!scroll.hasVerticalScroller && window.frame == originalFrame, "short notes keep the window size")
        func attribute(_ key: NSAttributedString.Key, _ text: String) -> Any? {
            view.textStorage?.attribute(key, at: (view.string as NSString).range(of: text).location, effectiveRange: nil)
        }
        expect(attribute(.backgroundColor, "text") != nil, "highlight renders on prose")
        expect(attribute(.backgroundColor, "literal") == nil, "inline code stays literal")
        expect((attribute(.foregroundColor, "let") as? NSColor) != (attribute(.foregroundColor, "1") as? NSColor),
               "code keyword and number have distinct colors")
        let end = view.string.utf16.count
        view.setSelectedRange(NSRange(location: end, length: 0))
        coordinator.update(from: a)
        expect(view.selectedRange().location == 111, "first page restores caret")
        expect(abs(scroll.contentView.bounds.minY - y) < 1, "first page restores scroll")
        coordinator.update(from: b)
        expect(view.selectedRange().location == end, "second page restores its own caret")
        let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
            isARepeat: false, keyCode: 36)!
        expect(view.performKeyEquivalent(with: key) && next.text.hasSuffix("- [x] item"), "Cmd Return toggles task")
        view.undoManager?.undo()
        expect(view.string.hasSuffix("- [ ] item"), "undo task edit")
        let list = Document("- [ ] first\n  - child\n- last")
        coordinator.update(from: list.editor)
        func mouse(_ type: NSEvent.EventType, at text: String) -> NSEvent {
            let layout = view.layoutManager!
            layout.ensureLayout(for: view.textContainer!)
            let glyph = layout.glyphRange(forCharacterRange: (view.string as NSString).range(of: text), actualCharacterRange: nil)
            let rect = layout.boundingRect(forGlyphRange: glyph, in: view.textContainer!)
            let point = NSPoint(x: view.textContainerOrigin.x + rect.midX, y: view.textContainerOrigin.y + rect.midY)
            return NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        view.mouseDown(with: mouse(.leftMouseDown, at: "- [ ] "))
        view.mouseUp(with: mouse(.leftMouseUp, at: "- [ ] "))
        expect(list.text.hasPrefix("- [x]"), "single click on marker toggles without moving")
        if list.text.hasPrefix("- [x]") {
            view.mouseDown(with: mouse(.leftMouseDown, at: "- [x] "))
            view.mouseDragged(with: mouse(.leftMouseDragged, at: "last"))
            view.mouseUp(with: mouse(.leftMouseUp, at: "last"))
            expect(list.text == "- last\n- [x] first\n  - child", "dragging a task carries children without toggling")
        }
    }

    static func documentSwitch() {
        let first = Document("第一篇")
        let next = Document("第二篇")
        let editor = first.editor
        let coordinator = editor.makeCoordinator()
        let scroll = editor.makeScrollView(coordinator: coordinator)
        let view = scroll.documentView as! NSTextView
        view.setSelectedRange(NSRange(location: 3, length: 0))
        view.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0),
                           replacementRange: NSRange(location: NSNotFound, length: 0))
        coordinator.update(from: next.editor)
        expect(view.string == next.text, "switching notes loads the requested document")
        expect(!view.hasMarkedText(), "switching notes clears the old marked range")
        expect(first.text == "第一篇", "switch does not persist unfinished pinyin")
    }

    static func externalUpdate() {
        let document = Document("原文")
        let editor = document.editor
        let coordinator = editor.makeCoordinator()
        let scroll = editor.makeScrollView(coordinator: coordinator)
        let view = scroll.documentView as! NSTextView
        document.text = "同步后的正文"
        coordinator.update(from: document.editor)
        expect(view.string == document.text, "external edits apply outside composition")
    }
}
