import CloudKit
import Combine
import Foundation

/// Syncs every Note through the user's private CloudKit database with `CKSyncEngine`.
///
/// The engine handles scheduling, push notifications and retries. This manager tells it which
/// Notes changed and merges what comes back with `NoteSyncMerge`, the same rules folder sync used:
/// the newer edit wins, and a deletion always wins.
@MainActor
final class NoteCloudSyncManager: ObservableObject {
    static let containerIdentifier = "iCloud.com.marcusfei.hexjot"

    enum Account: Equatable {
        case checking
        case available
        case unavailable(String)
    }

    @Published private(set) var account: Account = .checking
    @Published private(set) var isWorking = false
    @Published private(set) var lastSyncedAt: Date?
    @Published private(set) var errorMessage: String?

    /// What the device knows about the server, kept between launches.
    private struct Metadata: Codable {
        /// `CKSyncEngine`'s own state, including the changes it has not sent yet.
        var engineState: CKSyncEngine.State.Serialization?
        var zoneCreated = false
        /// Server system fields per Note id, so a save updates the record instead of conflicting with it.
        var systemFields: [String: Data] = [:]
        /// Digest of the version of each Note the server is known to hold.
        var serverDigests: [String: String] = [:]
    }

    private let store: NoteStore
    private let device: String
    private let metadataURL: URL
    private var metadata: Metadata
    private var container: CKContainer?
    private var engine: CKSyncEngine?
    private var isRunning = false

