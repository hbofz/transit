import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem!
    private var statusMenu: NSMenu!
    private var popover: NSPopover!
    private var trayVC: TrayViewController!
    private var cleanupTimer: Timer?
    // While a tile drag is in flight we must not let the popover auto-close,
    // or it would vanish the instant the user drags toward a web page.
    private var dragInFlight = false

    @MainActor
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        _ = CaptureStore.shared

        setupPopover()
        setupStatusItem()
        InboxDrainer.shared.start()

        NotificationCenter.default.addObserver(
            self, selector: #selector(didCaptureNew), name: .didCaptureNew, object: nil)

        cleanupTimer = Timer.scheduledTimer(withTimeInterval: 10 * 60, repeats: true) { _ in
            Task { @MainActor in
                CaptureStore.shared.removeExpired()
            }
        }
    }

    @MainActor
    private func setupPopover() {
        trayVC = TrayViewController()
        trayVC.onDragWillBegin = { [weak self] in self?.dragInFlight = true }
        trayVC.onDragDidEnd = { [weak self] in
            self?.dragInFlight = false
            // After the drop, if the user dropped it elsewhere, close like a
            // normal menu-bar popover would once focus leaves.
        }

        popover = NSPopover()
        popover.behavior = .transient            // closes on click-away, like Wi-Fi
        popover.animates = true
        popover.contentViewController = trayVC
        popover.delegate = self
    }

    // Block the transient auto-close while a drag is happening.
    func popoverShouldClose(_ popover: NSPopover) -> Bool {
        return !dragInFlight
    }

    @MainActor
    func applicationWillTerminate(_ notification: Notification) {
        cleanupTimer?.invalidate()
        InboxDrainer.shared.stop()
    }

    @MainActor
    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "tray.and.arrow.down.fill", accessibilityDescription: "TransitDrop")
        statusItem.button?.imagePosition = .imageOnly
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusItemClicked)
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])

        statusMenu = NSMenu()
        statusMenu.addItem(NSMenuItem(title: "Add Files…", action: #selector(addFiles), keyEquivalent: ""))
        statusMenu.addItem(NSMenuItem(title: "Clear Missing", action: #selector(clearMissing), keyEquivalent: ""))
        statusMenu.addItem(.separator())
        statusMenu.addItem(NSMenuItem(title: "Quit Transit", action: #selector(quit), keyEquivalent: "q"))
        for item in statusMenu.items {
            item.target = self
        }
    }

    @MainActor
    @objc private func didCaptureNew() {
        guard let button = statusItem.button else { return }
        // A brief, gentle pulse: fade the icon down and back up so the user
        // notices an arrival without an intrusive popup.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            button.animator().alphaValue = 0.25
        } completionHandler: {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.45
                button.animator().alphaValue = 1.0
            }
        }
    }

    @MainActor
    @objc private func statusItemClicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp {
            statusItem.menu = statusMenu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
        } else {
            togglePopover()
        }
    }

    @MainActor
    private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            // Bring the popover to front so the user can interact/drag immediately.
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    @MainActor
    @objc private func addFiles() {
        let openPanel = NSOpenPanel()
        openPanel.allowsMultipleSelection = true
        openPanel.canChooseDirectories = false
        openPanel.canChooseFiles = true
        openPanel.begin { response in
            guard response == .OK else { return }
            Task { @MainActor in
                CaptureStore.shared.addManual(urls: openPanel.urls)
            }
        }
    }

    @MainActor
    @objc private func clearMissing() {
        CaptureStore.shared.clearMissing()
    }

    @MainActor
    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
