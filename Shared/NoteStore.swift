import Combine
import Foundation

enum NoteSaveState: Equatable {
    case saved
    case saving
    case failed(String)
}

extension SpotterNote {
    func sameContents(as other: SpotterNote) -> Bool {
        title == other.title && content == other.content && imageIDs == other.imageIDs
    }
}

// Same Codable shape as legacy cleared pages, so existing copies join the timeline.
struct NoteVersion: Codable, Identifiable, Equatable, Sendable {
    static let retention: TimeInterval = 60 * 86400
    let id: UUID
    let note: SpotterNote
    let date: Date
}

private struct NoteArchive: Codable, Sendable {
    let version: Int
    var notes: [SpotterNote]
    var tombstones: [NoteTombstone]?
    var untouchedPages: Set<UUID>?
    // Keep the old archive key: nil uses legacy tips, false already dismissed the welcome.
    var welcomePending: Bool?
    var history: [NoteVersion]?
    // Keep v3 ISO dates readable by older clients. Their second-level precision
    // alone would roll an offline edit back behind an earlier CloudKit change.
    var timestamps: [String: Timestamps]?

    struct Timestamps: Codable, Sendable {
        let created, edited, content: TimeInterval
        init(_ note: SpotterNote) {
            created = note.createdAt.timeIntervalSinceReferenceDate
            edited = note.updatedAt.timeIntervalSinceReferenceDate
            content = note.contentUpdatedAt.timeIntervalSinceReferenceDate
        }
    }
}

/// Untouched pages have the same IDs on every device. Keep them local until
/// edited so they never compete with user content fetched from iCloud.
private struct NotePages {
    static let markers = ["⛷️", "☕️", "🌲", "🎧", "📚", "✈️"]
    static let legacyMarkers = ["1️⃣", "2️⃣", "3️⃣", "4️⃣", "5️⃣", "6️⃣"]
    var visible: [SpotterNote] = []
    var overflow: [SpotterNote]
    var untouched: Set<UUID> = []

    static let welcome = (
        title: String(localized: "Welcome to Hexjot"),
        body: """
        **\(String(localized: "What’s Hexjot?"))**

        \(String(localized: "You have six notes. When they’re full, clear one you no longer need and start fresh."))

        **\(String(localized: "Nice features"))**

        - \(String(localized: "Markdown style editing"))
        - \(String(localized: "Sync with iCloud"))
        - \(String(localized: "iOS and iPadOS"))
        """
    )

    init(notes: [SpotterNote], deleted: Set<UUID>, now: Date, welcomePending: Bool?) {
        let useLegacyDefaults = welcomePending == nil
        // Older builds could delete a page. Keep its tombstone and use the same
        // successor on every device, without bringing back cleared instructions.
        let ids = Self.markers.indices.map { index in
            var generation = 0
            while true {
                let suffix = String(format: "%012X", generation)
                let id = UUID(uuidString: "D9036A28-638B-4EF8-901\(index)-\(suffix)")!
                if !deleted.contains(id) { return (id, generation) }
                generation += 1
            }
        }
        let byID = Dictionary(notes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // Legacy notes retain their IDs and customizations. Creation time is
        // immutable, unlike edit time. Keep any excess records in the archive.
        let fixedIDs = Set(ids.map { $0.0 })
        var legacy = byID.values.filter { !fixedIDs.contains($0.id) }.sorted {
            if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
            return $0.id.uuidString < $1.id.uuidString
        }
        for (index, (id, generation)) in ids.enumerated() {
            if let note = byID[id] ?? legacy.popLast() {
                visible.append(note)
            } else {
                let (title, body): (String, String)
                if generation == 0 && useLegacyDefaults {
                    (title, body) = Self.intro(at: index)
                } else if generation == 0 && index == 0 && welcomePending == true {
                    (title, body) = Self.welcome
                } else {
                    (title, body) = ("", "")
                }
                visible.append(SpotterNote(id: id, emoji: (useLegacyDefaults ? Self.legacyMarkers : Self.markers)[index], title: title,
                                           content: body, createdAt: now,
                                           tint: !useLegacyDefaults && index == 0 && generation == 0 ? .black : nil))
                untouched.insert(id)
            }
        }
        overflow = legacy
    }

    private static func intro(at index: Int) -> (String, String) {
        let chinese = Locale.preferredLanguages.first?.hasPrefix("zh") == true
        switch index {
        case 0:
            return chinese ? ("欢迎使用 Hexjot", """
                六页笔记，随手记下眼前的事。

                点上方的数字，或左右轻扫，就能换页。每一页都留在原位，写完也不会打乱顺序。

                试试在 3️⃣ 写下今天最想做的一件事。前两页也可以随时改写。
                """) : ("Welcome to Hexjot", """
                Six pages for whatever’s on your mind.

                Pick a number above or swipe sideways to turn the page. Each note stays right where you left it.

                Try writing one thing you want to do today on 3️⃣. You can write over these first two pages, too.
                """)
        case 1:
            return chinese ? ("高级技巧", """
                输入 [] 再按空格，就能开始写清单。点方框试试：

                - [ ] 给这页换个 emoji
                - [ ] 在右上角的菜单里选个颜色

                在下一行末尾输入等号，算算每人该付多少。

                (48 + 36) / 3
                """) : ("Advanced tips", """
                Type [] followed by a space to start a checklist. Try checking these off.

                - [ ] Change this page’s emoji
                - [ ] Pick a color from the top-right menu

                Type = at the end of the next line to split a bill three ways.

                (48 + 36) / 3
                """)
        default:
            return ("", "")
        }
    }
}

private actor NoteWriter {
    let fileURL: URL

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    func save(_ archive: NoteArchive) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        var snapshot = archive
        snapshot.timestamps = Dictionary(uniqueKeysWithValues: archive.notes.map {
            ($0.id.uuidString, NoteArchive.Timestamps($0))
        })
        let data = try encoder.encode(snapshot)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
    }
}

