import AppKit

/// A compact modal window for entering a custom virtual-display resolution.
///
/// Width/height are client pixels. The optional 2× checkbox keeps that pixel
/// count but renders the desktop at half the point size, which is what makes a
/// 2880×1800 remote client both crisp (1:1 pixels) and comfortable to use
/// (1440×900 points).
///
/// Validation and the hard bounds live in `CustomResolution`; this class only
/// handles layout and user interaction. `run()` returns nil when cancelled.
final class CustomResolutionWindowController: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    private let window: NSWindow
    private let widthField = NSTextField()
    private let heightField = NSTextField()
    private let hiDPICheckbox = NSButton(
        checkboxWithTitle: "HiDPI (2×)",
        target: nil,
        action: nil
    )
    private let previewLabel = NSTextField(labelWithString: "")
    private let errorLabel = NSTextField(labelWithString: "")
    private var result: CustomResolution.Size?
    private var isModal = false

    init(initialWidth: Int, initialHeight: Int, initialScale: ScaleMode) {
        let contentRect = NSRect(x: 0, y: 0, width: 380, height: 286)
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
            frame: NSRect(x: 20, y: 239, width: 55, height: 18),
            alignment: .right
        )
        content.addSubview(widthLabel)

        Self.configure(widthField)
        widthField.frame = NSRect(x: 85, y: 236, width: 160, height: 24)
        widthField.stringValue = "\(initialWidth)"
        widthField.placeholderString = "2880"
        widthField.setAccessibilityLabel("Width in client pixels")
        widthField.delegate = self
        content.addSubview(widthField)

        let widthUnit = Self.makeSecondaryLabel(
            "px",
            frame: NSRect(x: 253, y: 240, width: 20, height: 16)
        )
        content.addSubview(widthUnit)

        let heightLabel = Self.makeLabel(
            "Height",
            frame: NSRect(x: 20, y: 207, width: 55, height: 18),
            alignment: .right
        )
        content.addSubview(heightLabel)

        Self.configure(heightField)
        heightField.frame = NSRect(x: 85, y: 204, width: 160, height: 24)
        heightField.stringValue = "\(initialHeight)"
        heightField.placeholderString = "1800"
        heightField.setAccessibilityLabel("Height in client pixels")
        heightField.delegate = self
        content.addSubview(heightField)

        let heightUnit = Self.makeSecondaryLabel(
            "px",
            frame: NSRect(x: 253, y: 208, width: 20, height: 16)
        )
        content.addSubview(heightUnit)

        let scaleLabel = Self.makeLabel(
            "Scale",
            frame: NSRect(x: 20, y: 174, width: 55, height: 18),
            alignment: .right
        )
        content.addSubview(scaleLabel)

        hiDPICheckbox.frame = NSRect(x: 85, y: 173, width: 160, height: 20)
        hiDPICheckbox.font = .systemFont(ofSize: 13)
        hiDPICheckbox.state = initialScale == .hiDPI ? .on : .off
        hiDPICheckbox.target = self
        hiDPICheckbox.action = #selector(scaleToggled)
        hiDPICheckbox.toolTip =
            "Keep the client pixel count and render the desktop at half the point size"
        content.addSubview(hiDPICheckbox)

        previewLabel.frame = NSRect(x: 20, y: 144, width: 340, height: 18)
        previewLabel.font = .systemFont(ofSize: 11)
        previewLabel.textColor = .secondaryLabelColor
        previewLabel.lineBreakMode = .byTruncatingTail
        content.addSubview(previewLabel)

        let hint = NSTextField(
            wrappingLabelWithString:
                "Width and height are client pixels. 2× keeps those pixels\n" +
                "and renders a half-sized desktop, so the UI stays normal-sized."
        )
        hint.frame = NSRect(x: 20, y: 108, width: 340, height: 30)
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        content.addSubview(hint)

        errorLabel.frame = NSRect(x: 20, y: 84, width: 340, height: 18)
        errorLabel.font = .systemFont(ofSize: 11)
        errorLabel.textColor = .systemRed
        errorLabel.cell?.lineBreakMode = .byTruncatingTail
        content.addSubview(errorLabel)

        let cancelButton = NSButton(
            title: "Cancel",
            target: self,
            action: #selector(cancelTapped)
        )
        cancelButton.frame = NSRect(x: 188, y: 22, width: 80, height: 32)
        cancelButton.bezelStyle = .rounded
        cancelButton.keyEquivalent = "\u{1b}"
        content.addSubview(cancelButton)

        let createButton = NSButton(
            title: "Create",
            target: self,
            action: #selector(createTapped)
        )
        createButton.frame = NSRect(x: 278, y: 22, width: 82, height: 32)
        createButton.bezelStyle = .rounded
        createButton.keyEquivalent = "\r"
        content.addSubview(createButton)
        window.defaultButtonCell = createButton.cell as? NSButtonCell

        updatePreview()
    }

    /// Shows the dialog modally. Returns nil when the user cancels or closes it.
    func run() -> CustomResolution.Size? {
        isModal = true
        NSApp.activate(ignoringOtherApps: true)
        window.center()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(widthField)
        widthField.selectText(nil)
        updatePreview()
        NSApp.runModal(for: window)
        isModal = false
        window.orderOut(nil)
        return result
    }

    @objc private func createTapped() {
        switch CustomResolution.validate(
            widthText: widthField.stringValue,
            heightText: heightField.stringValue,
            hiDPI: hiDPICheckbox.state == .on
        ) {
        case .success(let size):
            errorLabel.stringValue = ""
            result = size
            NSApp.stopModal(withCode: .OK)

        case .failure(let error):
            errorLabel.stringValue = error.localizedDescription
            updatePreview()
            NSSound.beep()
        }
    }

    @objc private func cancelTapped() {
        result = nil
        NSApp.stopModal(withCode: .cancel)
    }

    @objc private func scaleToggled() {
        errorLabel.stringValue = ""
        updatePreview()
    }

    func controlTextDidChange(_ notification: Notification) {
        errorLabel.stringValue = ""
        updatePreview()
    }

    func windowWillClose(_ notification: Notification) {
        guard isModal else { return }
        result = nil
        NSApp.stopModal(withCode: .cancel)
    }

    /// Reflects what will be created while the user types. Invalid input keeps
    /// the dialog open and is reported precisely only when Create is pressed,
    /// so typing "2" does not flash a red error on every keystroke.
    private func updatePreview() {
        let hiDPI = hiDPICheckbox.state == .on
        switch CustomResolution.validate(
            widthText: widthField.stringValue,
            heightText: heightField.stringValue,
            hiDPI: hiDPI
        ) {
        case .success(let size):
            if size.hiDPI {
                previewLabel.stringValue =
                    "Looks like \(size.logicalWidth)×\(size.logicalHeight) pt · " +
                    "\(size.width)×\(size.height) px backing"
            } else {
                previewLabel.stringValue =
                    "Point-perfect 1× · \(size.width)×\(size.height) px"
            }
            previewLabel.textColor = .secondaryLabelColor
        case .failure(let error):
            switch error {
            case .widthTooSmall, .heightTooSmall:
                if hiDPI {
                    previewLabel.stringValue =
                        "2× needs at least " +
                        "\(CustomResolution.hiDPIMinimumWidth)×\(CustomResolution.hiDPIMinimumHeight) px"
                } else {
                    previewLabel.stringValue =
                        "1× needs at least " +
                        "\(CustomResolution.minimumWidth)×\(CustomResolution.minimumHeight) px"
                }
            case .hiDPIRequiresEvenSize:
                previewLabel.stringValue = "2× needs an even width and height"
            case .widthTooLarge, .heightTooLarge:
                previewLabel.stringValue =
                    "Maximum is " +
                    "\(CustomResolution.maximumWidth)×\(CustomResolution.maximumHeight) px"
            case .notAWholeNumber:
                previewLabel.stringValue = "Enter whole numbers"
            }
            previewLabel.textColor = .tertiaryLabelColor
        }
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
