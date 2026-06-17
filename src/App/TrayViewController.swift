import AppKit

/// The contents of the menu-bar popover. System-quiet styling: vibrancy
/// background, SF Symbols, system label colors, the user's accent color.
@MainActor
final class TrayViewController: NSViewController {
    private let stackView = NSStackView()
    private let scroll = NSScrollView()
    private let documentView = NSView()
    private let titleLabel = NSTextField(labelWithString: "Transit")
    private let subtitleLabel = NSTextField(labelWithString: "")
    private let emptyState = EmptyStateView()
    private var documentHeight: NSLayoutConstraint?
    private var tileViews: [UUID: TileView] = [:]
    private var expiryTimer: Timer?

    /// Set by the AppDelegate so a tile can signal "a drag started" and keep
    /// the popover open while the user drags onto a web page.
    var onDragWillBegin: (() -> Void)?
    var onDragDidEnd: (() -> Void)?

    override func loadView() {
        let root = NSVisualEffectView()
        root.material = .popover
        root.blendingMode = .behindWindow
        root.state = .active
        root.translatesAutoresizingMaskIntoConstraints = false
        self.view = root
        buildLayout(in: root)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        NotificationCenter.default.addObserver(self, selector: #selector(recordsChanged),
                                               name: .recordsChanged, object: nil)
        rebuild()
        expiryTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tileViews.values.forEach { $0.refreshExpiry() } }
        }
    }

    deinit { expiryTimer?.invalidate() }

    // MARK: - Layout

    private func buildLayout(in root: NSView) {
        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.textColor = .labelColor
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        subtitleLabel.font = .systemFont(ofSize: 11)
        subtitleLabel.textColor = .secondaryLabelColor
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false

        let addButton = headerButton(symbol: "plus", tip: "Add files…", action: #selector(addFiles))
        let clearButton = headerButton(symbol: "trash", tip: "Clear missing", action: #selector(clearMissing))
        let rightControls = NSStackView(views: [clearButton, addButton])
        rightControls.spacing = 2
        rightControls.translatesAutoresizingMaskIntoConstraints = false

        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false

        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.automaticallyAdjustsContentInsets = false

        stackView.orientation = .vertical
        stackView.alignment = .width
        stackView.spacing = 4
        stackView.edgeInsets = NSEdgeInsets(top: 6, left: 8, bottom: 8, right: 8)
        stackView.translatesAutoresizingMaskIntoConstraints = false

        documentView.translatesAutoresizingMaskIntoConstraints = false
        documentView.addSubview(stackView)
        scroll.documentView = documentView
        documentHeight = documentView.heightAnchor.constraint(equalToConstant: 120)
        documentHeight?.isActive = true

        root.addSubview(titleLabel)
        root.addSubview(subtitleLabel)
        root.addSubview(rightControls)
        root.addSubview(separator)
        root.addSubview(scroll)

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            titleLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),

            subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 8),
            subtitleLabel.firstBaselineAnchor.constraint(equalTo: titleLabel.firstBaselineAnchor),

            rightControls.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            rightControls.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -10),

            separator.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 10),
            separator.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            scroll.topAnchor.constraint(equalTo: separator.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor),

            documentView.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            stackView.topAnchor.constraint(equalTo: documentView.topAnchor),
            stackView.leadingAnchor.constraint(equalTo: documentView.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: documentView.trailingAnchor),

            root.widthAnchor.constraint(equalToConstant: 320),
        ])
    }

    private func headerButton(symbol: String, tip: String, action: Selector) -> NSButton {
        let button = NSButton()
        button.translatesAutoresizingMaskIntoConstraints = false
        button.bezelStyle = .accessoryBarAction
        button.isBordered = false
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)
        button.imageScaling = .scaleProportionallyDown
        button.contentTintColor = .secondaryLabelColor
        button.toolTip = tip
        button.target = self
        button.action = action
        button.widthAnchor.constraint(equalToConstant: 22).isActive = true
        button.heightAnchor.constraint(equalToConstant: 22).isActive = true
        return button
    }

    // MARK: - Data

    @objc private func recordsChanged() { rebuild() }

    private func rebuild() {
        let records = CaptureStore.shared.records
        subtitleLabel.stringValue = records.isEmpty
            ? ""
            : "· \(records.count)"

        for view in stackView.arrangedSubviews { stackView.removeArrangedSubview(view); view.removeFromSuperview() }
        tileViews.removeAll()

        if records.isEmpty {
            stackView.addArrangedSubview(emptyState)
            emptyState.heightAnchor.constraint(equalToConstant: 104).isActive = true
            documentHeight?.constant = 120
            preferredContentSize = NSSize(width: 320, height: 168)
            return
        }

        for record in records {
            let tile = TileView(record: record)
            tile.delegate = self
            tile.heightAnchor.constraint(equalToConstant: 56).isActive = true
            stackView.addArrangedSubview(tile)
            tileViews[record.id] = tile
        }

        let rows = min(records.count, 5)
        let contentHeight = CGFloat(rows) * 56 + CGFloat(max(rows - 1, 0)) * 4 + 14
        documentHeight?.constant = CGFloat(records.count) * 56 + CGFloat(max(records.count - 1, 0)) * 4 + 14
        preferredContentSize = NSSize(width: 320, height: 48 + contentHeight)
    }

    @objc private func addFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.begin { response in
            guard response == .OK else { return }
            Task { @MainActor in CaptureStore.shared.addManual(urls: panel.urls) }
        }
    }

    @objc private func clearMissing() {
        CaptureStore.shared.clearMissing()
    }
}

extension TrayViewController: TileViewDelegate {
    func tileViewDidRequestReveal(_ tileView: TileView, record: CaptureRecord) {
        guard record.exists else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: record.path)])
    }

    func tileViewDidRequestRemove(_ tileView: TileView, record: CaptureRecord) {
        CaptureStore.shared.removeFromTray(recordID: record.id)
    }

    func tileViewDragWillBegin(_ tileView: TileView) { onDragWillBegin?() }
    func tileViewDragDidEnd(_ tileView: TileView) { onDragDidEnd?() }
}