@MainActor
final class NoteStore: ObservableObject {
    let images: NoteImages
    let positions: NotePositions
    let isNewArchive: Bool
    private let welcomePending: Bool?

    var welcomeNote: SpotterNote? {
        notes.first { $0.title == NotePages.welcome.title && $0.content == NotePages.welcome.body }
    }

    @discardableResult
    func replayWelcome() -> Bool {
        if let welcomeNote {
            select(welcomeNote)
            return true
        }
        // Restoring the example is a normal edit. Never replace text or attachments.
        guard let blank = notes.first(where: { !$0.canClear }) else { return false }
        select(blank)
        setBackgroundStyle(.plain)
        edit(blank.id, immediately: true) {
            $0.title = NotePages.welcome.title
            $0.content = NotePages.welcome.body
            $0.tint = .black
        }
        return true
    }

    private(set) var historyRevision: UInt = 0
    @Published private(set) var history: [NoteVersion] {
        didSet { historyRevision &+= 1 }
    }
    #if os(iOS)
    @Published private(set) var findRequest = 0
    func findInPage() { findRequest &+= 1 }
    #endif

    @Published var imageError: String?
    private(set) var attachmentGeneration: [UUID: UInt] = [:]
    @Published private(set) var notes: [SpotterNote]
    @Published private(set) var editorFocusRequest = 0
    @Published private(set) var saveState: NoteSaveState = .saved
    private let initialAppearance: NoteAppearance
    @Published private var appearances: [String: NoteAppearance]
    private var appearance: NoteAppearance {
        selectedID.map(appearance(for:)) ?? initialAppearance
    }

    func appearance(for id: UUID) -> NoteAppearance {
        return appearances[id.uuidString] ?? initialAppearance
    }
    func surface(for note: SpotterNote) -> (appearance: NoteAppearance, tint: NoteTint?) {
        var style = appearance(for: note.id)
        if note.tint?.isFrosted == true {
            style.background = .frosted
            return (style, .black)
        }
        return (style, style.background == .plain ? note.tint : nil)
    }

    var windowTransparency: Double { NoteAppearance.clamped(appearance.transparency) }
    var tintStrength: Double { appearance.glassStrength }
    var backgroundStyle: NoteBackgroundStyle { selectedNote?.tint?.isFrosted == true ? .frosted : appearance.background }
    var linedPaperColor: LinedPaperColor { appearance.linedPaperColor ?? .white }
    var preferredPaper: NoteBackgroundStyle { appearance.paper.isPaper ? appearance.paper : .linedPaper }
    @Published private(set) var selectedID: UUID? {
        didSet {
            if let selectedID {
                defaults.set(selectedID.uuidString, forKey: selectedKey)
            } else {
                defaults.removeObject(forKey: selectedKey)
            }
        }
    }

