import Foundation

@MainActor
final class CaptureStore {
    static let shared = CaptureStore()

    private(set) var records: [CaptureRecord] = []
    private let fileManager = FileManager.default
    private let retention: TimeInterval = 24 * 60 * 60

    private init() {
        ensureDirectories()
        load()
        removeExpired()
    }

    func addManual(urls: [URL]) {
        for url in urls {
            addRecord(path: url.path, source: .manual, downloadId: nil, finalUrl: nil, mime: nil)
        }
    }

    func addNativeMessage(_ message: NativeCaptureMessage) {
        // Wait briefly for the download to finish flushing (size/mtime settle)
        // before adding the tile, so the icon and drag reflect the real file.
        // We add the record either way -- if it never stabilizes the tile will
        // render its missing/exists state -- but the wait avoids a flash of a
        // half-written file in the common case.
        Task {
            _ = await waitForStableFile(at: message.path)
            await MainActor.run {
                self.addRecord(
                    path: message.path,
                    source: .chrome,
                    downloadId: message.downloadId,
                    finalUrl: message.finalUrl,
                    mime: message.mime
                )
            }
        }
    }

    func remove(recordID: UUID, deleteFile: Bool) {
        guard let index = records.firstIndex(where: { $0.id == recordID }) else { return }
        let record = records.remove(at: index)
        if deleteFile, fileManager.fileExists(atPath: record.path) {
            // Trash, not hard-delete, so it stays recoverable.
            try? fileManager.trashItem(at: URL(fileURLWithPath: record.path), resultingItemURL: nil)
        }
        saveAndNotify()
    }

    func clearMissing() {
        records.removeAll { !$0.exists }
        saveAndNotify()
    }

    func removeFromTray(recordID: UUID) {
        records.removeAll { $0.id == recordID }
        saveAndNotify()
    }

    func removeExpired() {
        let cutoff = Date().addingTimeInterval(-retention)
        var survivors: [CaptureRecord] = []

        for record in records {
            if record.capturedAt <= cutoff {
                // Chrome captures are storage clutter we promised to clean up,
                // but these are the user's REAL files in ~/Downloads -- so move
                // them to the Trash (recoverable) rather than hard-deleting.
                // Manual adds only leave the tray; we never touch their file.
                if record.source == .chrome, fileManager.fileExists(atPath: record.path) {
                    try? fileManager.trashItem(at: URL(fileURLWithPath: record.path), resultingItemURL: nil)
                }
            } else {
                survivors.append(record)
            }
        }

        if survivors != records {
            records = survivors
            saveAndNotify()
        }
    }

    private func addRecord(path: String, source: CaptureSource, downloadId: Int?, finalUrl: String?, mime: String?) {
        if let existing = records.firstIndex(where: { $0.path == path }) {
            records[existing].capturedAt = Date()
            records[existing].source = source
            records[existing].downloadId = downloadId
            records[existing].finalUrl = finalUrl
            records[existing].mime = mime
        } else {
            records.insert(
                CaptureRecord(
                    id: UUID(),
                    path: path,
                    capturedAt: Date(),
                    source: source,
                    downloadId: downloadId,
                    finalUrl: finalUrl,
                    mime: mime
                ),
                at: 0
            )
            // Signal a genuinely new arrival so the menu-bar icon can pulse.
            NotificationCenter.default.post(name: .didCaptureNew, object: nil)
        }
        saveAndNotify()
    }

    private func ensureDirectories() {
        try? fileManager.createDirectory(at: TransitPaths.appSupportDirectory, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: TransitPaths.inboxDirectory, withIntermediateDirectories: true)
    }

    private func load() {
        guard let data = try? Data(contentsOf: TransitPaths.capturesFile) else {
            records = []
            return
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        records = (try? decoder.decode([CaptureRecord].self, from: data)) ?? []
    }

    private func saveAndNotify() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(records) {
            try? data.write(to: TransitPaths.capturesFile, options: .atomic)
        }
        NotificationCenter.default.post(name: .recordsChanged, object: nil)
    }
}

private func waitForStableFile(at path: String) async -> Bool {
    let fileManager = FileManager.default
    var lastSignature: String?

    for _ in 0..<8 {
        guard let attrs = try? fileManager.attributesOfItem(atPath: path),
              let size = attrs[.size] as? NSNumber,
              let modified = attrs[.modificationDate] as? Date else {
            try? await Task.sleep(nanoseconds: 125_000_000)
            continue
        }

        let signature = "\(size.int64Value)-\(modified.timeIntervalSince1970)"
        if signature == lastSignature {
            return true
        }
        lastSignature = signature
        try? await Task.sleep(nanoseconds: 125_000_000)
    }

    return fileManager.fileExists(atPath: path)
}
