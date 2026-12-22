import CloudKit
import Foundation

@main
struct NoteTests {
    @MainActor
    static func main() async {
        var failures = 0

        func check<T: Equatable>(_ message: String, _ expected: T, _ actual: T) {
            if expected == actual {
                print("PASS  \(message)")
            } else {
                failures += 1
                print("FAIL  \(message): expected \(expected), got \(actual)")
            }
        }

        func legacy(_ markdown: String) -> [String] {
            let split = NoteEngine.splitLegacyTitle(from: markdown)
            return [split.emoji ?? "", split.title, split.body]
        }
        check("a legacy heading becomes the title", ["", "Meeting Notes", "Agenda"], legacy("# Meeting Notes\nAgenda"))
        check("a legacy title's Emoji becomes the Emoji", ["📝", "周会 ✅", "正文"], legacy("# 周会 📝 ✅\n正文"))
        check("a leading Emoji leaves the title clean", ["🛒", "Groceries", "- [ ] Milk"], legacy("# 🛒 Groceries\n- [ ] Milk"))
        check("the blank line after a legacy heading is dropped", ["", "Plan", "Body"], legacy("# Plan\n\nBody"))
        check("an empty legacy draft has nothing", ["", "", ""], legacy("# "))
        check("an empty legacy heading keeps its body", ["", "", "Body"], legacy("# \nBody"))
        check("title markup is stripped", ["🎯", "Goals", ""], legacy("# **🎯 Goals**"))
        check("a document without a heading is all body", ["", "", "Plain\nText"], legacy("Plain\nText"))
        check("an H2 is not a title", ["", "", "## Section"], legacy("## Section"))
        check("a tag-like title stays text", ["", "#inbox", ""], legacy("# #inbox"))
        check("a family stays one Emoji", "👨‍👩‍👧‍👦", NoteEngine.firstEmoji(in: "👨‍👩‍👧‍👦 Family"))
        check("a digit is not an Emoji", nil, NoteEngine.firstEmoji(in: "Sprint 1"))
        check("a flag stays one Emoji", "🇨🇳", NoteEngine.firstEmoji(in: "🇨🇳 行程"))
        check("a skin tone stays one Emoji", "👍🏽", NoteEngine.firstEmoji(in: "👍🏽 Done"))
        check("a keycap stays one Emoji", "1️⃣", NoteEngine.firstEmoji(in: "1️⃣ First"))
        check("a joined profession stays one Emoji", "🧑‍💻", NoteEngine.firstEmoji(in: "Work 🧑‍💻 log"))
        check("a variation-selector Emoji counts", "❤️", NoteEngine.firstEmoji(in: "❤️ Favourites"))
        check("one Emoji is a valid Emoji field", true, NoteEngine.isSingleEmoji("🧭"))
        check("two Emoji are not", false, NoteEngine.isSingleEmoji("🧭🧭"))
        check("a letter is not", false, NoteEngine.isSingleEmoji("A"))
        check("a pasted line break leaves the title one line", "Line one Line two",
            NoteEngine.normalizedTitle("Line one\nLine two"))
        check("an untitled Note is labelled untitled", "Untitled Note", SpotterNote(title: "  ").displayTitle)
        check("a label puts the Emoji first", "🛒 Groceries", SpotterNote(emoji: "🛒", title: "Groceries").label)
        check("a blank Note is an empty draft", true, SpotterNote(content: " \n\t").isEmptyDraft)
        check("a titled Note is not", false, SpotterNote(title: "Meeting").isEmptyDraft)
        check("an Emoji alone is not", false, SpotterNote(emoji: "🧭").isEmptyDraft)
        check("the excerpt is the body's first lines", "First point Second point",
            NoteEngine.excerpt(in: "- First point\n- Second point\n- Third"))
        let catalog = EmojiCatalog.categories.flatMap(\.emoji)
        check("every catalog Emoji is one valid Emoji", [String](), catalog.filter { !NoteEngine.isSingleEmoji($0) })
        check("no category repeats an Emoji", true,
            EmojiCatalog.categories.allSatisfy { Set($0.emoji).count == $0.emoji.count })
        check("Emoji search reads Unicode names", true, EmojiCatalog.name(of: "🛒").contains("shopping"))

        // Notes saved before titles were separate are split on load.
        let legacyJSON = Data("""
            {"version":2,"notes":[{"id":"6F1A1F64-8B0B-4C38-9B57-6B4B6E3E2A11","content":"# 🧭 Trip\\n\\n- Pack",
            "createdAt":"2023-11-14T22:13:20Z","updatedAt":"2023-11-14T22:13:20Z"}]}
            """.utf8)
        let legacyDecoder = JSONDecoder()
        legacyDecoder.dateDecodingStrategy = .iso8601
        struct LegacyArchive: Decodable { let notes: [SpotterNote] }
        let legacyLoaded = try! legacyDecoder.decode(LegacyArchive.self, from: legacyJSON).notes[0]
        check("a legacy Note's Emoji is split out", "🧭", legacyLoaded.emoji)
        check("a legacy Note's title is split out", "Trip", legacyLoaded.title)
        check("a legacy Note's body loses its heading", "- Pack", legacyLoaded.content)
        let reencoder = JSONEncoder()
        reencoder.dateEncodingStrategy = .iso8601
        check("a split Note round-trips unchanged", legacyLoaded,
            try! legacyDecoder.decode(SpotterNote.self, from: try! reencoder.encode(legacyLoaded)))
        check(
            "bullet continues", .continueWith("- "),
            NoteEngine.listContinuation(after: "- first"))
        check(
            "indented checklist continues unchecked", .continueWith("  - [ ] "),
            NoteEngine.listContinuation(after: "  - [x] done"))
        check(
            "numbered list increments", .continueWith("10. "),
            NoteEngine.listContinuation(after: "9. ninth"))
        check(
            "empty bullet exits list", .endList,
            NoteEngine.listContinuation(after: "- "))
        check(
            "plain line does not continue", nil,
            NoteEngine.listContinuation(after: "plain text"))

        let bold = NoteEngine.applying(
            .bold, to: "hello world", selection: NSRange(location: 6, length: 5))
        check("bold text", "hello **world**", bold.text)
        check("bold selection", NSRange(location: 8, length: 5), bold.selection)
        let unbold = NoteEngine.applying(.bold, to: bold.text, selection: bold.selection)
        check("toggle bold", "hello world", unbold.text)

        let unicode = "hello 👋"
        let waveRange = (unicode as NSString).range(of: "👋")
        check(
            "unicode range", "hello *👋*",
            NoteEngine.applying(.italic, to: unicode, selection: waveRange).text)

        check(
            "checklist lines", "- [ ] one\n- [ ] two",
            NoteEngine.applying(
                .checklist, to: "one\ntwo", selection: NSRange(location: 0, length: 7)
            ).text)
        check(
            "toggle checklist", "one\ntwo",
            NoteEngine.applying(
                .checklist, to: "- [ ] one\n- [ ] two", selection: NSRange(location: 0, length: 19)
            ).text)
        check(
            "numbered lines", "1. one\n2. two",
            NoteEngine.applying(
                .numberedList, to: "one\ntwo", selection: NSRange(location: 0, length: 7)
            ).text)
        check(
            "context format converts mixed blocks to body text", "one\ntwo\nthree\nfour",
            NoteEngine.applyingBlockFormat(
                NoteBlockFormat.text, to: "# one\n- two\n3. three\n- [ ] four",
                selection: NSRange(location: 0, length: 33)
            ).text)
        check(
            "context format converts lines to heading 1", "# one\n# two",
            NoteEngine.applyingBlockFormat(
                NoteBlockFormat.heading1, to: "one\n2. two",
                selection: NSRange(location: 0, length: 10)
            ).text)
        check(
            "context format converts heading 1 to heading 2", "## one",
            NoteEngine.applyingBlockFormat(
                NoteBlockFormat.heading2, to: "# one",
                selection: NSRange(location: 0, length: 5)
            ).text)
        check(
            "context format converts heading 2 to heading 3", "### one",
            NoteEngine.applyingBlockFormat(
                NoteBlockFormat.heading3, to: "## one",
                selection: NSRange(location: 0, length: 6)
            ).text)
        check(
            "context format converts lines to bullets", "- one\n  - two",
            NoteEngine.applyingBlockFormat(
                NoteBlockFormat.bulletedList, to: "## one\n  7. two",
                selection: NSRange(location: 0, length: 15)
            ).text)
        check(
            "context format renumbers nonempty lines", "1. one\n\n2. two",
            NoteEngine.applyingBlockFormat(
                NoteBlockFormat.numberedList, to: "- one\n\n# two",
                selection: NSRange(location: 0, length: 13)
            ).text)
        check(
            "link", "Read [Spotter](https://)",
            NoteEngine.applying(
                .link, to: "Read Spotter", selection: NSRange(location: 5, length: 7)
            ).text)

        check("bare brackets become a todo", "- [ ] ", NoteEngine.checklistInputRule(forLinePrefix: "[]"))
        check(
            "brackets keep their indentation", "  - [ ] ",
            NoteEngine.checklistInputRule(forLinePrefix: "  []"))
        check(
            "brackets replace an existing bullet", "- [ ] ",
            NoteEngine.checklistInputRule(forLinePrefix: "- []"))
        check(
            "Chinese brackets become a todo after space", "- [ ] ",
            NoteEngine.checklistInputRule(forLinePrefix: "【】"))
        check(
            "spaced Chinese brackets become a todo when closed", "- [ ] ",
            NoteEngine.checklistInputRule(forLinePrefix: "【 ", inserting: "】"))
        check(
            "full-width spaced Chinese brackets become a todo when closed", "  - [ ] ",
            NoteEngine.checklistInputRule(forLinePrefix: "  【　", inserting: "】"))
        check(
            "full-width brackets become a todo after space", "- [ ] ",
            NoteEngine.checklistInputRule(forLinePrefix: "［］"))
        check(
            "spaced full-width brackets become a todo when closed", "- [ ] ",
            NoteEngine.checklistInputRule(forLinePrefix: "［　", inserting: "］"))
        check("text before brackets is left alone", nil, NoteEngine.checklistInputRule(forLinePrefix: "a []"))
        check("a lone bracket is not a todo", nil, NoteEngine.checklistInputRule(forLinePrefix: "["))

        check("plain sum", "129+92", NoteEngine.arithmeticExpression(inLinePrefix: "129+92"))
        check(
            "sum after prose", "129+92",
            NoteEngine.arithmeticExpression(inLinePrefix: "Total: 129+92"))
        check(
            "a bullet is not a negation", "12+3",
            NoteEngine.arithmeticExpression(inLinePrefix: "- 12+3"))
        check(
            "a numbered marker is not part of the sum", "12+3",
            NoteEngine.arithmeticExpression(inLinePrefix: "3. 12+3"))
        check("a decimal survives", "1.5*2", NoteEngine.arithmeticExpression(inLinePrefix: "1.5*2"))
        check("digits glued to a word are an identifier", nil, NoteEngine.arithmeticExpression(inLinePrefix: "rev2+3"))
        check("a bare number is not a sum", nil, NoteEngine.arithmeticExpression(inLinePrefix: "129"))
        check("prose does not calculate", nil, NoteEngine.arithmeticExpression(inLinePrefix: "meeting"))
        check("a trailing operator is incomplete", nil, NoteEngine.arithmeticExpression(inLinePrefix: "129+"))
        check(
            "a sum glued to Chinese text is still a sum", "12+3",
            NoteEngine.arithmeticExpression(inLinePrefix: "总计12+3"))
        check(
            "a full-width colon ends the word before a sum", "12+3",
            NoteEngine.arithmeticExpression(inLinePrefix: "总计：12+3"))
        check(
            "a sum after Japanese text is still a sum", "1.5*2",
            NoteEngine.arithmeticExpression(inLinePrefix: "ごうけい1.5*2"))
        check(
            "an ASCII word still swallows the digits glued to it", nil,
            NoteEngine.arithmeticExpression(inLinePrefix: "total12+3"))
        check("an ASCII equals answers a sum", true, NoteEngine.isArithmeticEquals("="))
        check("a full-width equals answers a sum", true, NoteEngine.isArithmeticEquals("＝"))
        check("a letter is not an equals", false, NoteEngine.isArithmeticEquals("e"))

        let blocks = "Title\n> quoted\n---\n```swift\n- kept\n```\n| a | b |\n| --- | --- |\n| 1 | 2 |"
        let spans = NoteEngine.blockSpans(in: blocks)
        check(
            "block kinds in source order",
            [.quote, .rule, .codeBlock, .codeFence, .codeFence, .tableRow, .tableRow, .tableRow],
            spans.map(\.kind))
        check("quote marker covers \"> \"", NSRange(location: 6, length: 2), spans[0].markerRange)
        check("rule spans its own line", NSRange(location: 15, length: 3), spans[1].range)
        check("code block spans both fences", NSRange(location: 19, length: 19), spans[2].range)
        check("table starts at its header", NSRange(location: 39, length: 9), spans[5].range)
        check(
            "a fence shadows the blocks inside it", [.codeBlock, .codeFence, .codeFence],
            NoteEngine.blockSpans(in: "```\n---\n> not a quote\n```").map(\.kind))
        check(
            "an unterminated fence runs to the end", [.codeBlock, .codeFence],
            NoteEngine.blockSpans(in: "```\nstill code").map(\.kind))
        check("a bullet is not a rule", [], NoteEngine.blockSpans(in: "- item\n- item").map(\.kind))
        check(
            "a pipe needs a delimiter row to be a table", [],
            NoteEngine.blockSpans(in: "cats | dogs\nboth are fine").map(\.kind))

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("spotter-note-tests-\(UUID().uuidString)", isDirectory: true)
        let fileURL = directory.appendingPathComponent("notes.json")
        let suiteName = "spotter.note.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: suiteName)
        }

