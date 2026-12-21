import AppKit

@main
struct Migration {
    struct Archive: Decodable {
        let version: Int
        let notes: [SpotterNote]
        let tombstones: [NoteTombstone]?
    }

    @MainActor
    static func main() throws {
        let fm = FileManager.default
        let old = "com.spotter.app1"
        let new = "com.marcusfei.jotter"
        let root = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
        let source = root.appending(path: old + "/Notes/notes.json")
        let target = root.appending(path: new + "/Notes/notes.json")
        let bytes = try Data(contentsOf: source)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let archive = try decoder.decode(Archive.self, from: bytes)
        let deleted = archive.tombstones ?? []
        guard archive.version == 2, !archive.notes.isEmpty,
              Set(archive.notes.map(\.id)).count == archive.notes.count,
              Set(deleted.map(\.id)).count == deleted.count else { throw CocoaError(.fileReadCorruptFile) }
        let apply = CommandLine.arguments.contains("--apply")
        let defaults = UserDefaults.standard
        var prefs = [String: Any]()
        let original = defaults.persistentDomain(forName: old) ?? [:]
        for key in ["note.selected-id", "note.window-transparency", "note.background-style",
                    "note.folder-sync.path", "note.folder-sync.adoption-pending"] {
            prefs[key] = original[key]
        }
        prefs["NSWindow Frame JotterNotes"] = original["NSWindow Frame " + old + ".note-window"]
        for action in ["open", "new"] {
            if let text = original["KeyboardShortcuts_plugin.note." + action] as? String,
               let key = try? decoder.decode([String: Int].self, from: Data(text.utf8)) {
                prefs["shortcut." + action] = key
            }
        }
        let staging = fm.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? fm.removeItem(at: staging) }
        func verify(_ url: URL) throws {
            let snapshot = NoteStore(fileURL: url, defaults: defaults).syncSnapshot
            guard try Data(contentsOf: url) == bytes,
                  snapshot.notesByID == Dictionary(uniqueKeysWithValues: archive.notes.map { ($0.id, $0) }),
                  snapshot.tombstonesByID == Dictionary(uniqueKeysWithValues: deleted.map { ($0.id, $0) })
            else { throw CocoaError(.fileReadCorruptFile) }
        }
        try bytes.write(to: staging, options: .withoutOverwriting)
        try verify(staging)
        if apply {
            guard [old, new].allSatisfy({ NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }),
                  try Data(contentsOf: source) == bytes else { throw CocoaError(.fileLocking) }
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try bytes.write(to: target, options: .withoutOverwriting)
            try verify(target)
            defaults.setPersistentDomain((defaults.persistentDomain(forName: new) ?? [:]).merging(prefs) { existing, _ in existing }, forName: new)
            defaults.synchronize()
        }
        print(apply ? "Migrated" : "Dry run", archive.notes.count, "notes,", deleted.count, "tombstones verified")
    }
}
