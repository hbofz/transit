import Foundation

enum CaptureSource: String, Codable {
    case chrome
    case manual
}

struct CaptureRecord: Codable, Equatable, Identifiable {
    let id: UUID
    var path: String
    var capturedAt: Date
    var source: CaptureSource
    var downloadId: Int?
    var finalUrl: String?
    var mime: String?

    var fileName: String {
        URL(fileURLWithPath: path).lastPathComponent
    }

    var exists: Bool {
        FileManager.default.fileExists(atPath: path)
    }
}

struct NativeCaptureMessage: Codable {
    var type: String
    var downloadId: Int?
    var path: String
    var finalUrl: String?
    var mime: String?
    var totalBytes: Int64?
    var endedAt: String?
}

enum TransitPaths {
    static let appSupportDirectory: URL = {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return root.appendingPathComponent("TransitDrop", isDirectory: true)
    }()

    static let inboxDirectory = appSupportDirectory.appendingPathComponent("inbox", isDirectory: true)
    static let capturesFile = appSupportDirectory.appendingPathComponent("captures.json")
}

extension Notification.Name {
    static let recordsChanged = Notification.Name("TransitDropRecordsChanged")
    /// Posted when a brand-new file is captured (not on edits/removals), so the
    /// menu-bar icon can pulse to signal an arrival.
    static let didCaptureNew = Notification.Name("TransitDropDidCaptureNew")
}
