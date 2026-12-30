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
        do {
            let sample = "- [ ] 购物"
            func atEnd(_ text: String) -> NSRange { NSRange(location: text.utf16.count, length: 0) }
            check("toggle at end of last task", "- [x] 购物",
                  NoteEngine.togglingTask(in: sample, selection: atEnd(sample))?.text)
            check("toggle after newline is ignored", true,
                  NoteEngine.togglingTask(in: sample + "\n", selection: atEnd(sample + "\n")) == nil)
            let fenced = "```swift\n- item\n" + sample
            check("a fenced task is an example", true,
                  NoteEngine.togglingTask(in: fenced, selection: atEnd(fenced)) == nil)
            check("cannot move code", true,
                  NoteEngine.movingListItem(in: fenced, at: fenced.utf16.count, by: -1) == nil)
            let numbered = "9. A\n  - 子项\n10. B"
            let move = NoteEngine.movingListItem(in: numbered, at: numbered.utf16.count, by: -1)
            check("move preserves children and starting number", "9. B\n10. A\n  - 子项", move?.text)
            check("caret follows item after renumber", 4, move?.selection.location)
            check("drag to last sibling", "- B\n- C\n- A\n",
                  NoteEngine.movingListItem(in: "- A\n- B\n- C\n", at: 2, by: 0, to: 9)?.text)
            check("a blank separates lists", true,
                  NoteEngine.movingListItem(in: "- A\n\n- B", at: 2, by: 1) == nil)
            check("highlight is plain markdown", "==购物==",
                  NoteEngine.applying(.highlight, to: "购物", selection: NSRange(location: 0, length: 2)).text)
            let code = "```swift\nlet x = 5 // let\nprint(\"true\")\n```"
            var tokens: [CodeInk.Token] = []
            CodeInk.enumerate(code, in: NSRange(location: 0, length: code.utf16.count)) { token, _ in tokens.append(token) }
            check("code tokens respect comments and strings", [.keyword, .number, .comment, .string], tokens)

            let preciseURL = directory.appendingPathComponent("offline.json")
            let preciseDate = fixedDate.addingTimeInterval(0.987)
            let offline = NoteStore(fileURL: preciseURL, defaults: defaults, now: { preciseDate })
            let offlineID = offline.notes[3].id
            offline.updateContent("edited offline", for: offlineID)
            await offline.flush()
            let relaunched = NoteStore(fileURL: preciseURL, defaults: defaults, now: { preciseDate })
            check("fractional date survives restart", preciseDate, relaunched.notes[3].updatedAt)
            var earlier = relaunched.notes[3]
            earlier.updatedAt = fixedDate.addingTimeInterval(0.121)
            earlier.content = ""
            relaunched.applyRemoteSnapshot(NoteSyncSnapshot(notes: [earlier], tombstones: []))
            check("an earlier remote clear cannot overwrite offline edits", "edited offline", relaunched.notes[3].content)
            earlier.updatedAt = preciseDate.addingTimeInterval(1)
            relaunched.applyRemoteSnapshot(NoteSyncSnapshot(notes: [earlier], tombstones: []))
            check("a newer remote clear archives local text", "edited offline", relaunched.history.first?.note.content)
            await relaunched.flush()

            var clock = fixedDate
            let timelineURL = directory.appendingPathComponent("timeline.json")
            let timeline = NoteStore(fileURL: timelineURL, defaults: defaults, now: { clock })
            let target = timeline.notes[4].id
            timeline.updateContent("one", for: target)
            timeline.updateContent("two", for: target)
            check("typing is coalesced", true, timeline.history.isEmpty)
            clock.addTimeInterval(31)
            timeline.updateContent("three", for: target)
            check("pause preserves the previous draft", ["two"], timeline.history.map { $0.note.content })
            for step in 1...15 {
                clock.addTimeInterval(20)
                timeline.updateContent("draft " + String(step), for: target)
            }
            check("continuous editing captures a five-minute checkpoint", ["draft 14", "two"],
                  timeline.history.map { $0.note.content })
            timeline.checkpointEdits()
            timeline.setTint(.blue, for: target)
            timeline.checkpointEdits()
            check("suspend saves once and tint does not add a version", 3, timeline.history.count)
            await timeline.flush()
            let recovered = NoteStore(fileURL: timelineURL, defaults: defaults, now: { clock })
            check("edits survive restart in reverse order", ["draft 15", "draft 14", "two"],
                  recovered.history.map { $0.note.content })
            check("history hides the open draft", ["draft 14", "two"],
                  recovered.versions(for: target, matching: "").map { $0.note.content })
            check("history search keeps matching previews", ["draft 14"],
                  recovered.versions(for: target, matching: "DRAFT").map { $0.note.content })
            check("history is scoped to the selected page", true,
                  recovered.versions(for: recovered.notes[0].id, matching: "").isEmpty)
            clock.addTimeInterval(61 * 86400)
            timeline.pruneHistory()
            timeline.mergeHistory(recovered.history)
            check("expired cloud versions cannot return", true, timeline.history.isEmpty)

            let url = directory.appendingPathComponent("media.json")
            let mediaStore = NoteStore(fileURL: url, defaults: defaults, now: { fixedDate })
            let page = mediaStore.notes[4].id
            mediaStore.positions.save(page, caret: 1, scroll: 132)
            let reopenedPositions = NotePositions(defaults: defaults)
            check("reading position survives relaunch", 132, reopenedPositions.read(page, in: "hello").scroll)
            check("caret cannot split emoji", 0, reopenedPositions.read(page, in: "😄").caret)
            check("another page starts at top", 0, reopenedPositions.read(UUID(), in: "hello").scroll)
            let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
            let key = try mediaStore.images.save(png)
            check("reject a mislabeled image", nil, try? mediaStore.images.save(Data("plain".utf8)))
            check("reject mismatched bytes", nil, try? mediaStore.images.save(png, expected: String(repeating: "0", count: 64)))
            check("reject paths in a manifest", true, mediaStore.images.file("../notes.json") == nil)
            try mediaStore.addImage(key, to: page)
            try mediaStore.addImage(key, to: page)
            let note = mediaStore.notes[4]
            check("only one copy per image", [key], note.imageIDs)
            check("an image alone can be cleared", true, note.canClear)
            let record = try NoteCloudRecord.upload(.note(note), systemFields: nil, images: mediaStore.images)
            let destination = NoteImages(directory: directory.appendingPathComponent("other"))
            check("missing local images block an upload", true,
                  (try? NoteCloudRecord.upload(.note(note), systemFields: nil, images: destination)) == nil)
            let downloaded = try NoteCloudRecord.download(record, images: destination)
            check("cloud round trip", .note(note), downloaded)
            check("download has a local thumbnail", true, destination.thumbnail(key, pixels: 8) != nil)
            var empty = note
            empty.imageIDs = []
            check("attachment changes affect sync digest", false,
                  NoteCloudRecord.digest(.note(note)) == NoteCloudRecord.digest(.note(empty)))
            NoteCloudRecord.populate(record, with: .note(empty))
            check("remove cloud assets and manifest", true, record["images"] == nil && record.encryptedValues["imageIDs"] == nil)

            mediaStore.clear(page)
            check("reset on clear", 0, reopenedPositions.read(page, in: "hello").scroll)
            await mediaStore.flush()
            let second = NoteStore(fileURL: url, defaults: defaults, now: { fixedDate })
            check("cleared image archived on disk", [key], second.history.first?.note.imageIDs)
            check("cleared page has no images", [], second.notes[4].imageIDs)
            if let saved = second.history.first {
                let versionRecord = try NoteCloudRecord.uploadVersion(saved, images: second.images)
                let versionID = versionRecord.recordID
                let known: Set<String> = [versionID.recordName]
                check("offline version queues an iCloud save", [.saveRecord(versionID)],
                      NoteCloudRecord.versionChanges(history: second.history, known: [], cutoff: second.historyCutoff))
                check("synced version does not upload again", [],
                      NoteCloudRecord.versionChanges(history: second.history, known: known, cutoff: second.historyCutoff))
                check("in-flight version is never mistaken for deletion", [],
                      NoteCloudRecord.versionChanges(history: [], known: known, cutoff: second.historyCutoff))
                check("expired version queues a cloud deletion", [.deleteRecord(versionID)],
                      NoteCloudRecord.versionChanges(history: [], known: known, cutoff: fixedDate))
                check("older clients ignore version records", nil, NoteCloudRecord.item(from: versionRecord))
                let peer = NoteStore(fileURL: directory.appendingPathComponent("peer.json"),
                                     defaults: defaults, now: { fixedDate })
                peer.updateContent("independent draft", for: page)
                peer.checkpointEdits()
                let version = try NoteCloudRecord.downloadVersion(versionRecord, images: peer.images)
                check("version record round trip", saved, version)
                if let version {
                    peer.mergeHistory([version, version])
                    peer.mergeHistory([version])
                    check("independent versions merge once", 2, peer.history.count)
                    check("syncing versions leaves live text alone", "independent draft", peer.notes[4].content)
                    peer.restore(version)
                    check("restore downloaded version with image", [key], peer.notes[4].imageIDs)
                    check("version image downloads on another device", true, peer.images.file(key) != nil)
                }
                await peer.flush()
            }
            second.updateContent("keep this", for: page)
            if let snapshot = second.history.first { second.restore(snapshot) }
            check("restore images", [key], second.notes[4].imageIDs)
            check("back up new text before restoring", "keep this", second.history.first?.note.content)
            await second.flush()
            let mac = NoteStore(fileURL: url, defaults: defaults, now: { fixedDate })
            let retained = mac.history
            mac.clear(page)
            await mac.flush()
            let afterClear = NoteStore(fileURL: url, defaults: defaults, now: { fixedDate })
            check("Mac archives the cleared page", retained.count + 1, afterClear.history.count)
            check("Mac clears the current page", false, afterClear.notes[4].canClear)
            try afterClear.addImage(key, to: page)
            await afterClear.flush()
            let later = NoteStore(fileURL: url, defaults: defaults, now: { fixedDate.addingTimeInterval(61 * 86400) })
            check("expire history", true, later.history.isEmpty)
            check("live images survive history expiry", true, later.images.file(key) != nil)
            await later.flush()
        } catch {
            failures += 1
            print("FAIL  attachment or history test threw", error)
        }

        let store = NoteStore(fileURL: fileURL, defaults: defaults, now: { fixedDate })
        let pageIDs = store.notes.map(\.id)
        check("six distinct pages on a fresh install", 6, Set(pageIDs).count)
        check("default markers match the welcome page", ["⛷️", "☕️", "🌲", "🎧", "📚", "✈️"],
              store.notes.compactMap(\.emoji))
        check("all markers pass the emoji picker validation", true,
              store.notes.compactMap(\.emoji).allSatisfy(NoteEngine.isSingleEmoji))
        check("welcome opens first", pageIDs[0], store.selectedID)
        check("welcome belongs to page one", pageIDs[0], store.welcomeNote?.id)
        check("welcome uses black glass", NoteTint.black, store.selectedNote?.tint)
        check("welcome contains Markdown", true, store.notes[0].content.contains("- "))
        check("five editors start blank", true, store.notes.dropFirst().allSatisfy { !$0.canClear })
        await store.flush()
        check("welcome survives restart", pageIDs[0],
              NoteStore(fileURL: fileURL, defaults: defaults).welcomeNote?.id)

        let replaySuite = "hexjot.replay.\(UUID().uuidString)"
        let replayDefaults = UserDefaults(suiteName: replaySuite)!
        defer { replayDefaults.removePersistentDomain(forName: replaySuite) }
        let replayFile = directory.appendingPathComponent("replay.json")
        let replay = NoteStore(fileURL: replayFile, defaults: replayDefaults)
        replay.select(replay.notes[2])
        replay.replayWelcome()
        check("opens existing welcome", pageIDs[0], replay.selectedID)
        check("opening welcome is not an edit", 0, replay.syncSnapshot.notes.count)
        replay.updateSelectedContent("Keep this note")
        replay.setBackgroundStyle(.linedPaper)
        let edited = replay.notes[0]
        replay.replayWelcome()
        check("restore uses an empty note", pageIDs[1], replay.selectedID)
        check("restore preserves the edited first note", edited, replay.notes[0])
        check("restore preserves its paper", NoteBackgroundStyle.linedPaper, replay.appearance(for: edited.id).background)
        replay.clear(pageIDs[1])
        await replay.flush()
        let afterClear = NoteStore(fileURL: replayFile, defaults: replayDefaults)
        check("cleared welcome stays gone", nil, afterClear.welcomeNote)
        check("edited welcome survives restart", "Keep this note", afterClear.notes[0].content)
        for id in pageIDs { afterClear.updateContent("Occupied", for: id) }
        let full = afterClear.notes
        check("restore refuses a full set", false, afterClear.replayWelcome())
        check("restore leaves full set unchanged", full, afterClear.notes)
        await afterClear.flush()

        check("untouched pages do not overwrite cloud data", 0, store.syncSnapshot.notes.count)
        check("new pages default to 42 percent transparency", 0.42, store.windowTransparency)
        store.setWindowTransparency(0.35)
        check("transparency supports individual percentages", 0.35, store.windowTransparency)
        check("tint defaults to half strength", 0.5, store.tintStrength)
        store.setTintStrength(2)
        check("tint is capped at full strength", 1, store.tintStrength)
        store.setTintStrength(-1)
        check("tint starts at ten percent", 0.1, store.tintStrength)
        for step in 1...10 {
            let strength = Double(step) / 10
            store.setTintStrength(strength)
            check("glass tint step \(step)", strength, store.tintStrength)
        }
        check("old slider values snap on read", 0.2, NoteAppearance.snappedStrength(0.19))
        store.setTintStrength(0.71)
        check("tint does not change transparency", 0.35, store.windowTransparency)
        check("tint strength stays out of cloud notes", 0, store.syncSnapshot.notes.count)
        check("background defaults to plain", NoteBackgroundStyle.plain, store.backgroundStyle)
        store.setBackgroundStyle(.linedPaper)
        check("background switches to lined paper", NoteBackgroundStyle.linedPaper, store.backgroundStyle)
        check("lined paper starts white", LinedPaperColor.white, store.linedPaperColor)
        store.setLinedPaperColor(.yellow)
        store.setBackgroundStyle(.plain)
        check("glass keeps its own tint", NoteTint.black, store.selectedNote?.tint)
        store.setBackgroundStyle(.linedPaper)
        check("returning to lined paper keeps yellow", LinedPaperColor.yellow, store.linedPaperColor)
        store.setLinedPaperColor(.green)
        check("paper color stays device-local", 0, store.syncSnapshot.notes.count)
        store.setTintStrength(0.3)
        check("paper preserves the snapped glass tint", 0.7, store.tintStrength)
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
        check("black is a preset", true, NoteTint.selectable.contains(.black))
        check("black uses the existing RGB format", "#000000", NoteTint.black.rawValue)
        check("black round trips", NoteTint.black, NoteTint(rawValue: "#000000"))
        check("nonfinite transparency is safe", 0.0, NoteAppearance.clamped(.nan))
        check("transparency upper bound", 0.95, NoteAppearance.clamped(2))
        check("transparency lower bound", 0.0, NoteAppearance.clamped(-1))
        check("invalid hex tint", nil, NoteTint(rawValue: "#zzzzzz"))
        check("legacy tints read", NoteTint.mint, NoteTint(rawValue: "mint"))
        check("custom RGB tint name", "#FFA700", NoteTint.custom(255, 167, 0).rawValue)
        await store.flush()
        let reopened = NoteStore(fileURL: fileURL, defaults: defaults, now: { fixedDate })
        check("persist all six pages", pageIDs, reopened.notes.map(\.id))
        check("persist content", "# Persisted\nBody", reopened.selectedNote?.content)
        check("persist title", "Persisted", reopened.selectedNote?.title)
        check("persist Emoji", "📌", reopened.selectedNote?.emoji)
        check("tint strength persists", 0.7, reopened.tintStrength)
        check("window transparency persists", 0.35, reopened.windowTransparency)
        check("background style persists", NoteBackgroundStyle.linedPaper, reopened.backgroundStyle)
        check("green paper persists", LinedPaperColor.green, reopened.linedPaperColor)
        reopened.select(reopened.notes[1])
        check("other notes still default to white", LinedPaperColor.white, reopened.linedPaperColor)
        check("page two keeps its own tint strength", 0.5, reopened.tintStrength)
        check("page two keeps its own transparency", 0.42, reopened.windowTransparency)
        check("page two keeps its own style", NoteBackgroundStyle.plain, reopened.backgroundStyle)
        reopened.setBackgroundStyle(.gridPaper)
        reopened.setBackgroundStyle(.transparent)
        let styled = NoteStore(fileURL: fileURL, defaults: defaults, now: { fixedDate })
        check("clear background persists", NoteBackgroundStyle.transparent, styled.backgroundStyle)
        check("paper survives changing modes", NoteBackgroundStyle.gridPaper, styled.preferredPaper)
        styled.select(styled.notes[2])
        defaults.set(0.45, forKey: "note.window-transparency")
        defaults.set("graph-paper", forKey: "note.background-style")
        check("an unknown background reads as plain", NoteBackgroundStyle.plain,
              NoteStore(fileURL: fileURL, defaults: defaults, now: { fixedDate }).backgroundStyle)
        defaults.set(NoteBackgroundStyle.linedPaper.rawValue, forKey: "note.background-style")

        let oldDefaults = NoteStore(fileURL: fileURL, defaults: defaults, now: { fixedDate })
        check("previous global background carries over", NoteBackgroundStyle.linedPaper, oldDefaults.backgroundStyle)
        check("previous global transparency carries over", 0.45, oldDefaults.windowTransparency)
        reopened.select(reopened.notes[0])
        check("page one still has its settings", 0.35, reopened.windowTransparency)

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

        let pages: [NotePageID] = [.settings] + pageIDs.map(NotePageID.note)
        check("settings precedes the first note", .settings, pages[1].neighbor(.previous, in: pages))
        check("swiping forward from settings opens note one", pages[1], pages[0].neighbor(.next, in: pages))
        check("no page before settings", nil, pages[0].neighbor(.previous, in: pages))
        check("no page past the last note", nil, pages[6].neighbor(.next, in: pages))
        check("the last note can go back", pages[5], pages[6].neighbor(.previous, in: pages))
        check("no stored note before the first note", nil, reopened.adjacentNote(.previous)?.id)
        check("swipe forward from first", pageIDs[1], reopened.adjacentNote(.next)?.id)
        check("previous wraps to six", pageIDs[5], reopened.selectAdjacent(.previous)?.id)
        check("no swipe after the last note", nil, reopened.adjacentNote(.next)?.id)
        check("swipe back from last", pageIDs[4], reopened.adjacentNote(.previous)?.id)
        check("next wraps to one", pageIDs[0], reopened.selectAdjacent(.next)?.id)
        reopened.select(reopened.notes[1])
        reopened.setTint(.blue, for: pageIDs[1])
        reopened.clear(pageIDs[1])
        await reopened.flush()
        let cleared = NoteStore(fileURL: fileURL, defaults: defaults, now: { fixedDate })
        check("cleared tips stay empty after restart", ["", ""],
              [cleared.notes[1].title, cleared.notes[1].content])
        check("clearing keeps color and emoji", true,
              cleared.notes[1].emoji == "☕️" && cleared.notes[1].tint == .blue)
        check("clearing syncs as a normal edit", "", cleared.syncSnapshot.notesByID[pageIDs[1]]?.content)
        check("clearing never creates tombstones", [], cleared.syncSnapshot.tombstones)
        check("cleared page stays selected", pageIDs[1], cleared.selectedID)

        let synced = SpotterNote(content: "# Synced", createdAt: fixedDate)
        reopened.applyRemoteSnapshot(NoteSyncSnapshot(notes: [synced], tombstones: []))
        check("a legacy note fills a free slot", synced.id, reopened.notes[2].id)
        reopened.select(synced)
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
        check("deletion wins an exact timestamp tie", nil, reopened.syncSnapshot.notesByID[synced.id])
        check("a deleted legacy note leaves a usable page", pageIDs[2], reopened.selectedID)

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
        check("the store refuses to resurrect a deleted note", nil, reopened.syncSnapshot.notesByID[synced.id])
        await reopened.flush()
        let afterDelete = NoteStore(fileURL: fileURL, defaults: defaults, now: { fixedDate })
        check("reopen keeps tombstone", [tiedDeletion], afterDelete.syncSnapshot.tombstones)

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
        let strip = NoteStore(fileURL: stripFile, defaults: stripDefaults, now: { newerDate })
        check("fresh devices use identical IDs", pageIDs, strip.notes.map(\.id))
        strip.select(strip.notes[4])
        strip.setTitle("Fifth", for: pageIDs[4])
        strip.setEmoji("🧭", for: pageIDs[4])
        strip.updateSelectedContent("A new idea")
        check("title, emoji and text edits keep the order", pageIDs, strip.notes.map(\.id))
        check("edits keep selection", pageIDs[4], strip.selectedID)
        strip.applyRemoteSnapshot(cleared.syncSnapshot)
        cleared.applyRemoteSnapshot(strip.syncSnapshot)
        check("two offline installs converge on six pages", pageIDs, cleared.notes.map(\.id))
        check("remote fifth page follows its own position", "A new idea", cleared.notes[4].content)
        check("remote clear does not restore tips", "", strip.notes[1].title)
        check("existing first page survives sync", "# Persisted\nBody", strip.notes[0].content)
        await strip.flush()
        let stripReopened = NoteStore(fileURL: stripFile, defaults: stripDefaults, now: { newerDate })
        check("the open page is remembered", pageIDs[4], stripReopened.selectedID)
        check("all markers stay in place", pageIDs, stripReopened.notes.map(\.id))
        check("a custom marker persists", "🧭", stripReopened.notes[4].emoji)

        let removed = NoteTombstone(id: pageIDs[0], deletedAt: newerDate)
        for device in [strip, cleared] {
            device.applyRemoteSnapshot(NoteSyncSnapshot(notes: [], tombstones: [removed]))
        }
        check("an older client can’t remove a slot", 6, strip.notes.count)
        check("remote deletion never resurrects welcome", "", strip.notes[0].content)
        check("deleted ID stays retired", false, strip.notes.contains { $0.id == removed.id })
        check("both devices agree on its successor", strip.notes[0].id, cleared.notes[0].id)

        let oldFile = directory.appendingPathComponent("old.json")
        let oldNotes = (0..<8).map { i in
            SpotterNote(emoji: "📌", title: "Old \(i)", content: "Body \(i)",
                        createdAt: fixedDate.addingTimeInterval(Double(i)))
        }
        let oldDocument = NoteSyncDocument(notes: oldNotes, selectedID: oldNotes[3].id)
        try! oldDocument.encoded().write(to: oldFile)
        stripDefaults.set(oldNotes[3].id.uuidString, forKey: "note.selected-id")
        let oldStore = NoteStore(fileURL: oldFile, defaults: stripDefaults, now: { newerDate })
        check("only six older notes are visible", Array(oldNotes.suffix(6).reversed()), oldStore.notes)
        check("legacy selection is restored", oldNotes[3].id, oldStore.selectedID)
        let inPlace = oldStore.notes.map(\.id)
        oldStore.updateSelectedContent("Revised")
        await oldStore.flush()
        let migrated = NoteStore(fileURL: oldFile, defaults: stripDefaults, now: { newerDate })
        check("legacy edits never shift slots", inPlace, migrated.notes.map(\.id))
        check("all older records remain available to sync", 8, migrated.syncSnapshot.notes.count)
        check("overflow survives relaunch", oldNotes[0], migrated.syncSnapshot.notesByID[oldNotes[0].id])
        check("no legacy record was deleted", [], migrated.syncSnapshot.tombstones)
        check("remote legacy batch uses the same order", inPlace, {
            let device = NoteStore(fileURL: directory.appendingPathComponent("device.json"), defaults: stripDefaults)
            device.applyRemoteSnapshot(NoteSyncSnapshot(notes: oldNotes.reversed(), tombstones: []))
            return device.notes.map(\.id)
        }())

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
        tinted.select(tinted.notes[1])
        tinted.updateSelectedContent("Second")
        check("a new note starts untinted", nil, tinted.selectedNote?.tint)

        clock = fixedDate.addingTimeInterval(20)
        tinted.setTint(.blue, for: firstID)
        let recolored = tinted.notes.first { $0.id == firstID }
        check("tint applies", NoteTint.blue, recolored?.tint)
        check("tint bumps the sync timestamp", clock, recolored?.updatedAt)
        check("tint leaves the order timestamp alone", fixedDate, recolored?.contentUpdatedAt)
        check("tint does not reorder the list", firstID, tinted.notes.first?.id)
        await tinted.flush()
        let reopenedTints = NoteStore(fileURL: tintFile, defaults: tintDefaults, now: { clock })
        check("tint persists", NoteTint.blue, reopenedTints.notes.first { $0.id == firstID }?.tint)
        check("reopening keeps the untinted order", firstID, reopenedTints.notes.first?.id)
        reopenedTints.select(reopenedTints.notes[0])
        reopenedTints.setBackgroundStyle(.frosted)
        reopenedTints.setBackgroundStyle(.frosted)
        check("dark glass keeps the underlying tint", NoteTint.frosted(.blue), reopenedTints.selectedNote?.tint)
        check("dark glass renders with white ink", NoteTint.black, reopenedTints.surface(for: reopenedTints.notes[0]).tint)
        reopenedTints.setBackgroundStyle(.plain)
        check("leaving dark glass restores the tint", NoteTint.blue, reopenedTints.selectedNote?.tint)
        reopenedTints.setTint(nil, for: firstID)
        check("a tint can be cleared", nil, reopenedTints.notes.first { $0.id == firstID }?.tint)
        var oldDraft = reopenedTints.notes[0]
        oldDraft.tint = .red
        oldDraft.content = "Earlier text"
        let oldVersion = NoteVersion(id: UUID(), note: oldDraft, date: clock)
        let preview = reopenedTints.previewNote(for: oldVersion)
        check("Time Machine keeps a neutral page neutral", nil, preview.tint)
        check("Time Machine shows the historical contents", true, preview.sameContents(as: oldDraft))
        check("Time Machine preserves the original snapshot", NoteTint.red, oldVersion.note.tint)
        reopenedTints.setTint(.blue, for: firstID)
        check("Time Machine follows the current page tint", NoteTint.blue, reopenedTints.previewNote(for: oldVersion).tint)
        reopenedTints.setTint(nil, for: firstID)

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
        var customNote = cloudNote
        customNote.tint = .custom(0, 35, 255)
        let customRecord = NoteCloudRecord.makeRecord(for: .note(customNote), systemFields: nil)
        check("custom tint round-trips through CloudKit", NoteSyncItem.note(customNote), NoteCloudRecord.item(from: customRecord))
        var glassNote = cloudNote
        glassNote.tint = .frosted(.orange)
        let glassRecord = NoteCloudRecord.makeRecord(for: .note(glassNote), systemFields: nil)
        check("dark glass round-trips with its original tint", NoteSyncItem.note(glassNote), NoteCloudRecord.item(from: glassRecord))
        check("dark glass without a tint round-trips", NoteTint.frosted(nil), NoteTint(rawValue: NoteTint.frosted(nil).rawValue))
        check("reject nested glass tints", nil, NoteTint(rawValue: "frosted:frosted:red"))
        let customData = try? JSONEncoder().encode(customNote)
        check("custom tint round-trips through archive", customNote.tint,
              customData.flatMap { try? JSONDecoder().decode(SpotterNote.self, from: $0) }?.tint)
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
        check("history previews fractional drags", 1.5, HistoryScrub.position(start: 1, translation: 7, count: 5))
        check("reversing a partial drag is continuous", 1.25, HistoryScrub.position(start: 1.5, translation: -3.5, count: 5))
        check("history ignores sub-tick jitter", 2, HistoryScrub.index(start: 2, translation: 4, count: 7))
        check("dragging down previews older versions", 4, HistoryScrub.index(start: 2, translation: 28, count: 7))
        check("dragging up stops at newest", 0, HistoryScrub.index(start: 2, translation: -100, count: 7))
        check("dragging down stops at oldest", 6, HistoryScrub.index(start: 2, translation: 100, count: 7))
        check("single version stays selected", 0, HistoryScrub.index(start: 0, translation: 28, count: 1))

        typealias SwipeEvent = (phase: NoteSwipePhase, x: Double, y: Double)
        func swipe(_ events: [SwipeEvent], inverted: Bool = true, interval: Double = 0.016,
                   tracker: NoteSwipeTracker = NoteSwipeTracker())
            -> (fired: [NoteNavigationDirection], consumed: [Bool], tracker: NoteSwipeTracker) {
            var tracker = tracker
            let outcomes = events.enumerated().map { index, event in
                tracker.handle(phase: event.phase, deltaX: event.x, deltaY: event.y, isDirectionInverted: inverted,
                               time: Double(index) * interval, width: 500)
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
        check("crossing the threshold previews without committing", [NoteNavigationDirection](),
            swipe([(.began, -4, 0), (.changed, -(NoteSwipeTracker.fireDistance - 4), 0)]).fired)
        check("a nudge short of the threshold changes nothing", [NoteNavigationDirection](),
            swipe([(.began, -4, 0), (.changed, -(NoteSwipeTracker.fireDistance - 5), 0), (.ended, 0, 0)]).fired)
        check("a swipe that returns to where it began changes nothing", [NoteNavigationDirection](),
            swipe([(.began, -5, 0), (.changed, -25, 0), (.changed, 25, 0), (.changed, -8, 0), (.ended, 0, 0)]).fired)
        let held = swipe([(.began, -5, 0), (.changed, -180, 0)])
        check("drag tracks net travel", -185, held.tracker.horizontalTravel)
        check("a long drag waits for release", [NoteNavigationDirection](), held.fired)
        check("cancel discards the preview", [NoteNavigationDirection](),
            swipe([(.cancelled, 0, 0)], tracker: held.tracker).fired)
        check("slow release below 20 percent returns to the original", [NoteNavigationDirection](),
            swipe([(.began, -5, 0), (.changed, -94, 0), (.ended, 0, 0)], interval: 0.4).fired)
        check("slow release at 20 percent changes pages", [NoteNavigationDirection.next],
            swipe([(.began, -5, 0), (.changed, -95, 0), (.ended, 0, 0)], interval: 0.4).fired)
        check("fast reversal cancels despite distance", [NoteNavigationDirection](),
            swipe([(.began, -5, 0), (.changed, -210, 0), (.changed, 24, 0), (.ended, 0, 0)]).fired)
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
        check("a tapered flick survives a stationary sample", [NoteNavigationDirection.next],
            swipe([(.began, 0, 0), (.changed, -12, 0), (.changed, -19, 0), (.changed, -18, 0),
                   (.changed, -3, 0), (.changed, 0, 0), (.ended, 0, 0)]).fired)
        check("diagonal scrolling stays vertical", [NoteNavigationDirection](),
            swipe([(.began, -4, -3), (.changed, -5, -9), (.changed, -120, 0), (.ended, 0, 0)]).fired)
        check("a slight diagonal start can settle horizontally", [NoteNavigationDirection.next],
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