        let fixedDate = Date(timeIntervalSince1970: 1_700_000_000)
        let store = NoteStore(fileURL: fileURL, defaults: defaults, now: { fixedDate })
        check("window transparency defaults to zero", 0.0, store.windowTransparency)
        store.setWindowTransparency(0.35)
        check("window transparency snaps to medium", 0.45, store.windowTransparency)
        check("background defaults to plain", NoteBackgroundStyle.plain, store.backgroundStyle)
        store.setBackgroundStyle(.linedPaper)
        check("background switches to lined paper", NoteBackgroundStyle.linedPaper, store.backgroundStyle)
        var titleChanges = 0
        store.onTitlesChanged = { titleChanges += 1 }
        store.setTitle("Persisted", for: store.selectedID!)
        check("first title enters the launcher index", 1, titleChanges)
        store.updateSelectedContent("# Persisted\nBody")
        check("body editing leaves the title index alone", 1, titleChanges)
        store.setTitle("Renamed", for: store.selectedID!)
        check("renaming refreshes the title index", 2, titleChanges)
        store.setEmoji("📌", for: store.selectedID!)
        check("a new Emoji refreshes the index", 3, titleChanges)
        store.setEmoji("not an emoji", for: store.selectedID!)
        check("an invalid Emoji clears it", nil, store.selectedNote?.emoji)
        store.setEmoji("📌", for: store.selectedID!)
        store.setTitle("Persisted\n", for: store.selectedID!)
        check("a title never holds a line break", "Persisted ", store.selectedNote?.title)
        store.setTitle("Persisted", for: store.selectedID!)
        check("seven selectable tints", 7, NoteTint.selectable.count)
        check("three transparency presets", 3, NoteTransparency.allCases.count)
        await store.flush()
        let reopened = NoteStore(fileURL: fileURL, defaults: defaults, now: { fixedDate })
        check("persist count", 1, reopened.notes.count)
        check("persist content", "# Persisted\nBody", reopened.selectedNote?.content)
        check("persist title", "Persisted", reopened.selectedNote?.title)
        check("persist Emoji", "📌", reopened.selectedNote?.emoji)
        check("window transparency persists", 0.45, reopened.windowTransparency)
        check("background style persists", NoteBackgroundStyle.linedPaper, reopened.backgroundStyle)
        defaults.set("graph-paper", forKey: "note.background-style")
        check("an unknown background reads as plain", NoteBackgroundStyle.plain,
              NoteStore(fileURL: fileURL, defaults: defaults, now: { fixedDate }).backgroundStyle)
        defaults.set(NoteBackgroundStyle.linedPaper.rawValue, forKey: "note.background-style")