    init(store: NoteStore, device: String = "this Mac", metadataURL: URL? = nil) {
        self.store = store
        self.device = device
        let url = metadataURL ?? Self.defaultMetadataURL()
        self.metadataURL = url
        metadata = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Metadata.self, from: $0) }
            ?? Metadata()
    }

    var statusText: String {
        switch account {
        case .checking: return "Checking iCloud…"
        case .unavailable(let reason): return reason
        case .available: break
        }
        if let errorMessage { return errorMessage }
        if isWorking { return "Syncing…" }
        if let lastSyncedAt {
            return "Synced with iCloud · " + lastSyncedAt.formatted(date: .omitted, time: .shortened)
        }
        return "Waiting for iCloud…"
    }

    var needsAttention: Bool {
        if case .unavailable = account { return true }
        return errorMessage != nil
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        store.onSyncSnapshotChanged = { [weak self] _ in self?.queueLocalChanges() }
        let container = CKContainer(identifier: Self.containerIdentifier)
        self.container = container
        Task { await refreshAccount() }
        if engine == nil { makeEngine() }
    }

    func stop() {
        isRunning = false
        store.onSyncSnapshotChanged = nil
    }

    /// Fetches and sends now instead of waiting for the engine's own schedule.
    func syncNow() async {
        guard isRunning, let engine else { return }
        await refreshAccount()
        guard account == .available else { return }
        do {
            try await engine.fetchChanges()
            try await engine.sendChanges()
            errorMessage = nil
            lastSyncedAt = Date()
        } catch {
            report(error)
        }
    }

    /// Sends pending changes, giving up after `timeout` so quitting or suspending never hangs.
    /// Anything not sent stays queued in the engine state and goes out on the next launch.
    func sendPendingChanges(timeout: Duration = .seconds(3)) async {
        guard isRunning, let engine, !engine.state.pendingRecordZoneChanges.isEmpty else { return }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { try? await engine.sendChanges() }
            group.addTask { try? await Task.sleep(for: timeout) }
            await group.next()
            group.cancelAll()
        }
    }

    // MARK: - Engine

    private func makeEngine() {
        let container = container ?? CKContainer(identifier: Self.containerIdentifier)
        let configuration = CKSyncEngine.Configuration(
            database: container.privateCloudDatabase,
            stateSerialization: metadata.engineState,
            delegate: self)
        let engine = CKSyncEngine(configuration)
        self.engine = engine
        if !metadata.zoneCreated {
            engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: NoteCloudRecord.zoneID))])
        }
        // Covers the first launch, which uploads every existing Note, and edits made while sync was off.
        queueLocalChanges()
    }

    /// Queues every Note and deletion whose local version differs from the one on the server.
    private func queueLocalChanges() {
        guard let engine else { return }
        let changes = NoteSyncMerge.items(in: store.syncSnapshot).values.compactMap { item in
            metadata.serverDigests[item.id.uuidString] == NoteCloudRecord.digest(item)
                ? nil : CKSyncEngine.PendingRecordZoneChange.saveRecord(NoteCloudRecord.recordID(for: item.id))
        }
        let pending = Set(engine.state.pendingRecordZoneChanges)
        let new = changes.filter { !pending.contains($0) }
        if !new.isEmpty { engine.state.add(pendingRecordZoneChanges: new) }
    }

    /// Merges records from the server into the store and remembers them as the server's version.
    /// A Note whose local version still wins is queued so the server catches up.
    private func receive(_ records: [CKRecord]) {
        var incoming: [NoteSyncItem] = []
        for record in records {
            guard let item = NoteCloudRecord.item(from: record) else { continue }
            metadata.systemFields[item.id.uuidString] = NoteCloudRecord.encodeSystemFields(of: record)
            metadata.serverDigests[item.id.uuidString] = NoteCloudRecord.digest(item)
            incoming.append(item)
        }
        guard !incoming.isEmpty else { return }
        let remote = NoteSyncMerge.snapshot(from: Dictionary(incoming.map { ($0.id, $0) }) { a, b in
            NoteSyncMerge.preferred(a, b)
        })
        let local = NoteSyncMerge.snapshot(from: NoteSyncMerge.items(in: store.syncSnapshot))
        if NoteSyncMerge.merging(local, with: remote) != local {
            store.applyRemoteSnapshot(remote)
        }
        queueLocalChanges()
    }

    private func forgetServerState() {
        metadata.zoneCreated = false
        metadata.systemFields = [:]
        metadata.serverDigests = [:]
    }

    private func saveMetadata() {
        do {
            let data = try JSONEncoder().encode(metadata)
            try FileManager.default.createDirectory(
                at: metadataURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: metadataURL, options: .atomic)
        } catch {
            AppLog.error("note-cloud-sync", "Couldn’t save sync state: " + error.localizedDescription)
        }
    }

    private func refreshAccount() async {
        guard let container else { return }
        do {
            switch try await container.accountStatus() {
            case .available: account = .available
            case .noAccount: account = .unavailable("Sign in to iCloud to sync · Notes stay on \(device)")
            case .restricted: account = .unavailable("iCloud is restricted on \(device) · Notes stay here")
            case .temporarilyUnavailable: account = .unavailable("iCloud is temporarily unavailable · Retrying")
            case .couldNotDetermine: account = .unavailable("Couldn’t reach iCloud · Notes stay on \(device)")
            @unknown default: account = .unavailable("iCloud is unavailable · Notes stay on \(device)")
            }
        } catch {
            account = .unavailable("Couldn’t reach iCloud · " + error.localizedDescription)
        }
    }

    private func report(_ error: Error) {
        if let ck = error as? CKError {
            switch ck.code {
            case .networkUnavailable, .networkFailure:
                errorMessage = "Offline · Changes sync when \(device) reconnects"
                return
            case .notAuthenticated:
                Task { await refreshAccount() }
                return
            case .quotaExceeded:
                errorMessage = "iCloud storage is full · Changes stay on \(device)"
                return
            default: break
            }
        }
        errorMessage = "Couldn’t sync · " + error.localizedDescription
        AppLog.error("note-cloud-sync", error.localizedDescription)
    }

    private static func defaultMetadataURL() -> URL {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.marcusfei.hexjot"
        return FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(bundleID, isDirectory: true)
            .appendingPathComponent("Notes", isDirectory: true)
            .appendingPathComponent("cloudkit-state.json")
    }
}

