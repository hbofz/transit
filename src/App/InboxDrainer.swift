import Foundation

@MainActor
final class InboxDrainer {
    static let shared = InboxDrainer()

    private let notificationName = Notification.Name("com.hamzah.TransitDrop.nativeMessage")
    private var timer: Timer?
    private var directoryDescriptor: CInt = -1
    private var directorySource: DispatchSourceFileSystemObject?

    private init() {}

    func start() {
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleDistributedNotification),
            name: notificationName,
            object: nil
        )

        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            Task { @MainActor in
                self.drain()
            }
        }

        startDirectoryWatcher()
        drain()
    }

    func stop() {
        timer?.invalidate()
        directorySource?.cancel()
        directorySource = nil
        directoryDescriptor = -1
        DistributedNotificationCenter.default().removeObserver(self)
    }

    @objc private func handleDistributedNotification() {
        drain()
    }

    func drain() {
        try? FileManager.default.createDirectory(at: TransitPaths.inboxDirectory, withIntermediateDirectories: true)
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: TransitPaths.inboxDirectory,
            includingPropertiesForKeys: nil
        ) else { return }

        for file in files where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file) else {
                try? FileManager.default.removeItem(at: file)
                continue
            }

            let decoder = JSONDecoder()
            if let message = try? decoder.decode(NativeCaptureMessage.self, from: data),
               message.type == "downloadCompleted" {
                CaptureStore.shared.addNativeMessage(message)
            }

            try? FileManager.default.removeItem(at: file)
        }
    }

    private func startDirectoryWatcher() {
        try? FileManager.default.createDirectory(at: TransitPaths.inboxDirectory, withIntermediateDirectories: true)
        directoryDescriptor = open(TransitPaths.inboxDirectory.path, O_EVTONLY)
        guard directoryDescriptor >= 0 else { return }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: directoryDescriptor,
            eventMask: [.write, .extend, .attrib, .link, .rename],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            self?.drain()
        }
        source.setCancelHandler { [descriptor = directoryDescriptor] in
            if descriptor >= 0 {
                close(descriptor)
            }
        }
        directorySource = source
        source.resume()
    }
}
