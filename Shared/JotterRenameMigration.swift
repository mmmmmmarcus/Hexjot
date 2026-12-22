import Foundation

/// Moves a Mac's notes and preferences from the app's former identity, Jotter
/// (`com.marcusfei.jotter`), to Hexjot (`com.marcusfei.hexjot`). It runs once, before the
/// store opens. The old files and preferences are copied and left in place, never removed.
///
/// The sync state is not copied. Hexjot syncs through a new iCloud container, so it starts
/// with no server state and uploads every Note and deletion to that container.
enum JotterRenameMigration {
    static let oldBundleID = "com.marcusfei.jotter"
    static let doneKey = "hexjot.migrated-from-jotter"

    /// Preferences that carry over unchanged, under the same key.
    static let carriedKeys = [
        "note.selected-id", "note.window-transparency", "note.background-style",
        "shortcut.open", "shortcut.new",
    ]
    static let oldFrameKey = "NSWindow Frame JotterNotes"
    static let newFrameKey = "NSWindow Frame HexjotNotes"

    /// Returns whether anything was copied.
    @discardableResult
    static func run(
        applicationSupport: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0],
        newBundleID: String = Bundle.main.bundleIdentifier ?? "com.marcusfei.hexjot",
        defaults: UserDefaults = .standard,
        oldPreferences: [String: Any]? = nil
    ) -> Bool {
        guard !defaults.bool(forKey: doneKey) else { return false }
        let fm = FileManager.default
        let oldNotes = applicationSupport.appendingPathComponent(oldBundleID + "/Notes", isDirectory: true)
        let newNotes = applicationSupport.appendingPathComponent(newBundleID + "/Notes", isDirectory: true)
        var copied = false
        // Only into an empty place: Notes Hexjot already holds are never replaced.
        if !fm.fileExists(atPath: newNotes.appendingPathComponent("notes.json").path),
           fm.fileExists(atPath: oldNotes.appendingPathComponent("notes.json").path) {
            do {
                try fm.createDirectory(at: newNotes, withIntermediateDirectories: true)
                for name in ["notes.json", "notes-v2-backup.json"] {
                    let source = oldNotes.appendingPathComponent(name)
                    guard fm.fileExists(atPath: source.path) else { continue }
                    try fm.copyItem(at: source, to: newNotes.appendingPathComponent(name))
                }
                copied = true
            } catch {
                // Not marked done, so the next launch tries again.
                AppLog.error("rename-migration", "Couldn’t copy Jotter’s notes: " + error.localizedDescription)
                return false
            }
        }
        let old = oldPreferences ?? defaults.persistentDomain(forName: oldBundleID) ?? [:]
        for key in carriedKeys where defaults.object(forKey: key) == nil {
            if let value = old[key] {
                defaults.set(value, forKey: key)
                copied = true
            }
        }
        if defaults.object(forKey: newFrameKey) == nil, let frame = old[oldFrameKey] {
            defaults.set(frame, forKey: newFrameKey)
        }
        defaults.set(true, forKey: doneKey)
        return copied
    }
}
