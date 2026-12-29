import Combine
import UIKit

/// The iOS app's single owner, as `Workspace` is on the Mac: it holds the shared Note store and iCloud sync manager and drives them through the app's lifecycle.
@MainActor
final class NotesModel: ObservableObject {
    enum Setup: String { case local, cloud }
    private static let setupKey = "onboarding.setup"
    @Published private(set) var setup: Setup
    let store: NoteStore
    let sync: NoteCloudSyncManager

    /// How sync wording names this device, where the Mac says "this Mac".
    static var device: String {
        UIDevice.current.userInterfaceIdiom == .pad ? "this iPad" : "this iPhone"
    }

    private var activation = 0
    private var backgroundTask = UIBackgroundTaskIdentifier.invalid

    init() {
        let store = NoteStore()
        self.store = store
        // The inline welcome has no sync prompt. Keep sync opt-in for new installs.
        setup = UserDefaults.standard.string(forKey: Self.setupKey).flatMap(Setup.init)
            ?? (store.isNewArchive || UserDefaults.standard.string(forKey: Self.setupKey) == "onboarding" ? .local : .cloud)
        sync = NoteCloudSyncManager(store: store, device: Self.device)
        UserDefaults.standard.set(setup.rawValue, forKey: Self.setupKey)
    }

    func finishSetup(syncEnabled: Bool) {
        setup = syncEnabled ? .cloud : .local
        UserDefaults.standard.set(setup.rawValue, forKey: Self.setupKey)
        if syncEnabled { activate() }
    }

    /// Starts sync once and fetches whatever changed while the app was in the background.
    func activate() {
        activation += 1
        endBackgroundTask()
        guard setup == .cloud else { return }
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
            store.checkpointEdits()
            await store.flush()
            await sync.sendPendingChanges(timeout: .seconds(20))
            finishSuspending(suspended)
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
