import CloudKit
import CryptoKit
import Foundation

/// How a Note or a deletion is stored in CloudKit. Each record is named by the Note's id, so a
/// deletion overwrites the Note it removes and the two can never both exist on the server.
///
/// Deleting a Note does not delete its record. The record keeps only `deletedAt`, so a device
/// that was offline learns of the deletion instead of uploading its copy again.
enum NoteCloudRecord {
    static let recordType = "Note"
    static let zoneID = CKRecordZone.ID(zoneName: "Notes", ownerName: CKCurrentUserDefaultName)

    private enum Field {
        static let images = "images"
        static let imageIDs = "imageIDs"
        static let content = "content"
        static let title = "title"
        static let emoji = "emoji"
        static let tint = "tint"
        static let createdAt = "createdAt"
        static let updatedAt = "updatedAt"
        static let contentUpdatedAt = "contentUpdatedAt"
        static let deletedAt = "deletedAt"
    }

    static func recordID(for id: UUID) -> CKRecord.ID {
        CKRecord.ID(recordName: id.uuidString, zoneID: zoneID)
    }

    /// Writes `item` into `record`, which may carry the server's system fields from an earlier save.
    static func populate(_ record: CKRecord, with item: NoteSyncItem) {
        switch item {
        case .note(let note):
            // The text and colour are encrypted with the user's iCloud keys, not just stored privately.
            record.encryptedValues[Field.title] = note.title
            record.encryptedValues[Field.emoji] = note.emoji
            record.encryptedValues[Field.content] = note.content
            record.encryptedValues[Field.tint] = note.tint?.rawValue
            record.encryptedValues[Field.imageIDs] = note.imageIDs.isEmpty ? nil : note.imageIDs.joined(separator: ",")
            if note.imageIDs.isEmpty { record[Field.images] = nil }
            record[Field.createdAt] = note.createdAt
            record[Field.updatedAt] = note.updatedAt
            record[Field.contentUpdatedAt] = note.contentUpdatedAt
            record[Field.deletedAt] = nil
        case .tombstone(let tombstone):
            record.encryptedValues[Field.title] = nil
            record.encryptedValues[Field.emoji] = nil
            record.encryptedValues[Field.content] = nil
            record.encryptedValues[Field.tint] = nil
            record.encryptedValues[Field.imageIDs] = nil
            record[Field.images] = nil
            record[Field.createdAt] = nil
            record[Field.updatedAt] = nil
            record[Field.contentUpdatedAt] = nil
            record[Field.deletedAt] = tombstone.deletedAt
        }
    }

    static func makeRecord(for item: NoteSyncItem, systemFields: Data?) -> CKRecord {
        let record = systemFields.flatMap(decodeSystemFields)
            ?? CKRecord(recordType: recordType, recordID: recordID(for: item.id))
        populate(record, with: item)
        return record
    }

    /// Keep the assets on the same record as their ordered manifest. CloudKit
    /// then resolves a conflict for a complete page, including its images.
    static func upload(_ item: NoteSyncItem, systemFields: Data?, images: NoteImages) throws -> CKRecord {
        try upload(item, into: makeRecord(for: item, systemFields: systemFields), images: images)
    }

    private static func upload(_ item: NoteSyncItem, into record: CKRecord, images: NoteImages) throws -> CKRecord {
        if case .note(let note) = item, !note.imageIDs.isEmpty {
            record[Field.images] = try note.imageIDs.map { id -> CKAsset in
                guard let url = images.file(id) else { throw NoteImages.Failure.unavailable }
                return CKAsset(fileURL: url)
            }
        }
        return record
    }

    static func download(_ record: CKRecord, images: NoteImages) throws -> NoteSyncItem? {
        try downloadAssets(item(from: record), from: record, images: images)
    }

    private static func downloadAssets(_ value: NoteSyncItem?, from record: CKRecord, images: NoteImages) throws -> NoteSyncItem? {
        guard case .note(let note) = value, !note.imageIDs.isEmpty else { return value }
        let assets = record[Field.images] as? [CKAsset]
        for (index, id) in note.imageIDs.enumerated() where images.file(id) == nil {
            guard let assets, assets.count == note.imageIDs.count, let url = assets[index].fileURL else {
                throw NoteImages.Failure.unavailable
            }
            _ = try images.save(file: url, expected: id)
        }
        return value
    }

    /// Returns nil for a record that is not one of ours, so it is ignored instead of guessed at.
    static func item(from record: CKRecord) -> NoteSyncItem? {
        guard record.recordType == recordType, let id = UUID(uuidString: record.recordID.recordName)
        else { return nil }
        return decode(record, id: id)
    }

    // Immutable versions reuse the deployed encrypted Note fields and assets.
    // Older clients ignore non-UUID record names. Whole seconds survive v3 JSON.
    struct VersionKey {
        let page: UUID
        let id: UUID
        let date: Date

