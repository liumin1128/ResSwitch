import AppKit

/// A compact modal window for entering a custom virtual-display resolution.
///
/// Validation and the hard bounds live in `CustomResolution`; this class only
/// handles layout and user interaction. `run()` returns nil when cancelled.
final class CustomResolutionWindowController: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private let widthField = NSTextField()
    private let heightField = NSTextField()
    private let errorLabel = NSTextField(labelWithString: "")
    private var result: (width: Int, height: Int)?
    private var isModal = false

    init(initialWidth: Int, initialHeight: Int) {
        let contentRect = NSRect(x: 0, y: 0, width: 380, height: 212)
        window = NSWindow(
            contentRect: contentRect,
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )

        super.init()

        window.title = "Custom Resolution"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.level = .floating
        window.standardWindowButton(.zoomButton)?.isHidden = true

        let content = NSView(frame: contentRect)
        window.contentView = content

        let widthLabel = Self.makeLabel(
            "Width",
            frame: NSRect(x: 20, y: 169, width: 55, height: 18),
            alignment: .right
        )
        content.addSubview(widthLabel)

        Self.configure(widthField)
        widthField.frame = NSRect(x: 85, y: 166, width: 160, height: 24)
        widthField.stringValue = "\(initialWidth)"
        widthField.placeholderString = "2560"
        widthField.setAccessibilityLabel("Width in pixels")
        content.addSubview(widthField)

        let widthUnit = Self.makeSecondaryLabel(
            "px",
            frame: NSRect(x: 253, y: 170, width: 20, height: 16)
        )
        content.addSubview(widthUnit)

        let heightLabel = Self.makeLabel(
            "Height",
            frame: NSRect(x: 20, y: 137, width: 55, height: 18),
            alignment: .right
        )
        content.addSubview(heightLabel)

        Self.configure(heightField)
        heightField.frame = NSRect(x: 85, y: 134, width: 160, height: 24)
        heightField.stringValue = "\(initialHeight)"
        heightField.placeholderString = "1440"
        heightField.setAccessibilityLabel("Height in pixels")
        content.addSubview(heightField)

        let heightUnit = Self.makeSecondaryLabel(
            "px",
            frame: NSRect(x: 253, y: 138, width: 20, height: 16)
        )
        content.addSubview(heightUnit)

        let hint = NSTextField(
            wrappingLabelWithString:
                "1024–7680 × 720–4320 px · 1× point-perfect\n" +
                "Minimum 1024×720 keeps the macOS desktop usable."
        )
        hint.frame = NSRect(x: 20, y: 100, width: 340, height: 30)
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        content.addSubview(hint)

        errorLabel.frame = NSRect(x: 20, y: 76, width: 340, height: 18)
        errorLabel.font = .systemFont(ofSize: 11)
        errorLabel.textColor = .systemRed
        errorLabel.cell?.lineBreakMode = .byTruncatingTail
        content.addSubview(errorLabel)

        let cancelButton = NSButton(
            title: "Cancel",
            target: self,
            action: #selector(cancelTapped)
        )
        cancelButton.frame = NSRect(x: 188, y: 20, width: 80, height: 32)
        cancelButton.bezelStyle = .rounded
        cancelButton.keyEquivalent = "\u{1b}"
        content.addSubview(cancelButton)

        let createButton = NSButton(
            title: "Create",
            target: self,
            action: #selector(createTapped)
        )
        createButton.frame = NSRect(x: 278, y: 20, width: 82, height: 32)
        createButton.bezelStyle = .rounded
        createButton.keyEquivalent = "\r"
        content.addSubview(createButton)
        window.defaultButtonCell = createButton.cell as? NSButtonCell
    }

    /// Shows the dialog modally. Returns nil when the user cancels or closes it.
    func run() -> (width: Int, height: Int)? {
        isModal = true
        NSApp.activate(ignoringOtherApps: true)
        window.center()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(widthField)
        widthField.selectText(nil)
        NSApp.runModal(for: window)
        isModal = false
        window.orderOut(nil)
        return result
    }

    @objc private func createTapped() {
        switch CustomResolution.validate(
            widthText: widthField.stringValue,
            heightText: heightField.stringValue
        ) {
        case .success(let size):
            errorLabel.stringValue = ""
            result = size
            NSApp.stopModal(withCode: .OK)

        case .failure(let error):
            errorLabel.stringValue = error.localizedDescription
            NSSound.beep()
        }
    }

    @objc private func cancelTapped() {
        result = nil
        NSApp.stopModal(withCode: .cancel)
    }

    func windowWillClose(_ notification: Notification) {
        guard isModal else { return }
        result = nil
        NSApp.stopModal(withCode: .cancel)
    }

    private static func configure(_ field: NSTextField) {
        field.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        field.alignment = .right
        field.bezelStyle = .roundedBezel
    }

    private static func makeLabel(
        _ text: String,
        frame: NSRect,
        alignment: NSTextAlignment = .left
    ) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.frame = frame
        label.alignment = alignment
        label.font = .systemFont(ofSize: 13)
        return label
    }

    private static func makeSecondaryLabel(_ text: String, frame: NSRect) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.frame = frame
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        return label
    }
}