        // Lined Paper geometry: Clackety Clack's dirty-rect row range, pixel snapping and continuation.
        check("paper rows cover only the dirty rect", 2...4,
              NotePaperRules.rowRange(firstRuleY: 10, rowHeight: 20, minY: 45, maxY: 95))
        check("a rect above the first rule clamps to row zero", 0...1,
              NotePaperRules.rowRange(firstRuleY: 10, rowHeight: 20, minY: -100, maxY: 30))
        check("a rect between two rules draws none", nil as ClosedRange<Int>?,
              NotePaperRules.rowRange(firstRuleY: 10, rowHeight: 20, minY: 31, maxY: 49))
        check("a zero row height draws none", nil as ClosedRange<Int>?,
              NotePaperRules.rowRange(firstRuleY: 10, rowHeight: 0, minY: 0, maxY: 100))
        check("continuation rules step one body row", [50.0, 70.0, 90.0] as [CGFloat],
              NotePaperRules.continuationRules(firstRuleY: 50, rowHeight: 20, minY: 40, maxY: 95))
        check("continuation never runs back above the text", [50.0] as [CGFloat],
              NotePaperRules.continuationRules(firstRuleY: 50, rowHeight: 20, minY: 0, maxY: 60))
        check("Retina snaps to half points", 12.5 as CGFloat, NotePaperRules.snapped(12.7, scale: 2))
        check("1x snaps to whole points", 12.0 as CGFloat, NotePaperRules.snapped(12.7, scale: 1))
        check("strokes are two device pixels on Retina", 1.0 as CGFloat, NotePaperRules.strokeWidth(scale: 2))
        check("strokes are two device pixels at 1x", 2.0 as CGFloat, NotePaperRules.strokeWidth(scale: 1))
        check("margin sits 28 points in", 28.0 as CGFloat, NotePaperRules.marginX(scale: 2))
        check("text clears the margin line", 18.0 as CGFloat, NotePaperRules.leadingInset(textInset: 20))
        check("a wide inset needs no extra", 0.0 as CGFloat, NotePaperRules.leadingInset(textInset: 60))
        check("a rule sits mid-gap below the descent", 5.0 as CGFloat, NotePaperRules.ruleDepth(descent: 3))
        check("a ruled row adds the paper spacing", 20.0 as CGFloat, NotePaperRules.rowHeight(lineHeight: 16))

        let secondID = reopened.createNote(title: "Second")
        await reopened.flush()
        check("create selects", secondID, reopened.selectedID)
        check("create keeps the title apart from the body", ["Second", ""],
            [reopened.selectedNote?.title ?? "-", reopened.selectedNote?.content ?? "-"])
        let previousNote = reopened.selectAdjacent(.previous)
        check("previous note wraps backward through note order", "# Persisted\nBody", previousNote?.content)
        let nextNote = reopened.selectAdjacent(.next)
        check("next note wraps forward through note order", secondID, nextNote?.id)
        if let selected = reopened.selectedNote { reopened.delete(selected) }
        await reopened.flush()
        check("delete note", 1, reopened.notes.count)
        check("delete persists tombstone", 1, reopened.syncSnapshot.tombstones.count)
        let afterDelete = NoteStore(fileURL: fileURL, defaults: defaults, now: { fixedDate })
        check("reopen keeps tombstone", reopened.syncSnapshot.tombstones, afterDelete.syncSnapshot.tombstones)

        let emptyID = reopened.createNote(content: " \n\t")
        check("exit cleanup removes whitespace-only notes", 1, reopened.deleteEmptyNotes())
        check("exit cleanup preserves nonempty notes", 1, reopened.notes.count)
        check("exit cleanup selects a remaining note", reopened.notes.first?.id, reopened.selectedID)
        check(
            "exit cleanup records a tombstone", true,
            reopened.syncSnapshot.tombstones.contains { $0.id == emptyID })

        let synced = SpotterNote(content: "# Synced", createdAt: fixedDate)
        reopened.replace(notes: [synced], selectedID: synced.id)
        await reopened.flush()
        check("sync replaces notes", [synced], reopened.notes)
        check("sync restores selected note", synced.id, reopened.selectedID)