    private let defaults: UserDefaults
    private let selectedKey = "note.selected-id"
    private static let appearancesKey = "note.page-appearances"
    private static let windowTransparencyKey = "note.window-transparency"
    private static let backgroundStyleKey = "note.background-style"
    private let writer: NoteWriter
    private let now: () -> Date
    private var saveTask: Task<Void, Never>?
    private var sessionStart: [UUID: Date] = [:]
    private var idleTasks: [UUID: Task<Void, Never>] = [:]
    private var revision: UInt = 0
    private var overflow: [SpotterNote]
    private var untouchedPages: Set<UUID>
    private var tombstones: [UUID: NoteTombstone]
    var onTitlesChanged: (() -> Void)?
    private var indexedTitles: [UUID: String] = [:]
    var onSyncSnapshotChanged: ((NoteSyncSnapshot) -> Void)?

    init(
        fileURL: URL? = nil, defaults: UserDefaults = .standard,
        now: @escaping () -> Date = Date.init
    ) {
        let resolvedURL = fileURL ?? Self.defaultFileURL()
        isNewArchive = !FileManager.default.fileExists(atPath: resolvedURL.path)
        images = NoteImages(directory: resolvedURL.deletingPathExtension().appendingPathExtension("images"))
        positions = NotePositions(defaults: defaults)
        self.defaults = defaults
        self.writer = NoteWriter(fileURL: resolvedURL)
        self.now = now
        // Use the old device-wide choices until a page gets its own settings.
        let background = defaults.string(forKey: Self.backgroundStyleKey)
            .flatMap(NoteBackgroundStyle.init(rawValue:)) ?? .plain
        let transparency = defaults.object(forKey: Self.windowTransparencyKey) == nil
            ? 0.42 : defaults.double(forKey: Self.windowTransparencyKey)
        initialAppearance = NoteAppearance(background: background,
            transparency: NoteAppearance.clamped(transparency), paper: background.isPaper ? background : .linedPaper)
        appearances = defaults.dictionary(forKey: Self.appearancesKey)?.compactMapValues {
            guard let data = $0 as? Data else { return nil }
            return try? JSONDecoder().decode(NoteAppearance.self, from: data)
        } ?? [:]
        let archive = Self.load(from: resolvedURL)
        let pending = isNewArchive ? true : archive.welcomePending
        welcomePending = pending
        let cutoff = now().addingTimeInterval(-NoteVersion.retention)
        let retained = (archive.history ?? []).filter { $0.date > cutoff }
        history = retained
        if archive.history != nil {
            images.prune(keeping: Set((archive.notes + retained.map(\.note)).flatMap(\.imageIDs)), before: cutoff)
        }
        tombstones = Dictionary(
            uniqueKeysWithValues: (archive.tombstones ?? []).map { ($0.id, $0) })
        let pages = NotePages(
            notes: archive.notes.filter { archive.untouchedPages?.contains($0.id) != true },
            deleted: Set(tombstones.keys), now: now(), welcomePending: pending)
        notes = pages.visible
        overflow = pages.overflow
        untouchedPages = pages.untouched
        let persistedID = defaults.string(forKey: selectedKey).flatMap(UUID.init(uuidString:))
        selectedID = notes.contains(where: { $0.id == persistedID }) ? persistedID : notes[0].id
        if history.count != (archive.history?.count ?? 0) || archive.version < 3 || isNewArchive {
            scheduleSave(immediately: true)
        }
    }

    var selectedNote: SpotterNote? {
        guard let selectedID else { return nil }
        return notes.first { $0.id == selectedID }
    }

    func requestEditorFocus() {
        editorFocusRequest &+= 1
    }

    func select(_ note: SpotterNote) {
        guard notes.contains(where: { $0.id == note.id }) else { return }
        selectedID = note.id
    }