extension NoteCloudSyncManager: CKSyncEngineDelegate {
    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        switch event {
        case .stateUpdate(let update):
            metadata.engineState = update.stateSerialization

        case .accountChange(let change):
            switch change.changeType {
            case .signIn, .switchAccounts:
                // Notes on this device are kept and uploaded to the account now signed in.
                forgetServerState()
                syncEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: NoteCloudRecord.zoneID))])
                queueLocalChanges()
            case .signOut:
                forgetServerState()
            @unknown default: break
            }
            await refreshAccount()

        case .fetchedDatabaseChanges(let changes):
            // The zone was deleted, for example by resetting iCloud data. Upload everything again.
            if changes.deletions.contains(where: { $0.zoneID == NoteCloudRecord.zoneID }) {
                forgetServerState()
                syncEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: NoteCloudRecord.zoneID))])
                queueLocalChanges()
            }

        case .fetchedRecordZoneChanges(let changes):
            receive(changes.modifications.map(\.record))
            // Hexjot never deletes records, so a deleted one was removed outside the app.
            // Forget it, and the local Note or deletion is uploaded again.
            for deletion in changes.deletions {
                metadata.systemFields.removeValue(forKey: deletion.recordID.recordName)
                metadata.serverDigests.removeValue(forKey: deletion.recordID.recordName)
            }
            if !changes.deletions.isEmpty { queueLocalChanges() }

        case .sentDatabaseChanges(let sent):
            if sent.savedZones.contains(where: { $0.zoneID == NoteCloudRecord.zoneID }) {
                metadata.zoneCreated = true
            }
            for failure in sent.failedZoneSaves { report(failure.error) }

        case .sentRecordZoneChanges(let sent):
            for record in sent.savedRecords {
                guard let item = NoteCloudRecord.item(from: record) else { continue }
                metadata.systemFields[item.id.uuidString] = NoteCloudRecord.encodeSystemFields(of: record)
                metadata.serverDigests[item.id.uuidString] = NoteCloudRecord.digest(item)
            }
            var retry: [CKSyncEngine.PendingRecordZoneChange] = []
            var conflicts: [CKRecord] = []
            for failure in sent.failedRecordSaves {
                let id = failure.record.recordID
                switch failure.error.code {
                case .serverRecordChanged:
                    // Another device saved first. Merge its version; ours is queued again only if it wins.
                    if let server = failure.error.serverRecord { conflicts.append(server) }
                case .zoneNotFound:
                    metadata.zoneCreated = false
                    syncEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: NoteCloudRecord.zoneID))])
                    retry.append(.saveRecord(id))
                case .unknownItem:
                    metadata.systemFields.removeValue(forKey: id.recordName)
                    retry.append(.saveRecord(id))
                case .networkFailure, .networkUnavailable, .zoneBusy, .serviceUnavailable,
                     .notAuthenticated, .operationCancelled, .requestRateLimited:
                    // The engine retries these itself.
                    break
                default:
                    report(failure.error)
                }
            }
            if !conflicts.isEmpty { receive(conflicts) }
            if !retry.isEmpty { syncEngine.state.add(pendingRecordZoneChanges: retry) }
            if sent.failedRecordSaves.isEmpty { errorMessage = nil }

        case .willFetchChanges, .willSendChanges:
            isWorking = true

        case .didFetchChanges, .didSendChanges:
            isWorking = false
            if errorMessage == nil { lastSyncedAt = Date() }

        default:
            break
        }
        saveMetadata()
    }

    func nextRecordZoneChangeBatch(
        _ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine
    ) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let changes = syncEngine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }
        guard !changes.isEmpty else { return nil }
        let items = NoteSyncMerge.items(in: store.syncSnapshot)
        var records: [CKRecord.ID: CKRecord] = [:]
        for change in changes {
            guard case .saveRecord(let id) = change, let uuid = UUID(uuidString: id.recordName),
                  let item = items[uuid] else { continue }
            records[id] = NoteCloudRecord.makeRecord(
                for: item, systemFields: metadata.systemFields[id.recordName])
        }
        // A change with no record (a Note that no longer exists locally) is dropped by the engine.
        let provided = records
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: changes) { provided[$0] }
    }
}