        let document = NoteSyncDocument(notes: reopened.notes, selectedID: reopened.selectedID)
        let encodedDocument = try! document.encoded()
        let decodedDocument = try! NoteSyncDocument(json: encodedDocument)
        check("legacy sync document round-trips", document, decodedDocument)
        check("legacy sync document keeps selection", synced.id, decodedDocument.selectedID)

        let newerDate = fixedDate.addingTimeInterval(60)
        let remoteEdit = SpotterNote(
            id: synced.id, content: "# Remote", createdAt: fixedDate, updatedAt: newerDate)
        reopened.applyRemoteSnapshot(NoteSyncSnapshot(notes: [remoteEdit], tombstones: []))
        check("newer remote edit wins", "# Remote", reopened.selectedNote?.content)
        let tiedDeletion = NoteTombstone(id: synced.id, deletedAt: newerDate)
        reopened.applyRemoteSnapshot(NoteSyncSnapshot(notes: [], tombstones: [tiedDeletion]))
        check("deletion wins an exact timestamp tie", nil, reopened.selectedNote)

        let olderEdit = SpotterNote(
            id: synced.id, content: "# Older", createdAt: fixedDate, updatedAt: fixedDate)
        let merged = NoteSyncMerge.merging(
            NoteSyncSnapshot(notes: [], tombstones: [tiedDeletion]),
            with: NoteSyncSnapshot(notes: [olderEdit], tombstones: []))
        check("older edit cannot resurrect a deletion", 0, merged.notes.count)

        // A deletion is absorbing: the other Mac's clock is not a vote on whether it happened, and
        // a tombstone that lost was dropped from the snapshot, so the note could never die again.
        let laterEdit = SpotterNote(
            id: synced.id, content: "# Later", createdAt: fixedDate,
            updatedAt: newerDate.addingTimeInterval(600))
        let afterDeletion = NoteSyncMerge.merging(
            NoteSyncSnapshot(notes: [], tombstones: [tiedDeletion]),
            with: NoteSyncSnapshot(notes: [laterEdit], tombstones: []))
        check("a later edit cannot resurrect a deletion either", 0, afterDeletion.notes.count)
        check("the tombstone survives the edit that beat it", 1, afterDeletion.tombstones.count)
        check(
            "an absorbing deletion is order-independent", afterDeletion,
            NoteSyncMerge.merging(
                NoteSyncSnapshot(notes: [laterEdit], tombstones: []),
                with: NoteSyncSnapshot(notes: [], tombstones: [tiedDeletion])))
        reopened.applyRemoteSnapshot(NoteSyncSnapshot(notes: [laterEdit], tombstones: []))
        check("the store refuses to resurrect a deleted note", nil, reopened.selectedNote)

        let futureDocument = Data(
            "{\"version\":2,\"notes\":[],\"selectedID\":null}".utf8)
        let rejectsFutureDocument: Bool
        do {
            _ = try NoteSyncDocument(json: futureDocument)
            rejectsFutureDocument = false
        } catch {
            rejectsFutureDocument = true
        }
        check("newer sync documents are rejected", true, rejectsFutureDocument)

        check(
            "a third dash completes a rule and opens the line under it", "-\n",
            NoteEngine.horizontalRuleCompletion(forLinePrefix: "--", inserting: "-"))
        check(
            "a fourth dash is just a dash", nil,
            NoteEngine.horizontalRuleCompletion(forLinePrefix: "---", inserting: "-"))
        check(
            "a bullet is not a rule", nil,
            NoteEngine.horizontalRuleCompletion(forLinePrefix: "- item", inserting: "-"))
        check(
            "underscores rule too", "_\n",
            NoteEngine.horizontalRuleCompletion(forLinePrefix: "__", inserting: "_"))

        check(
            "an answered sum reports its expression", "129+92",
            NoteEngine.arithmeticAnswer(inLine: "129+92=221")?.expression)
        check(
            "an answered sum reports its answer", "221",
            NoteEngine.arithmeticAnswer(inLine: "129+92=221")?.result)
        check(
            "a broken formula still reports, so the editor can mark it", "12+",
            NoteEngine.arithmeticAnswer(inLine: "12+=(?)")?.expression)
        check(
            "an answer inside a list item drops its marker when evaluated", "2+2",
            NoteEngine.arithmeticAnswer(inLine: "- [ ] 2+2=4")
                .flatMap { NoteEngine.arithmeticExpression(inLinePrefix: $0.expression) })
        check(
            "prose with an equals sign is not an answer", nil,
            NoteEngine.arithmeticAnswer(inLine: "todo = ship it"))
        check(
            "an unanswered sum is left alone", nil,
            NoteEngine.arithmeticAnswer(inLine: "129+92="))
        check(
            "a dangling operator is still a formula", "12+",
            NoteEngine.arithmeticCandidate(inLinePrefix: "12+"))
        check(
            "prose is not a formula", nil,
            NoteEngine.arithmeticCandidate(inLinePrefix: "ship it "))
        check(
            "a quantity is not a formula", nil,
            NoteEngine.arithmeticCandidate(inLinePrefix: "5 kg "))
        check(
            "a URL is not an answer", nil,
            NoteEngine.arithmeticAnswer(inLine: "https://example.com/x=1"))
        check(
            "a full-width equals keeps its line answered", "129+92",
            NoteEngine.arithmeticAnswer(inLine: "129+92＝221")?.expression)
        check(
            "a full-width equals reports its answer", "221",
            NoteEngine.arithmeticAnswer(inLine: "129+92＝221")?.result)
        check(
            "a Chinese line keeps its answer", "12+3",
            NoteEngine.arithmeticAnswer(inLine: "总计：12+3=15")
                .flatMap { NoteEngine.arithmeticExpression(inLinePrefix: $0.expression) })
        check(
            "Chinese prose with an equals sign is not an answer", nil,
            NoteEngine.arithmeticAnswer(inLine: "待办＝发布"))
        check("a Chinese title survives markup stripping", "会议记录",
            NoteEngine.splitLegacyTitle(from: "# **会议记录**\n正文").title)
        check(
            "a Chinese checklist continues", .continueWith("- [ ] "),
            NoteEngine.listContinuation(after: "- [ ] 写文档"))
        // Return on an item that "looks" empty deletes the whole line, so what counts as empty may
        // only ever be the ASCII blanks Markdown pads with. An input method in full-width mode types
        // U+3000 for the space bar, and `CharacterSet.whitespaces` counts it — and a non-breaking
        // space — as blank, which silently deleted a character the user had typed.
        check(
            "an ideographic space is content, not an empty item", .continueWith("- "),
            NoteEngine.listContinuation(after: "- \u{3000}"))
        check(
            "an ideographic space keeps a checklist item", .continueWith("- [ ] "),
            NoteEngine.listContinuation(after: "- [ ] \u{3000}\u{3000}"))
        check(
            "an ideographic space keeps a numbered item", .continueWith("3. "),
            NoteEngine.listContinuation(after: "2. \u{3000}"))
        check(
            "a non-breaking space is content too", .continueWith("- "),
            NoteEngine.listContinuation(after: "- \u{00A0}"))
        check(
            "ASCII padding still exits the list", .endList,
            NoteEngine.listContinuation(after: "-  \t "))

