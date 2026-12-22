import AppKit

/// A compact modal window for creating or editing a named custom resolution.
///
/// Width/height are client pixels. The optional 2× checkbox keeps that pixel
/// count but renders the desktop at half the point size, which is what makes a
/// 2880×1800 remote client both crisp (1:1 pixels) and comfortable to use
/// (1440×900 points). The saved name labels the Custom Resolutions menu
/// entry. WindowServer sees one stable name for all custom resolutions.
///
/// Validation and the hard bounds live in `CustomResolution`; this class only
/// handles layout and user interaction. `run()` returns nil when cancelled.
final class CustomResolutionWindowController: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    enum Mode {
        case create
        case edit(CustomResolutionDefinition)
    }

    private let mode: Mode
    private let window: NSWindow
    private let nameField = NSTextField()
    private let widthField = NSTextField()
    private let heightField = NSTextField()
    private let hiDPICheckbox = NSButton(
        checkboxWithTitle: "HiDPI (2×)",
        target: nil,
        action: nil
    )
    private let previewLabel = NSTextField(labelWithString: "")
    private let errorLabel = NSTextField(labelWithString: "")
    private var result: CustomResolutionDefinition?
    private var isModal = false

    init(
        mode: Mode,
        initialName: String,
        initialWidth: Int,
        initialHeight: Int
    ) {
        self.mode = mode

        let editing: CustomResolutionDefinition?
        switch mode {
        case .create:
            editing = nil
        case .edit(let definition):
            editing = definition
        }

        let name = editing?.name ?? initialName
        let width = editing?.width ?? initialWidth
        let height = editing?.height ?? initialHeight
        // There is no global Scale preference anymore. New custom resolutions
        // start at 2× when that is valid for the size, otherwise at 1×; the
        // user can still toggle the checkbox.
        let hiDPI = editing?.hiDPI ??
            CustomResolution.isValid(width: initialWidth, height: initialHeight, hiDPI: true)

        let contentRect = NSRect(x: 0, y: 0, width: 380, height: 340)
        window = NSWindow(
            contentRect: contentRect,
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )

        super.init()

        window.title = editing == nil ? "New Custom Resolution" : "Edit Custom Resolution"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.level = .floating
        window.standardWindowButton(.zoomButton)?.isHidden = true

        let content = NSView(frame: contentRect)
        window.contentView = content

        let nameLabel = Self.makeLabel(
            "Name",
            frame: NSRect(x: 20, y: 293, width: 55, height: 18),
            alignment: .right
        )
        content.addSubview(nameLabel)

        nameField.font = .systemFont(ofSize: 13)
        nameField.placeholderString = "e.g. 15-inch MacBook Pro"
        nameField.bezelStyle = .roundedBezel
        nameField.frame = NSRect(x: 85, y: 290, width: 245, height: 24)
        nameField.stringValue = name
        nameField.setAccessibilityLabel("Custom resolution name")
        nameField.delegate = self
        content.addSubview(nameField)

        let widthLabel = Self.makeLabel(
            "Width",
            frame: NSRect(x: 20, y: 257, width: 55, height: 18),
            alignment: .right
        )
        content.addSubview(widthLabel)

        Self.configureNumberField(widthField)
        widthField.frame = NSRect(x: 85, y: 254, width: 160, height: 24)
        widthField.stringValue = "\(width)"
        widthField.placeholderString = "2880"
        widthField.setAccessibilityLabel("Width in client pixels")
        widthField.delegate = self
        content.addSubview(widthField)

        let widthUnit = Self.makeSecondaryLabel(
            "px",
            frame: NSRect(x: 253, y: 258, width: 20, height: 16)
        )
        content.addSubview(widthUnit)

        let heightLabel = Self.makeLabel(
            "Height",
            frame: NSRect(x: 20, y: 225, width: 55, height: 18),
            alignment: .right
        )
        content.addSubview(heightLabel)

        Self.configureNumberField(heightField)
        heightField.frame = NSRect(x: 85, y: 222, width: 160, height: 24)
        heightField.stringValue = "\(height)"
        heightField.placeholderString = "1800"
        heightField.setAccessibilityLabel("Height in client pixels")
        heightField.delegate = self
        content.addSubview(heightField)

        let heightUnit = Self.makeSecondaryLabel(
            "px",
            frame: NSRect(x: 253, y: 226, width: 20, height: 16)
        )
        content.addSubview(heightUnit)

        let scaleLabel = Self.makeLabel(
            "Scale",
            frame: NSRect(x: 20, y: 192, width: 55, height: 18),
            alignment: .right
        )
        content.addSubview(scaleLabel)

        hiDPICheckbox.frame = NSRect(x: 85, y: 191, width: 160, height: 20)
        hiDPICheckbox.font = .systemFont(ofSize: 13)
        hiDPICheckbox.state = hiDPI ? .on : .off
        hiDPICheckbox.target = self
        hiDPICheckbox.action = #selector(scaleToggled)
        hiDPICheckbox.toolTip =
            "Keep the client pixel count and render the desktop at half the point size"
        content.addSubview(hiDPICheckbox)

        previewLabel.frame = NSRect(x: 20, y: 162, width: 340, height: 18)
        previewLabel.font = .systemFont(ofSize: 11)
        previewLabel.textColor = .secondaryLabelColor
        previewLabel.lineBreakMode = .byTruncatingTail
        content.addSubview(previewLabel)

        let hint = NSTextField(
            wrappingLabelWithString:
                "Name labels this resolution. Width/height are client pixels;\n" +
                "HiDPI keeps those pixels and renders a half-sized desktop."
        )
        hint.frame = NSRect(x: 20, y: 126, width: 340, height: 30)
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        content.addSubview(hint)

        errorLabel.frame = NSRect(x: 20, y: 94, width: 340, height: 18)
        errorLabel.font = .systemFont(ofSize: 11)
        errorLabel.textColor = .systemRed
        errorLabel.cell?.lineBreakMode = .byTruncatingTail
        content.addSubview(errorLabel)

        let cancelButton = NSButton(
            title: "Cancel",
            target: self,
            action: #selector(cancelTapped)
        )
        cancelButton.frame = NSRect(x: 188, y: 24, width: 80, height: 32)
        cancelButton.bezelStyle = .rounded
        cancelButton.keyEquivalent = "\u{1b}"
        content.addSubview(cancelButton)

        let createButton = NSButton(
            title: editing == nil ? "Create" : "Save",
            target: self,
            action: #selector(createTapped)
        )
        createButton.frame = NSRect(x: 278, y: 24, width: 82, height: 32)
        createButton.bezelStyle = .rounded
        createButton.keyEquivalent = "\r"
        content.addSubview(createButton)
        window.defaultButtonCell = createButton.cell as? NSButtonCell

        updatePreview()
    }

    convenience init(editing definition: CustomResolutionDefinition) {
        self.init(
            mode: .edit(definition),
            initialName: definition.name,
            initialWidth: definition.width,
            initialHeight: definition.height
        )
    }

    /// Shows the dialog modally. Returns nil when the user cancels or closes it.
    func run() -> CustomResolutionDefinition? {
        isModal = true
        NSApp.activate(ignoringOtherApps: true)
        window.center()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(nameField)
        nameField.selectText(nil)
        updatePreview()
        NSApp.runModal(for: window)
        isModal = false
        window.orderOut(nil)
        return result
    }

    @objc private func createTapped() {
        let name = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !name.isEmpty else {
            fail("Enter a name for this resolution.")
            return
        }
        guard name.count <= CustomResolutionDefinition.maximumNameLength else {
            fail("Name must be at most \(CustomResolutionDefinition.maximumNameLength) characters.")
            return
        }

        let editingID: String?
        switch mode {
        case .create:
            editingID = nil
        case .edit(let definition):
            editingID = definition.id
        }

        guard !CustomResolutionStore.nameExists(name, excluding: editingID) else {
            fail("A custom resolution named “\(name)” already exists.")
            return
        }

        switch CustomResolution.validate(
            widthText: widthField.stringValue,
            heightText: heightField.stringValue,
            hiDPI: hiDPICheckbox.state == .on
        ) {
        case .success(let size):
            errorLabel.stringValue = ""
            result = CustomResolutionDefinition(
                id: editingID ?? UUID().uuidString,
                name: name,
                width: size.width,
                height: size.height,
                hiDPI: size.hiDPI
            )
            NSApp.stopModal(withCode: .OK)

        case .failure(let error):
            fail(error.localizedDescription)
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

    private func fail(_ message: String) {
        errorLabel.stringValue = message
        updatePreview()
        NSSound.beep()
    }

    /// Reflects what will be created while the user types. Invalid input keeps
    /// the dialog open and is reported precisely only when Create/Save is
    /// pressed, so typing "2" does not flash a red error on every keystroke.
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
                        "HiDPI needs at least " +
                        "\(CustomResolution.hiDPIMinimumWidth)×\(CustomResolution.hiDPIMinimumHeight) px"
                } else {
                    previewLabel.stringValue =
                        "1× needs at least " +
                        "\(CustomResolution.minimumWidth)×\(CustomResolution.minimumHeight) px"
                }
            case .hiDPIRequiresEvenSize:
                previewLabel.stringValue = "HiDPI needs an even width and height"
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

    private static func configureNumberField(_ field: NSTextField) {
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
