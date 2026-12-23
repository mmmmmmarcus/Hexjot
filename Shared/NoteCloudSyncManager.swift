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
        var notesToken: Data?
        /// Server system fields per Note id, so a save updates the record instead of conflicting with it.
        var systemFields: [String: Data] = [:]
        /// Digest of the version of each Note the server is known to hold.
        var serverDigests: [String: String] = [:]
        // A staged file can expire, or the disk can fill, after a fetch has advanced the change token.
        var missingAssets: Set<String>?
    }

    private let store: NoteStore
    private let device: String
    private let metadataURL: URL
    private var metadata: Metadata
    private var container: CKContainer?
    private var engine: CKSyncEngine?
    private var fetchingNotes = false
    private var generation = 0
    private var isRunning = false
    // CKSyncEngine can finish a send with per-record errors and no thrown error.
    private var failureCount: UInt = 0
    private var failuresBeforeSend: UInt = 0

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
        let before = failureCount
        do {
            try await engine.fetchChanges()
            if metadata.zoneCreated, let container {
                try await fetchNotes(container.privateCloudDatabase)
            }
            if let ids = metadata.missingAssets, let container {
                for key in ids {
                    guard let uuid = UUID(uuidString: key) else { continue }
                    let record = try await container.privateCloudDatabase.record(for: NoteCloudRecord.recordID(for: uuid))
                    receive([record])
                    saveMetadata()
                }
            }
            queueLocalChanges()
            try await engine.sendChanges()
            guard before == failureCount, metadata.missingAssets?.isEmpty != false,
                  engine.state.pendingRecordZoneChanges.isEmpty else { return }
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
        let changes = NoteSyncMerge.items(in: store.syncSnapshot).values.compactMap { item -> CKSyncEngine.PendingRecordZoneChange? in
            if metadata.missingAssets?.contains(item.id.uuidString) == true { return nil }
            return metadata.serverDigests[item.id.uuidString] == NoteCloudRecord.digest(item)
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
        for record in records where record.recordID.zoneID == NoteCloudRecord.zoneID {
            let item: NoteSyncItem
            do {
                guard let incomingItem = try NoteCloudRecord.download(record, images: store.images) else { continue }
                item = incomingItem
                metadata.missingAssets?.remove(record.recordID.recordName)
            } catch {
                metadata.missingAssets = (metadata.missingAssets ?? []).union([record.recordID.recordName])
                report(error)
                continue
            }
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

    // The engine can finish a fetch without querying Notes when no push arrived.
    // Keep a separate zone cursor for explicit foreground refreshes.
    private func fetchNotes(_ database: CKDatabase) async throws {
        guard !fetchingNotes else { return }
        fetchingNotes = true
        defer { fetchingNotes = false }
        let current = generation
        var token = metadata.notesToken.flatMap {
            try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: $0)
        }
        while isRunning && current == generation {
            do {
                let page = try await database.recordZoneChanges(
                    inZoneWith: NoteCloudRecord.zoneID, since: token)
                guard current == generation, isRunning else { throw CancellationError() }
                let records = try page.modificationResultsByID.values.map { try $0.get().record }
                if !records.isEmpty {
                    receive(records)
                    await store.flush()
                    guard case .saved = store.saveState else { throw CocoaError(.fileWriteUnknown) }
                }
                guard current == generation, isRunning else { throw CancellationError() }
                token = page.changeToken
                metadata.notesToken = try NSKeyedArchiver.archivedData(
                    withRootObject: page.changeToken, requiringSecureCoding: true)
                saveMetadata()
                if !page.moreComing { return }
            } catch let error as CKError where error.code == .changeTokenExpired && token != nil {
                token = nil
            }
        }
    }

    private func forgetServerState() {
        generation += 1
        metadata.notesToken = nil
        metadata.zoneCreated = false
        metadata.missingAssets = nil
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
        failureCount &+= 1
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
            .appendingPathComponent("cloudkit-state-production.json")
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
            for deletion in changes.deletions where deletion.recordID.zoneID == NoteCloudRecord.zoneID {
                metadata.missingAssets?.remove(deletion.recordID.recordName)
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
                    // The engine retries these itself. Keep the failure visible in the meantime.
                    report(failure.error)
                default:
                    report(failure.error)
                }
            }
            if !conflicts.isEmpty { receive(conflicts) }
            if !retry.isEmpty { syncEngine.state.add(pendingRecordZoneChanges: retry) }
            if sent.failedRecordSaves.isEmpty {
                if failuresBeforeSend == failureCount, metadata.missingAssets?.isEmpty != false {
                    errorMessage = nil
                }
                queueLocalChanges()
            }

        case .willSendChanges:
            failuresBeforeSend = failureCount
            isWorking = true

        case .willFetchChanges:
            isWorking = true

        case .didFetchChanges, .didSendChanges:
            isWorking = false
            if errorMessage == nil, metadata.missingAssets?.isEmpty != false,
               syncEngine.state.pendingRecordZoneChanges.isEmpty { lastSyncedAt = Date() }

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
            guard metadata.missingAssets?.contains(id.recordName) != true else { continue }
            do {
                records[id] = try NoteCloudRecord.upload(
                    item, systemFields: metadata.systemFields[id.recordName], images: store.images)
            } catch {
                report(error)
                continue
            }
        }
        let provided = records
        let ready = changes.filter {
            if case .saveRecord(let id) = $0 { return provided[id] != nil }
            return true
        }
        guard !ready.isEmpty else { return nil }
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: ready) { provided[$0] }
    }
}