        // Decorations are collected by a pass that stands down while an input method holds a
        // composition, so they have to be moved onto the text as it stands now. An insertion before
        // a marker shifts it, one after it leaves it alone, and an edit through it drops it — a disc
        // drawn from an unadjusted range lands on the composing text while its own marker, cleared
        // by the same pass, is never drawn at all.
        let marker = NSRange(location: 4, length: 1)
        check(
            "a marker after an insertion shifts", NSRange(location: 9, length: 1),
            NoteEngine.adjusting(
                marker, forEdit: NSRange(location: 3, length: 0), changeInLength: 5,
                documentLength: 20))
        check(
            "a marker before an insertion stays", marker,
            NoteEngine.adjusting(
                marker, forEdit: NSRange(location: 6, length: 0), changeInLength: 5,
                documentLength: 20))
        check(
            "an insertion at a marker's own start shifts it", NSRange(location: 6, length: 1),
            NoteEngine.adjusting(
                marker, forEdit: NSRange(location: 4, length: 0), changeInLength: 2,
                documentLength: 20))
        check(
            "an insertion at a marker's own end leaves it", marker,
            NoteEngine.adjusting(
                marker, forEdit: NSRange(location: 5, length: 0), changeInLength: 2,
                documentLength: 20))
        check(
            "a marker the edit ran through is dropped", nil,
            NoteEngine.adjusting(
                marker, forEdit: NSRange(location: 3, length: 3), changeInLength: -2,
                documentLength: 8))
        check(
            "a marker past the end of the document is dropped", nil,
            NoteEngine.adjusting(
                marker, forEdit: NSRange(location: 0, length: 6), changeInLength: -6,
                documentLength: 0))
        check(
            "a block grows around an edit inside it", NSRange(location: 2, length: 12),
            NoteEngine.adjusting(
                NSRange(location: 2, length: 10), forEdit: NSRange(location: 5, length: 0),
                changeInLength: 2, documentLength: 20))
        check(
            "a block shrinks around a deletion inside it", NSRange(location: 2, length: 7),
            NoteEngine.adjusting(
                NSRange(location: 2, length: 10), forEdit: NSRange(location: 5, length: 3),
                changeInLength: -3, documentLength: 17))

        // The marker strip, on the Mac and on iOS, draws this store's order and selection and nothing else.
        let stripFile = directory.appendingPathComponent("strip.json")
        let stripSuite = "spotter.note.strip.tests.\(UUID().uuidString)"
        let stripDefaults = UserDefaults(suiteName: stripSuite)!
        defer { stripDefaults.removePersistentDomain(forName: stripSuite) }
        var stripClock = fixedDate
        let strip = NoteStore(fileURL: stripFile, defaults: stripDefaults, now: { stripClock })
        strip.updateSelectedContent("# Oldest")
        let oldestID = strip.selectedID!
        stripClock = fixedDate.addingTimeInterval(10)
        let middleID = strip.createNote(title: "Middle")
        strip.setEmoji("🧭", for: middleID)
        stripClock = fixedDate.addingTimeInterval(20)
        let newestID = strip.createNote(title: "Newest")
        strip.setEmoji("🆕", for: newestID)
        check("markers run newest first", [newestID, middleID, oldestID], strip.notes.map(\.id))
        check("each marker is its own Note's Emoji", ["🆕", "🧭", nil], strip.notes.map(\.emoji))
        stripClock = fixedDate.addingTimeInterval(25)
        strip.setEmoji("🧩", for: middleID)
        check("changing an Emoji does not reorder", [newestID, middleID, oldestID], strip.notes.map(\.id))
        strip.setTitle("Middle renamed", for: middleID)
        check("renaming moves the Note to the front", [middleID, newestID, oldestID], strip.notes.map(\.id))
        strip.setTitle("Middle", for: middleID)
        // Restore the order the remaining checks expect: newest, middle, oldest.
        stripClock = fixedDate.addingTimeInterval(26)
        strip.setTitle("Newest!", for: newestID)
        strip.setTitle("Newest", for: newestID)
        strip.select(strip.notes.first { $0.id == newestID }!)
        check("a new Note is the one selected", newestID, strip.selectedID)
        strip.select(strip.notes[2])
        stripClock = fixedDate.addingTimeInterval(30)
        strip.updateSelectedContent("# Oldest\nedited")
        check("an edit moves its marker to the front", [oldestID, newestID, middleID], strip.notes.map(\.id))
        check("an edit keeps its Note selected", oldestID, strip.selectedID)
        check("previous wraps from the first marker to the last", middleID, strip.selectAdjacent(.previous)?.id)
        check("next wraps from the last marker to the first", oldestID, strip.selectAdjacent(.next)?.id)
        check("next steps to the following marker", newestID, strip.selectAdjacent(.next)?.id)
        await strip.flush()
        let stripReopened = NoteStore(fileURL: stripFile, defaults: stripDefaults, now: { stripClock })
        check("the open Note is remembered across launches", newestID, stripReopened.selectedID)
        check("the order is remembered across launches", [oldestID, newestID, middleID], stripReopened.notes.map(\.id))
        let spareID = strip.createNote(title: "Spare")
        strip.select(strip.notes[2])
        strip.delete(strip.notes[0])
        check("deleting another Note leaves the selection alone", newestID, strip.selectedID)
        check("the deleted Note leaves the strip", [oldestID, newestID, middleID], strip.notes.map(\.id))
        check("the deleted Note is tombstoned", true, strip.syncSnapshot.tombstones.contains { $0.id == spareID })
        strip.delete(strip.notes[1])
        check("deleting the open Note selects the one that takes its place", middleID, strip.selectedID)
        strip.delete(strip.notes[1])
        check("deleting the last marker selects the one before it", oldestID, strip.selectedID)
        strip.delete(strip.notes[0])
        check("deleting the only Note leaves nothing selected", nil, strip.selectedID)
        check("an empty strip has nowhere to navigate", nil, strip.selectAdjacent(.next)?.id)
        check("an empty store still creates and selects", strip.createNote(), strip.selectedID)

