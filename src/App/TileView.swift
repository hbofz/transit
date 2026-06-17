import AppKit

@MainActor
protocol TileViewDelegate: AnyObject {
    func tileViewDidRequestReveal(_ tileView: TileView, record: CaptureRecord)
    func tileViewDidRequestRemove(_ tileView: TileView, record: CaptureRecord)
    func tileViewDragWillBegin(_ tileView: TileView)
    func tileViewDragDidEnd(_ tileView: TileView)
}

final class TileView: NSView, NSDraggingSource {
    weak var delegate: TileViewDelegate?

    private let iconView = NSImageView()
    private let titleField = NSTextField(labelWithString: "")
    private let detailField = NSTextField(labelWithString: "")
    private let expiryField = NSTextField(labelWithString: "")
    private let missingField = NSTextField(labelWithString: "Missing")
    private let revealButton = TileIconButton(symbolName: "magnifyingglass", tooltip: "Reveal in Finder")
    private let removeButton = TileIconButton(symbolName: "xmark", tooltip: "Remove from tray")
    private var record: CaptureRecord

    private var trackingArea: NSTrackingArea?
    private var hovering = false

    init(record: CaptureRecord) {
        self.record = record
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 7
        layer?.masksToBounds = true

        iconView.imageScaling = .scaleProportionallyDown

        titleField.lineBreakMode = .byTruncatingMiddle
        titleField.font = .systemFont(ofSize: 13)
        titleField.textColor = .labelColor

        detailField.lineBreakMode = .byTruncatingTail
        detailField.font = .systemFont(ofSize: 11)
        detailField.textColor = .secondaryLabelColor

        expiryField.font = .systemFont(ofSize: 11)
        expiryField.textColor = .tertiaryLabelColor
        expiryField.alignment = .right

        missingField.stringValue = "Missing"
        missingField.font = .systemFont(ofSize: 11, weight: .medium)
        missingField.textColor = .systemRed
        missingField.alignment = .right

        revealButton.target = self
        revealButton.action = #selector(revealInFinder)
        removeButton.target = self
        removeButton.action = #selector(removeFromTray)

        addSubview(iconView)
        addSubview(titleField)
        addSubview(detailField)
        addSubview(expiryField)
        addSubview(missingField)
        addSubview(revealButton)
        addSubview(removeButton)
        update(record: record)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: 56)
    }

    // MARK: - Hover (native pattern: row highlights, actions reveal on hover)

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds,
                                  options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { hovering = true; applyHoverState() }
    override func mouseExited(with event: NSEvent) { hovering = false; applyHoverState() }

    private func applyHoverState() {
        layer?.backgroundColor = hovering
            ? NSColor.labelColor.withAlphaComponent(0.06).cgColor
            : NSColor.clear.cgColor
        // Actions appear on hover; the expiry/missing label hides under them.
        let showActions = hovering && record.exists
        revealButton.isHidden = !showActions
        removeButton.isHidden = !(hovering)
        expiryField.isHidden = !record.exists || (hovering)
        missingField.isHidden = record.exists || (hovering)
    }

    override func layout() {
        super.layout()
        let h = bounds.height
        iconView.frame = NSRect(x: 10, y: (h - 30) / 2, width: 30, height: 30)
        removeButton.frame = NSRect(x: bounds.width - 32, y: (h - 22) / 2, width: 22, height: 22)
        revealButton.frame = NSRect(x: bounds.width - 58, y: (h - 22) / 2, width: 22, height: 22)
        let trailingLabelX = bounds.width - 86
        missingField.frame = NSRect(x: trailingLabelX, y: (h - 15) / 2, width: 76, height: 15)
        expiryField.frame = NSRect(x: trailingLabelX, y: (h - 15) / 2, width: 76, height: 15)
        titleField.frame = NSRect(x: 48, y: h / 2 + 1, width: max(40, bounds.width - 140), height: 17)
        detailField.frame = NSRect(x: 48, y: h / 2 - 17, width: max(40, bounds.width - 140), height: 15)
    }

    /// Refresh only the time-sensitive label (called on a timer so the
    /// countdown stays current without rebuilding the whole tray).
    func refreshExpiry() {
        expiryField.stringValue = expiryText(for: record)
    }

    func update(record: CaptureRecord) {
        self.record = record
        iconView.image = NSWorkspace.shared.icon(forFile: record.path)
        iconView.alphaValue = record.exists ? 1 : 0.4
        titleField.stringValue = record.fileName
        titleField.textColor = record.exists ? .labelColor : .secondaryLabelColor
        detailField.stringValue = record.source == .chrome ? "From Chrome" : "Added manually"
        expiryField.stringValue = expiryText(for: record)
        revealButton.isEnabled = record.exists
        toolTip = record.path
        applyHoverState()
    }

    private var mouseDownPoint: NSPoint?

    override func mouseDown(with event: NSEvent) {
        // Record the origin so a click doesn't immediately become a drag.
        mouseDownPoint = event.locationInWindow
    }

    override func mouseDragged(with event: NSEvent) {
        guard record.exists, let origin = mouseDownPoint else { return }

        // Require a few points of movement before starting a drag, so taps and
        // small jitters on the tile don't kick off a drag session.
        let dx = event.locationInWindow.x - origin.x
        let dy = event.locationInWindow.y - origin.y
        guard (dx * dx + dy * dy) >= 16 else { return }
        mouseDownPoint = nil

        let fileURL = URL(fileURLWithPath: record.path)
        let draggingItem = NSDraggingItem(pasteboardWriter: fileURL as NSURL)
        let icon = NSWorkspace.shared.icon(forFile: record.path)
        let frame = NSRect(x: 12, y: 11, width: 34, height: 34)
        draggingItem.setDraggingFrame(frame, contents: icon)
        // Tell the popover host a drag is starting so it won't auto-close
        // while the file is being dragged onto a web page.
        delegate?.tileViewDragWillBegin(self)
        beginDraggingSession(with: [draggingItem], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint,
                         operation: NSDragOperation) {
        delegate?.tileViewDragDidEnd(self)
    }

    @objc private func revealInFinder() {
        delegate?.tileViewDidRequestReveal(self, record: record)
    }

    @objc private func removeFromTray() {
        delegate?.tileViewDidRequestRemove(self, record: record)
    }

    private func expiryText(for record: CaptureRecord) -> String {
        // Manual files never expire from disk; show nothing quiet.
        guard record.source == .chrome else { return "" }
        let remaining = max(0, 24 * 60 * 60 - Date().timeIntervalSince(record.capturedAt))
        if remaining < 3600 {
            let minutes = max(1, Int(ceil(remaining / 60)))
            return "\(minutes)m"
        }
        return "\(Int(ceil(remaining / 3600)))h"
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    func ignoreModifierKeys(for session: NSDraggingSession) -> Bool {
        true
    }
}

private final class TileIconButton: NSButton {
    init(symbolName: String, tooltip: String) {
        super.init(frame: .zero)
        toolTip = tooltip
        isBordered = false
        bezelStyle = .accessoryBarAction
        let config = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
        image = NSImage(systemSymbolName: symbolName, accessibilityDescription: tooltip)?
            .withSymbolConfiguration(config)
        imageScaling = .scaleProportionallyDown
        contentTintColor = .secondaryLabelColor
        wantsLayer = true
        layer?.cornerRadius = 5
    }

    override func updateLayer() {
        super.updateLayer()
        // Subtle press/hover feedback like a toolbar accessory button.
        layer?.backgroundColor = isHighlighted
            ? NSColor.labelColor.withAlphaComponent(0.12).cgColor
            : NSColor.clear.cgColor
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// Empty-state shown when no files are staged. System-quiet.
@MainActor
final class EmptyStateView: NSView {
    private let imageView = NSImageView()
    private let titleField = NSTextField(labelWithString: "No files yet")
    private let subtitleField = NSTextField(labelWithString: "Downloads you capture appear here, ready to drag onto any page.")

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        let config = NSImage.SymbolConfiguration(pointSize: 26, weight: .regular)
        imageView.image = NSImage(systemSymbolName: "tray", accessibilityDescription: "Empty")?
            .withSymbolConfiguration(config)
        imageView.contentTintColor = .tertiaryLabelColor
        imageView.translatesAutoresizingMaskIntoConstraints = false

        titleField.font = .systemFont(ofSize: 13, weight: .semibold)
        titleField.textColor = .secondaryLabelColor
        titleField.alignment = .center
        titleField.translatesAutoresizingMaskIntoConstraints = false

        subtitleField.font = .systemFont(ofSize: 11)
        subtitleField.textColor = .tertiaryLabelColor
        subtitleField.alignment = .center
        subtitleField.maximumNumberOfLines = 2
        subtitleField.lineBreakMode = .byWordWrapping
        subtitleField.translatesAutoresizingMaskIntoConstraints = false

        addSubview(imageView)
        addSubview(titleField)
        addSubview(subtitleField)

        NSLayoutConstraint.activate([
            imageView.centerXAnchor.constraint(equalTo: centerXAnchor),
            imageView.topAnchor.constraint(equalTo: topAnchor, constant: 18),

            titleField.topAnchor.constraint(equalTo: imageView.bottomAnchor, constant: 10),
            titleField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
            titleField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -20),

            subtitleField.topAnchor.constraint(equalTo: titleField.bottomAnchor, constant: 3),
            subtitleField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24),
            subtitleField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -24),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