    private func edit(_ id: UUID, immediately: Bool = false, _ change: (inout SpotterNote) -> Void) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        var note = notes[index]
        change(&note)
        guard note != notes[index] else { return }
        let date = now()
        if !note.sameContents(as: notes[index]) {
            trackEdit(previous: notes[index], next: note, date: date)
            note.contentUpdatedAt = date
        }
        note.updatedAt = date
        untouchedPages.remove(id)
        notes[index] = note
        scheduleSave(immediately: immediately)
        notifySyncSnapshotChanged()
    }

    func setTint(_ tint: NoteTint?, for id: UUID) {
        // The system color picker can emit many intermediate values during a drag.
        let continuous: Bool
        if case .custom = tint { continuous = true } else { continuous = false }
        edit(id, immediately: !continuous) { $0.tint = tint }
    }

    func setTitle(_ title: String, for id: UUID) {
        edit(id) { $0.title = NoteEngine.normalizedTitle(title) }
    }

    func setEmoji(_ emoji: String?, for id: UUID) {
        edit(id, immediately: true) { $0.emoji = emoji.flatMap { NoteEngine.isSingleEmoji($0) ? $0 : nil } }
    }

    private func updateAppearance(_ update: (inout NoteAppearance) -> Void) {
        guard let id = selectedID?.uuidString else { return }
        var value = appearance
        update(&value)
        guard value != appearance, let data = try? JSONEncoder().encode(value) else { return }
        appearances[id] = value
        var saved = defaults.dictionary(forKey: Self.appearancesKey) ?? [:]
        saved[id] = data
        defaults.set(saved, forKey: Self.appearancesKey)
    }

    func setWindowTransparency(_ value: Double) {
        updateAppearance { $0.transparency = NoteAppearance.clamped(value) }
    }

    func setTintStrength(_ value: Double) {
        guard backgroundStyle == .plain, value.isFinite else { return }
        updateAppearance { $0.tintStrength = NoteAppearance.snappedStrength(value) }
    }

    func setLinedPaperColor(_ color: LinedPaperColor) {
        guard backgroundStyle == .linedPaper else { return }
        updateAppearance { $0.linedPaperColor = color }
    }

    func setBackgroundStyle(_ style: NoteBackgroundStyle) {
        guard let note = selectedNote else { return }
        if style == .frosted {
            if note.tint?.isFrosted != true { setTint(.frosted(note.tint), for: note.id) }
            return
        }
        if case .frosted(let original) = note.tint { setTint(original, for: note.id) }
        updateAppearance {
            $0.background = style
            if style.isPaper { $0.paper = style }
        }
    }

    @discardableResult
    func selectAdjacent(_ direction: NoteNavigationDirection) -> SpotterNote? {
        guard let note = adjacentNote(direction, wrapping: true) else { return nil }
        selectedID = note.id
        return note
    }

    func adjacentNote(_ direction: NoteNavigationDirection, wrapping: Bool = false) -> SpotterNote? {
        guard !notes.isEmpty else { return nil }
        let current = notes.firstIndex { $0.id == selectedID } ?? 0
        let offset = direction == .previous ? -1 : 1
        let next = current + offset
        guard wrapping || notes.indices.contains(next) else { return nil }
        return notes[(next + notes.count) % notes.count]
    }

    func updateSelectedContent(_ content: String) {
        guard let selectedID else { return }
        updateContent(content, for: selectedID)
    }

    func updateContent(_ content: String, for id: UUID) {
        edit(id) { $0.content = content }
    }

    func addImage(_ imageID: String, to id: UUID) throws {
        guard let note = notes.first(where: { $0.id == id }), images.file(imageID) != nil else {
            throw NoteImages.Failure.missingPage
        }
        guard !note.imageIDs.contains(imageID) else { return }
        edit(id, immediately: true) { $0.imageIDs.append(imageID) }
    }

    func removeImage(_ imageID: String, from id: UUID) {
        edit(id, immediately: true) { $0.imageIDs.removeAll { $0 == imageID } }
    }

    // Keep a baseline before a burst of typing, then checkpoint after a pause
    // or periodically during long edits. Image removals and clears never wait.
    private func trackEdit(previous: SpotterNote, next: SpotterNote, date: Date) {
        let id = previous.id
        if sessionStart[id].map({ date.timeIntervalSince($0) >= 300 }) ?? true
            || date.timeIntervalSince(previous.contentUpdatedAt) >= 30
            || previous.imageIDs != next.imageIDs || !next.canClear {
            remember(previous)
            sessionStart[id] = date
        }
        idleTasks.removeValue(forKey: id)?.cancel()
        guard next.canClear else { sessionStart[id] = nil; return }
        idleTasks[id] = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(30)) } catch { return }
            self?.checkpoint(id)
        }
    }

    func checkpoint(_ id: UUID) {
        idleTasks.removeValue(forKey: id)?.cancel()
        guard sessionStart.removeValue(forKey: id) != nil,
              let note = notes.first(where: { $0.id == id }), remember(note) else { return }
        scheduleSave(immediately: true)
        notifySyncSnapshotChanged()
    }

    func checkpointEdits() {
        for id in Array(sessionStart.keys) { checkpoint(id) }
    }

    @discardableResult
    private func remember(_ note: SpotterNote) -> Bool {
        guard note.canClear else { return false }
        let date = now()
        pruneHistory()
        if let last = history.first(where: { $0.note.id == note.id }),
           last.note.sameContents(as: note), date.timeIntervalSince(last.date) < 300 { return false }
        history.insert(NoteVersion(id: UUID(), note: note, date: date), at: 0)
        return true
    }

    var historyCutoff: Date { now().addingTimeInterval(-NoteVersion.retention) }

    func pruneHistory() {
        let cutoff = historyCutoff
        if let oldest = history.last, oldest.date <= cutoff {
            history.removeAll { $0.date <= cutoff }
            scheduleSave(immediately: true)
        }
    }

    func mergeHistory(_ versions: [NoteVersion]) {
        let cutoff = historyCutoff
        var known = Set(history.map(\.id))
        let additions = versions.filter { $0.date > cutoff && known.insert($0.id).inserted }
        guard !additions.isEmpty else { return }
        history = (history + additions).sorted { $0.date > $1.date }
        scheduleSave(immediately: true)
    }

    /// Preview the contents Revert would restore, using the page’s current appearance.
    func previewNote(for entry: NoteVersion) -> SpotterNote {
        guard let page = notes.first(where: { $0.id == entry.note.id }) else { return entry.note }
        var preview = entry.note
        preview.tint = page.tint
        preview.emoji = page.emoji
        return preview
    }

    func restore(_ entry: NoteVersion) {
        let id = entry.note.id
        guard entry.date > historyCutoff, history.contains(entry), let current = notes.first(where: { $0.id == id }) else { return }
        guard entry.note.imageIDs.allSatisfy({ images.file($0) != nil }) else {
            imageError = NoteImages.Failure.unavailable.localizedDescription
            return
        }
        guard !current.sameContents(as: entry.note) else { return }
        sessionStart[id] = nil // Always back up the current contents before restoring.
        attachmentGeneration[id, default: 0] &+= 1
        positions.reset(id)
        edit(id, immediately: true) {
            $0.title = entry.note.title
            $0.content = entry.note.content
            $0.imageIDs = entry.note.imageIDs
        }
    }

    /// Clearing is a normal edit. The page, its marker and its color stay in place.
    func clear(_ id: UUID) {
        guard let page = notes.first(where: { $0.id == id }), page.canClear else { return }
        attachmentGeneration[id, default: 0] &+= 1
        positions.reset(id)
        edit(id, immediately: true) {
            $0.title = ""
            $0.content = ""
            $0.imageIDs = []
        }
    }

    var syncSnapshot: NoteSyncSnapshot {
        NoteSyncSnapshot(
            notes: notes.filter { !untouchedPages.contains($0.id) } + overflow,
            tombstones: tombstones.values.sorted { $0.deletedAt > $1.deletedAt })
    }

    func applyRemoteSnapshot(_ remote: NoteSyncSnapshot) {
        let merged = NoteSyncMerge.merging(syncSnapshot, with: remote)
        let position = notes.firstIndex { $0.id == selectedID } ?? 0
        tombstones = merged.tombstonesByID
        let pages = NotePages(notes: merged.notes, deleted: Set(tombstones.keys), now: now(), welcomePending: welcomePending)
        for previous in notes where !untouchedPages.contains(previous.id) && previous.canClear {
            if let page = pages.visible.first(where: { $0.id == previous.id }),
               !page.sameContents(as: previous) {
                idleTasks.removeValue(forKey: previous.id)?.cancel()
                sessionStart[previous.id] = nil
                remember(previous)
                attachmentGeneration[previous.id, default: 0] &+= 1
                if !page.canClear { positions.reset(previous.id) }
            }
        }
        overflow = pages.overflow
        untouchedPages = pages.untouched
        notes = pages.visible
        if !notes.contains(where: { $0.id == selectedID }) { selectedID = notes[position].id }
        scheduleSave(immediately: true)
    }

    func flush() async {
        saveTask?.cancel()
        revision &+= 1
        let currentRevision = revision
        let archive = archiveSnapshot()
        saveState = .saving
        do {
            try await writer.save(archive)
            if revision == currentRevision { saveState = .saved }
        } catch {
            if revision == currentRevision { saveState = .failed(error.localizedDescription) }
        }
    }

    private func scheduleSave(immediately: Bool = false) {
        saveTask?.cancel()
        revision &+= 1
        let currentRevision = revision
        let archive = archiveSnapshot()
        let writer = writer
        saveState = .saving
        saveTask = Task { [weak self] in
            if !immediately {
                do { try await Task.sleep(for: .milliseconds(250)) }
                catch { return }
            }
            guard !Task.isCancelled else { return }
            do {
                try await writer.save(archive)
                guard let self, self.revision == currentRevision else { return }
                self.saveState = .saved
            } catch {
                guard let self, self.revision == currentRevision else { return }
                self.saveState = .failed(error.localizedDescription)
            }
        }
    }

    private func archiveSnapshot() -> NoteArchive {
        NoteArchive(
            version: 3, notes: notes + overflow,
            tombstones: tombstones.values.sorted { $0.deletedAt > $1.deletedAt },
            untouchedPages: untouchedPages, welcomePending: welcomePending, history: history)
    }

    private func notifySyncSnapshotChanged() {
        let titles = Dictionary(uniqueKeysWithValues: notes.map { ($0.id, $0.label) })
        if titles != indexedTitles {
            indexedTitles = titles
            onTitlesChanged?()
        }
        onSyncSnapshotChanged?(syncSnapshot)
    }

    private static func load(from fileURL: URL) -> NoteArchive {
        guard let data = try? Data(contentsOf: fileURL) else {
            return NoteArchive(version: 3, notes: [], tombstones: [])
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard var archive = try? decoder.decode(NoteArchive.self, from: data) else {
            return NoteArchive(version: 3, notes: [], tombstones: [])
        }
        if let timestamps = archive.timestamps {
            for index in archive.notes.indices {
                let note = archive.notes[index]
                guard let dates = timestamps[note.id.uuidString] else { continue }
                var exact = SpotterNote(id: note.id, emoji: note.emoji, title: note.title, content: note.content,
                    createdAt: Date(timeIntervalSinceReferenceDate: dates.created),
                    updatedAt: Date(timeIntervalSinceReferenceDate: dates.edited),
                    contentUpdatedAt: Date(timeIntervalSinceReferenceDate: dates.content), tint: note.tint)
                exact.imageIDs = note.imageIDs
                archive.notes[index] = exact
            }
        }
        // Version 3 stores titles separately. The first save rewrites the file, so the
        // version 2 original is copied aside once in case the split needs to be undone.
        if archive.version < 3 {
            let backup = fileURL.deletingLastPathComponent().appendingPathComponent("notes-v2-backup.json")
            if !FileManager.default.fileExists(atPath: backup.path) {
                try? data.write(to: backup, options: .atomic)
            }
        }
        return archive
    }

    private static func defaultFileURL() -> URL {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.marcusfei.hexjot"
        return FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(bundleID, isDirectory: true)
            .appendingPathComponent("Notes", isDirectory: true)
            .appendingPathComponent("notes.json")
    }
}

extension NoteStore {
    func versions(for page: UUID, matching query: String) -> [NoteVersion] {
        var previous = notes.first { $0.id == page }
        return history.filter { version in
            guard version.note.id == page else { return false }
            defer { previous = version.note }
            guard previous?.sameContents(as: version.note) != true else { return false }
            return query.isEmpty || version.note.title.localizedStandardContains(query)
                || version.note.content.localizedStandardContains(query)
        }
    }
}