        // Tints: a color is a user modification that syncs, but never one that reorders the list.
        let tintFile = directory.appendingPathComponent("tints.json")
        let tintSuite = "spotter.note.tint.tests.\(UUID().uuidString)"
        let tintDefaults = UserDefaults(suiteName: tintSuite)!
        defer { tintDefaults.removePersistentDomain(forName: tintSuite) }
        var clock = fixedDate
        let tinted = NoteStore(fileURL: tintFile, defaults: tintDefaults, now: { clock })
        tinted.updateSelectedContent("First")
        let firstID = tinted.selectedID!
        clock = fixedDate.addingTimeInterval(10)
        let latestID = tinted.createNote(content: "Second")
        check("a new note starts untinted", nil, tinted.selectedNote?.tint)

        clock = fixedDate.addingTimeInterval(20)
        tinted.setTint(.blue, for: firstID)
        let recolored = tinted.notes.first { $0.id == firstID }
        check("tint applies", NoteTint.blue, recolored?.tint)
        check("tint bumps the sync timestamp", clock, recolored?.updatedAt)
        check("tint leaves the order timestamp alone", fixedDate, recolored?.contentUpdatedAt)
        check("tint does not reorder the list", latestID, tinted.notes.first?.id)
        await tinted.flush()
        let reopenedTints = NoteStore(fileURL: tintFile, defaults: tintDefaults, now: { clock })
        check("tint persists", NoteTint.blue, reopenedTints.notes.first { $0.id == firstID }?.tint)
        check("reopening keeps the untinted order", latestID, reopenedTints.notes.first?.id)
        reopenedTints.setTint(nil, for: firstID)
        check("a tint can be cleared", nil, reopenedTints.notes.first { $0.id == firstID }?.tint)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let legacyNote = Data(
            """
            {"id":"\(firstID.uuidString)","content":"Legacy","createdAt":"2023-11-14T22:13:20Z",\
            "updatedAt":"2023-11-14T22:13:20Z"}
            """.utf8)
        let decodedLegacy = try! decoder.decode(SpotterNote.self, from: legacyNote)
        check("a pre-tint note decodes untinted", nil, decodedLegacy.tint)
        check(
            "a pre-tint note orders by its edit time", decodedLegacy.updatedAt,
            decodedLegacy.contentUpdatedAt)
        let futureTint = Data(
            """
            {"id":"\(firstID.uuidString)","content":"Future","createdAt":"2023-11-14T22:13:20Z",\
            "updatedAt":"2023-11-14T22:13:20Z","tint":"chartreuse"}
            """.utf8)
        let decodedFutureTint = try? decoder.decode(SpotterNote.self, from: futureTint)
        check("an unknown tint reads as untinted rather than failing", "Future", decodedFutureTint?.content)
        check("an unknown tint reads as no tint", nil, decodedFutureTint?.tint ?? nil)

        let redTwin = SpotterNote(
            id: firstID, content: "Same", createdAt: fixedDate, updatedAt: fixedDate, tint: .red)
        let blueTwin = SpotterNote(
            id: firstID, content: "Same", createdAt: fixedDate, updatedAt: fixedDate, tint: .blue)
        check(
            "identical notes with different tints converge",
            NoteSyncMerge.preferred(.note(redTwin), .note(blueTwin)),
            NoteSyncMerge.preferred(.note(blueTwin), .note(redTwin)))

        let bulletLine = "- alpha\n- beta\n"
        let indented = NoteEngine.applyingListIndent(
            .indent, to: bulletLine, selection: NSRange(location: 4, length: 0))
        check(
            "tab mid-line nests the caret's list line",
            "  - alpha\n- beta\n", indented?.text ?? "")
        check(
            "the caret rides its line through the indent",
            NSRange(location: 6, length: 0), indented?.selection ?? NSRange())
        let outdented = NoteEngine.applyingListIndent(
            .outdent, to: "  - alpha\n", selection: NSRange(location: 6, length: 0))
        check("shift-tab removes one indent unit", "- alpha\n", outdented?.text ?? "")
        let tabOutdent = NoteEngine.applyingListIndent(
            .outdent, to: "\t1. one\n", selection: NSRange(location: 3, length: 0))
        check("a legacy tab level outdents whole", "1. one\n", tabOutdent?.text ?? "")
        let span = NoteEngine.applyingListIndent(
            .indent, to: "- a\nplain\n- b\n", selection: NSRange(location: 0, length: 12))
        check(
            "a spanning selection indents only its list lines",
            "  - a\nplain\n  - b\n", span?.text ?? "")
        check(
            "tab on prose is not an indent",
            true, NoteEngine.applyingListIndent(
                .indent, to: "just prose\n", selection: NSRange(location: 3, length: 0)) == nil)

        func deletion(_ text: String, _ caret: Int, _ length: Int = 0) -> NSRange? {
            NoteEngine.listMarkerDeletion(
                in: text, selection: NSRange(location: caret, length: length))
        }
        check("delete takes a whole todo marker", NSRange(location: 0, length: 6), deletion("- [ ] task", 6))
        check("delete takes a whole bullet marker", NSRange(location: 0, length: 2), deletion("- item", 2))
        check("delete takes a starred bullet marker", NSRange(location: 0, length: 2), deletion("* item", 2))
        check("delete takes a whole ordered marker", NSRange(location: 0, length: 3), deletion("1. item", 3))
        check("delete takes a two-digit ordered marker", NSRange(location: 0, length: 4), deletion("10. item", 4))
        check(
            "delete takes an indented todo's indentation with it",
            NSRange(location: 0, length: 8), deletion("  - [ ] task", 8))
        check(
            "delete takes a twice-nested bullet's indentation with it",
            NSRange(location: 0, length: 6), deletion("    - item", 6))
        check(
            "delete takes a legacy tab indent with it",
            NSRange(location: 0, length: 4), deletion("\t1. item", 4))
        check("delete empties an empty item", NSRange(location: 0, length: 2), deletion("- ", 2))
        check("delete empties an empty todo", NSRange(location: 0, length: 6), deletion("- [ ] ", 6))
        check(
            "delete finds the marker on a later line",
            NSRange(location: 6, length: 2), deletion("intro\n- item", 8))
        check("a caret in the item's text deletes normally", nil, deletion("- item", 4))
        check("a caret at the line's start deletes normally", nil, deletion("- item", 0))
        check("a caret opening a later line deletes normally", nil, deletion("intro\n- item", 6))
        check("a caret inside the todo marker deletes normally", nil, deletion("- [ ] task", 4))
        check("a selection deletes normally", nil, deletion("- [ ] task", 6, 4))
        check("prose deletes normally", nil, deletion("plain text", 5))
        check(
            "a marker inside a fence is literal text", nil,
            deletion("```\n- item\n```", 6))
        check("a caret past the end deletes normally", nil, deletion("- item", 99))

