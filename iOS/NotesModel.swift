import Combine
import UIKit

/// The iOS app's single owner, as `Workspace` is on the Mac: it holds the shared Note store and iCloud sync manager and drives them through the app's lifecycle.
@MainActor
final class NotesModel: ObservableObject {
    let store: NoteStore
    let sync: NoteCloudSyncManager

    /// How sync wording names this device, where the Mac says "this Mac".
    static var device: String {
        UIDevice.current.userInterfaceIdiom == .pad ? "this iPad" : "this iPhone"
    }

    private var activation = 0
    private var backgroundTask = UIBackgroundTaskIdentifier.invalid

    init() {
        store = NoteStore()
        sync = NoteCloudSyncManager(store: store, device: Self.device)
        sweepEmptyNotes(keeping: nil)
    }

    /// Starts sync once and fetches whatever changed while the app was in the background.
    func activate() {
        activation += 1
        endBackgroundTask()
        sync.start()
        Task { await sync.syncNow() }
    }

    /// Saves the last edits and sends them to iCloud before iOS suspends the app.
    func suspend() {
        activation += 1
        let suspended = activation
        endBackgroundTask()
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Notes sync") { [weak self] in
            self?.finishSuspending(suspended)
        }
        Task {
            await store.flush()
            await sync.sendPendingChanges(timeout: .seconds(20))
            finishSuspending(suspended)
        }
    }

    /// The store selects what it creates, which is what puts a new Note on screen.
    func createNote() {
        store.createNote()
        store.requestTitleFocus()
    }

    /// The store edits its selected Note, so the Note on screen is selected before its text is written.
    func update(_ content: String, for id: UUID) {
        if store.selectedID != id { store.selectedID = id }
        store.updateSelectedContent(content)
    }

    /// Whitespace-only Notes are removed as normal deletions once nothing is showing them, as closing the Notes window does on the Mac.
    func sweepEmptyNotes(keeping open: UUID?) {
        for note in store.notes where note.id != open && note.isEmptyDraft {
            store.delete(note)
        }
    }

    private func finishSuspending(_ suspended: Int) {
        guard suspended == activation else { return }
        endBackgroundTask()
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}
