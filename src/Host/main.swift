import Foundation

private struct NativeMessage: Codable {
    var type: String
    var downloadId: Int?
    var path: String?
    var finalUrl: String?
    var mime: String?
    var totalBytes: Int64?
    var endedAt: String?
}

private struct HostResponse: Codable {
    var ok: Bool
    var error: String?
}

private struct CaptureSummary: Codable {
    var name: String
    var path: String
    var source: String
    var capturedAt: String
    var exists: Bool
}

private struct ListResponse: Codable {
    var ok: Bool
    var captures: [CaptureSummary]
}

private enum HostError: Error, CustomStringConvertible {
    case invalidLength
    case missingMessage
    case invalidMessage

    var description: String {
        switch self {
        case .invalidLength: return "Invalid native message length"
        case .missingMessage: return "No native message received"
        case .invalidMessage: return "Invalid native message"
        }
    }
}

private let notificationName = Notification.Name("com.hamzah.TransitDrop.nativeMessage")

do {
    guard let data = readNativeMessage() else {
        throw HostError.missingMessage
    }

    let decoder = JSONDecoder()
    let message = try decoder.decode(NativeMessage.self, from: data)

    if message.type == "ping" {
        try writeNativeResponse(HostResponse(ok: true, error: nil))
        exit(0)
    }

    if message.type == "listCaptures" {
        try writeNativeResponse(ListResponse(ok: true, captures: readCaptures()))
        exit(0)
    }

    guard message.type == "downloadCompleted",
          let path = message.path,
          !path.isEmpty else {
        throw HostError.invalidMessage
    }

    try writeToInbox(data)
    launchTrayApp()
    DistributedNotificationCenter.default().post(name: notificationName, object: nil)
    try writeNativeResponse(HostResponse(ok: true, error: nil))
} catch {
    fputs("TransitDropHost: \(error)\n", stderr)
    try? writeNativeResponse(HostResponse(ok: false, error: String(describing: error)))
    exit(1)
}

private func readNativeMessage() -> Data? {
    var lengthBytes = [UInt8](repeating: 0, count: 4)
    let readCount = FileHandle.standardInput.readData(ofLength: 4)
    guard readCount.count == 4 else { return nil }
    lengthBytes = Array(readCount)

    let length = lengthBytes.withUnsafeBytes { rawBuffer -> UInt32 in
        rawBuffer.load(as: UInt32.self)
    }

    guard length > 0, length < 4 * 1024 * 1024 else { return nil }
    let message = FileHandle.standardInput.readData(ofLength: Int(length))
    return message.count == Int(length) ? message : nil
}

private func writeNativeResponse<T: Encodable>(_ response: T) throws {
    let encoder = JSONEncoder()
    let data = try encoder.encode(response)
    var length = UInt32(data.count)
    let prefix = Data(bytes: &length, count: 4)
    FileHandle.standardOutput.write(prefix)
    FileHandle.standardOutput.write(data)
}

private func writeToInbox(_ data: Data) throws {
    let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    let inbox = root
        .appendingPathComponent("TransitDrop", isDirectory: true)
        .appendingPathComponent("inbox", isDirectory: true)

    try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
    let file = inbox.appendingPathComponent(UUID().uuidString).appendingPathExtension("json")
    try data.write(to: file, options: .atomic)
}

private struct StoredRecord: Codable {
    var path: String
    var capturedAt: Date
    var source: String
}

private func readCaptures() -> [CaptureSummary] {
    let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    let file = root
        .appendingPathComponent("TransitDrop", isDirectory: true)
        .appendingPathComponent("captures.json")

    guard let data = try? Data(contentsOf: file) else { return [] }
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    guard let records = try? decoder.decode([StoredRecord].self, from: data) else { return [] }

    let formatter = ISO8601DateFormatter()
    return records.map { record in
        CaptureSummary(
            name: URL(fileURLWithPath: record.path).lastPathComponent,
            path: record.path,
            source: record.source,
            capturedAt: formatter.string(from: record.capturedAt),
            exists: FileManager.default.fileExists(atPath: record.path)
        )
    }
}

private func launchTrayApp() {
    let executable = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
    let app = executable
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    guard app.pathExtension == "app" else { return }

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    process.arguments = [app.path]
    try? process.run()
}