        // ── iCloud records ──────────────────────────────────────────────────────────────────────
        let cloudDate = Date(timeIntervalSince1970: 1_700_000_000.123456)
        let cloudNote = SpotterNote(
            emoji: "☁️", title: "云端", content: "Body", createdAt: cloudDate, updatedAt: cloudDate.addingTimeInterval(5),
            contentUpdatedAt: cloudDate.addingTimeInterval(4), tint: .orange)
        let noteRecord = NoteCloudRecord.makeRecord(for: .note(cloudNote), systemFields: nil)
        check("a record is named by the Note's id", cloudNote.id.uuidString, noteRecord.recordID.recordName)
        check("a record lives in the Notes zone", NoteCloudRecord.zoneID, noteRecord.recordID.zoneID)
        check("a Note round-trips through its record", NoteSyncItem.note(cloudNote), NoteCloudRecord.item(from: noteRecord))
        let cloudDeletion = NoteTombstone(id: cloudNote.id, deletedAt: cloudDate.addingTimeInterval(60))
        NoteCloudRecord.populate(noteRecord, with: .tombstone(cloudDeletion))
        check("a deletion overwrites the Note's record", NoteSyncItem.tombstone(cloudDeletion),
            NoteCloudRecord.item(from: noteRecord))
        check("a deletion clears the Note's text", nil, noteRecord.encryptedValues["content"] as? String)
        var millisecondNote = cloudNote
        millisecondNote.updatedAt = Date(timeIntervalSince1970: (cloudNote.updatedAt.timeIntervalSince1970 * 1000).rounded(.down) / 1000)
        check("CloudKit's millisecond dates are not an edit", NoteCloudRecord.digest(.note(cloudNote)),
            NoteCloudRecord.digest(.note(millisecondNote)))
        var editedNote = cloudNote
        editedNote.content += "!"
        check("an edit changes the digest", false,
            NoteCloudRecord.digest(.note(cloudNote)) == NoteCloudRecord.digest(.note(editedNote)))
        check("a deletion's digest differs from its Note's", false,
            NoteCloudRecord.digest(.note(cloudNote)) == NoteCloudRecord.digest(.tombstone(cloudDeletion)))
        let restored = NoteCloudRecord.decodeSystemFields(NoteCloudRecord.encodeSystemFields(of: noteRecord))
        check("system fields keep the record's identity", noteRecord.recordID, restored?.recordID)
        let reused = NoteCloudRecord.makeRecord(
            for: .note(editedNote), systemFields: NoteCloudRecord.encodeSystemFields(of: noteRecord))
        check("a saved record is reused for the next save", NoteSyncItem.note(editedNote), NoteCloudRecord.item(from: reused))
        check("a record keeps the Emoji and title apart", ["☁️", "云端", "Body"],
            NoteCloudRecord.item(from: NoteCloudRecord.makeRecord(for: .note(cloudNote), systemFields: nil)).flatMap {
                if case .note(let n) = $0 { [n.emoji ?? "", n.title, n.content] } else { nil }
            } ?? [])
        let legacyRecord = CKRecord(recordType: NoteCloudRecord.recordType, recordID: NoteCloudRecord.recordID(for: UUID()))
        legacyRecord.encryptedValues["content"] = "# 🧭 Trip\n- Pack"
        legacyRecord["createdAt"] = cloudDate
        let legacyItem = NoteCloudRecord.item(from: legacyRecord)
        check("a record from before titles were separate is split", ["🧭", "Trip", "- Pack"],
            legacyItem.flatMap { if case .note(let n) = $0 { [n.emoji ?? "", n.title, n.content] } else { nil } } ?? [])
        var retitled = cloudNote
        retitled.title = "改名"
        check("a new title changes the digest", false,
            NoteCloudRecord.digest(.note(cloudNote)) == NoteCloudRecord.digest(.note(retitled)))
        var reEmoji = cloudNote
        reEmoji.emoji = "🌧️"
        check("a new Emoji changes the digest", false,
            NoteCloudRecord.digest(.note(cloudNote)) == NoteCloudRecord.digest(.note(reEmoji)))
        let foreign = CKRecord(recordType: "Other", recordID: NoteCloudRecord.recordID(for: cloudNote.id))
        check("a record of another type is ignored", nil, NoteCloudRecord.item(from: foreign))
        let unnamed = CKRecord(recordType: NoteCloudRecord.recordType,
            recordID: CKRecord.ID(recordName: "not-a-uuid", zoneID: NoteCloudRecord.zoneID))
        check("a record not named by a UUID is ignored", nil, NoteCloudRecord.item(from: unnamed))

        // ── Renamed from Jotter: notes and preferences carry over once ─────────────────────────
        let renameRoot = directory.appendingPathComponent("rename-support", isDirectory: true)
        let jotterNotes = renameRoot.appendingPathComponent("com.marcusfei.jotter/Notes", isDirectory: true)
        try! FileManager.default.createDirectory(at: jotterNotes, withIntermediateDirectories: true)
        try! Data("{\"version\":3,\"notes\":[]}".utf8).write(to: jotterNotes.appendingPathComponent("notes.json"))
        try! Data("{}".utf8).write(to: jotterNotes.appendingPathComponent("cloudkit-state.json"))
        let renameSuite = "hexjot.rename.tests.\(UUID().uuidString)"
        let renameDefaults = UserDefaults(suiteName: renameSuite)!
        defer { renameDefaults.removePersistentDomain(forName: renameSuite) }
        let jotterPrefs: [String: Any] = [
            "note.background-style": "linedPaper", "NSWindow Frame JotterNotes": "1 2 3 4",
            "note.folder-sync.path": "/old/folder",
        ]
        check("the first launch carries Jotter over", true, JotterRenameMigration.run(
            applicationSupport: renameRoot, newBundleID: "com.marcusfei.hexjot", defaults: renameDefaults,
            oldPreferences: jotterPrefs))
        let hexjotNotes = renameRoot.appendingPathComponent("com.marcusfei.hexjot/Notes", isDirectory: true)
        check("Jotter's notes are copied", true,
            FileManager.default.fileExists(atPath: hexjotNotes.appendingPathComponent("notes.json").path))
        check("Jotter's iCloud state is not copied", false,
            FileManager.default.fileExists(atPath: hexjotNotes.appendingPathComponent("cloudkit-state.json").path))
        check("Jotter's original notes stay in place", true,
            FileManager.default.fileExists(atPath: jotterNotes.appendingPathComponent("notes.json").path))
        check("preferences carry over", "linedPaper", renameDefaults.string(forKey: "note.background-style"))
        check("the window frame follows the new name", "1 2 3 4", renameDefaults.string(forKey: "NSWindow Frame HexjotNotes"))
        check("folder sync settings are left behind", nil, renameDefaults.string(forKey: "note.folder-sync.path"))
        try! Data("changed".utf8).write(to: jotterNotes.appendingPathComponent("notes.json"))
        check("it runs only once", false, JotterRenameMigration.run(
            applicationSupport: renameRoot, newBundleID: "com.marcusfei.hexjot", defaults: renameDefaults,
            oldPreferences: jotterPrefs))
        check("a second run never replaces Hexjot's notes", "{\"version\":3,\"notes\":[]}",
            String(decoding: try! Data(contentsOf: hexjotNotes.appendingPathComponent("notes.json")), as: UTF8.self))