        init?(_ name: String) {
            let parts = name.components(separatedBy: ".")
            guard parts.count == 4, parts[0] == "v1", let page = UUID(uuidString: parts[1]),
                  let id = UUID(uuidString: parts[2]), let seconds = Int64(parts[3]) else { return nil }
            self.page = page
            self.id = id
            date = Date(timeIntervalSince1970: Double(seconds))
        }
    }

    static func versionName(_ entry: NoteVersion) -> String {
        "v1.\(entry.note.id.uuidString).\(entry.id.uuidString).\(Int64(entry.date.timeIntervalSince1970))"
    }

    // A missing local copy can still be in transit. Only age authorizes deletion.
    static func versionChanges(history: [NoteVersion], known: Set<String>, cutoff: Date)
        -> [CKSyncEngine.PendingRecordZoneChange] {
        var changes: [CKSyncEngine.PendingRecordZoneChange] = []
        for entry in history where entry.date > cutoff {
            let name = versionName(entry)
            if !known.contains(name) {
                changes.append(.saveRecord(CKRecord.ID(recordName: name, zoneID: zoneID)))
            }
        }
        for name in known {
            guard let key = VersionKey(name), key.date <= cutoff else { continue }
            changes.append(.deleteRecord(CKRecord.ID(recordName: name, zoneID: zoneID)))
        }
        return changes
    }

    static func uploadVersion(_ entry: NoteVersion, images: NoteImages) throws -> CKRecord {
        let record = CKRecord(recordType: recordType, recordID: CKRecord.ID(recordName: versionName(entry), zoneID: zoneID))
        let item = NoteSyncItem.note(entry.note)
        populate(record, with: item)
        return try upload(item, into: record, images: images)
    }

    static func downloadVersion(_ record: CKRecord, images: NoteImages) throws -> NoteVersion? {
        guard record.recordType == recordType, let key = VersionKey(record.recordID.recordName),
              case .note(let note) = try downloadAssets(decode(record, id: key.page), from: record, images: images)
        else { return nil }
        return NoteVersion(id: key.id, note: note, date: key.date)
    }

    private static func decode(_ record: CKRecord, id: UUID) -> NoteSyncItem? {
        if let deletedAt = record[Field.deletedAt] as? Date {
            return .tombstone(NoteTombstone(id: id, deletedAt: deletedAt))
        }
        guard let content = record.encryptedValues[Field.content] as? String,
              let createdAt = record[Field.createdAt] as? Date
        else { return nil }
        let updatedAt = record[Field.updatedAt] as? Date ?? createdAt
        var emoji = record.encryptedValues[Field.emoji] as? String
        var body = content
        let title: String
        if let stored = record.encryptedValues[Field.title] as? String {
            title = stored
        } else {
            // Saved by a build that kept the title as the body's leading `# ` line.
            let split = NoteEngine.splitLegacyTitle(from: content)
            (emoji, title, body) = (split.emoji, split.title, split.body)
        }
        var note = SpotterNote(
            id: id, emoji: emoji, title: title, content: body, createdAt: createdAt, updatedAt: updatedAt,
            contentUpdatedAt: record[Field.contentUpdatedAt] as? Date ?? updatedAt,
            tint: (record.encryptedValues[Field.tint] as? String).flatMap(NoteTint.init(rawValue:)))
        if let manifest = record.encryptedValues[Field.imageIDs] as? String {
            note.imageIDs = manifest.components(separatedBy: ",")
        }
        return .note(note)
    }

    /// Identifies one version of a Note or deletion. CloudKit keeps dates to the millisecond, so
    /// dates are rounded first. Otherwise every Note downloaded from the server would look like
    /// an edit and be uploaded again.
    static func digest(_ item: NoteSyncItem) -> String {
        func ms(_ date: Date) -> Int64 { Int64((date.timeIntervalSince1970 * 1000).rounded(.down)) }
        let text: String
        switch item {
        case .note(let note):
            let images = note.imageIDs.isEmpty ? "" : "images|" + note.imageIDs.joined(separator: ",") + "|"
            text = images + "n|\(ms(note.createdAt))|\(ms(note.updatedAt))|\(ms(note.contentUpdatedAt))|"
                + "\(note.tint?.rawValue ?? "")|\(note.emoji ?? "")|\(note.title.count)|\(note.title)|\(note.content)"
        case .tombstone(let tombstone):
            text = "d|\(ms(tombstone.deletedAt))"
        }
        return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func encodeSystemFields(of record: CKRecord) -> Data {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: coder)
        coder.finishEncoding()
        return coder.encodedData
    }

    static func decodeSystemFields(_ data: Data) -> CKRecord? {
        guard let coder = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        coder.requiresSecureCoding = true
        defer { coder.finishDecoding() }
        return CKRecord(coder: coder)
    }
}