        // ── Settings: shortcut labels and update versions ──────────────────────────────────────
        check("the default shortcut reads as Control-Option-Command-Period", "⌃⌥⌘.", HotKey.defaultOpen.displayString)
        check("a new note adds Shift", "⌃⌥⇧⌘.", HotKey.defaultOpen.newNoteVariant?.displayString)
        check("a shortcut with Shift has no new-note variant", nil,
            HotKey(keyCode: 45, modifiers: 256 | 512, label: "n").newNoteVariant)
        check("a typed key is shown uppercased", "⌘N", HotKey(keyCode: 45, modifiers: 256, label: "n").displayString)
        check("Space is named", "⌥Space", HotKey(keyCode: 49, modifiers: 2048, label: " ").displayString)
        check("a shortcut round-trips through defaults", HotKey.defaultOpen,
            HotKey(dictionary: HotKey.defaultOpen.dictionary))
        check("a saved shortcut without a label still loads", 47,
            HotKey(dictionary: ["carbonKeyCode": 47, "carbonModifiers": 4352])?.keyCode)
        check("0.10.0 is newer than 0.9.1", true, UpdateChecker.isNewer("0.10.0", than: "0.9.1"))
        check("the same version is not newer", false, UpdateChecker.isNewer("0.1.0", than: "0.1.0"))
        check("a missing patch counts as zero", false, UpdateChecker.isNewer("0.1", than: "0.1.0"))
        check("an older version is not newer", false, UpdateChecker.isNewer("0.0.9", than: "0.1.0"))

        // One sideways scroll gesture over the editor changes the Note at most once.
        typealias SwipeEvent = (phase: NoteSwipePhase, x: Double, y: Double)
        func swipe(_ events: [SwipeEvent], inverted: Bool = true, tracker: NoteSwipeTracker = NoteSwipeTracker())
            -> (fired: [NoteNavigationDirection], consumed: [Bool], tracker: NoteSwipeTracker) {
            var tracker = tracker
            let outcomes = events.map {
                tracker.handle(phase: $0.phase, deltaX: $0.x, deltaY: $0.y, isDirectionInverted: inverted)
            }
            return (outcomes.compactMap(\.navigation), outcomes.map(\.consumesEvent), tracker)
        }
        let leftSwipe: [SwipeEvent] = [(.began, -2, 0), (.changed, -18, 1), (.changed, -25, -1), (.changed, -30, 0), (.ended, 0, 0)]
        let rightSwipe: [SwipeEvent] = leftSwipe.map { ($0.phase, -$0.x, $0.y) }
        let leftMomentum: [SwipeEvent] = [(.momentum, -40, 0), (.momentum, -30, 0), (.momentum, -90, 0)]
        let swipedLeft = swipe(leftSwipe)
        check("a swipe left selects the next Note once", [NoteNavigationDirection.next], swipedLeft.fired)
        check("a sideways swipe is kept from the scroll view between its ends",
            [false, true, true, true, false], swipedLeft.consumed)
        check("a swipe right selects the previous Note once", [NoteNavigationDirection.previous], swipe(rightSwipe).fired)
        check("classic scrolling still reads a finger moving left as next",
            [NoteNavigationDirection.next], swipe(rightSwipe, inverted: false).fired)
        check("classic scrolling still reads a finger moving right as previous",
            [NoteNavigationDirection.previous], swipe(leftSwipe, inverted: false).fired)
        check("travel after the change never changes the Note again", [NoteNavigationDirection.next],
            swipe([(.began, -3, 0), (.changed, -60, 0), (.changed, -200, 0), (.changed, -400, 0), (.ended, 0, 0)]).fired)
        check("the change fires on the event that crosses the threshold", [NoteNavigationDirection.next],
            swipe([(.began, -4, 0), (.changed, -(NoteSwipeTracker.fireDistance - 4), 0)]).fired)
        check("a nudge short of the threshold changes nothing", [NoteNavigationDirection](),
            swipe([(.began, -4, 0), (.changed, -(NoteSwipeTracker.fireDistance - 5), 0), (.ended, 0, 0)]).fired)
        check("a swipe that returns to where it began changes nothing", [NoteNavigationDirection](),
            swipe([(.began, -5, 0), (.changed, -25, 0), (.changed, 25, 0), (.changed, -8, 0), (.ended, 0, 0)]).fired)
        let flick = swipe(leftMomentum, tracker: swipe([(.began, -6, 0), (.changed, -20, 0), (.ended, 0, 0)]).tracker)
        check("momentum never completes a short flick", [NoteNavigationDirection](), flick.fired)
        check("momentum after a sideways swipe never scrolls the page", [true, true, true], flick.consumed)
        check("momentum after a completed swipe never skips a second Note", [NoteNavigationDirection](),
            swipe(leftMomentum, tracker: swipedLeft.tracker).fired)
        let verticalDrift = swipe([(.began, 0, -3), (.changed, -1, -6), (.changed, -90, -2), (.changed, -200, 0), (.ended, 0, 0)])
        check("a scroll that began vertical never changes the Note", [NoteNavigationDirection](), verticalDrift.fired)
        check("a scroll that began vertical stays an ordinary scroll throughout",
            [false, false, false, false, false], verticalDrift.consumed)
        check("momentum after a vertical scroll still scrolls the page", [false, false, false],
            swipe(leftMomentum, tracker: verticalDrift.tracker).consumed)
        check("a diagonal start is a vertical scroll", [NoteNavigationDirection](),
            swipe([(.began, -4, -3), (.changed, -120, 0), (.ended, 0, 0)]).fired)
        check("a new gesture after an ended one can change the Note again", [NoteNavigationDirection.next],
            swipe(leftSwipe, tracker: swipedLeft.tracker).fired)
        check("a new gesture after a cancelled one can change the Note again", [NoteNavigationDirection.previous],
            swipe(rightSwipe, tracker: swipe([(.began, -5, 0), (.changed, -20, 0), (.cancelled, 0, 0)]).tracker).fired)
        check("a vertical scroll does not disarm the next sideways swipe", [NoteNavigationDirection.next],
            swipe(leftSwipe, tracker: verticalDrift.tracker).fired)
        let adopted = swipe([(.changed, -50, 0), (.changed, -80, 0), (.ended, 0, 0)])
        check("a gesture that began over another view is never adopted", [NoteNavigationDirection](), adopted.fired)
        check("a gesture that began over another view scrolls as before", [false, false, false], adopted.consumed)
        let resting = swipe([(.idle, 0, 0), (.idle, -300, 0), (.cancelled, 0, 0)])
        check("phaseless events change nothing", [NoteNavigationDirection](), resting.fired)
        check("phaseless events reach the scroll view", [false, false, false], resting.consumed)
        print(failures == 0 ? "\nALL PASSED" : "\n\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }
}
