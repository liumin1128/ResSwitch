import Foundation

/// Bounds and validation for user-entered custom virtual-display resolutions.
///
/// The floor is 1024×720. The width keeps the classic 1024-pixel macOS
/// desktop minimum, and the height matches the lowest built-in preset (720p).
/// This allows both 1024×768 and 1280×720 while rejecting narrower or shorter
/// modes such as 1024×600 and 800×600, where the desktop UI and the menu bar
/// stop fitting reliably. A virtual display that is the only screen at such a
/// size can leave a remote Mac effectively unusable, so ResSwitch refuses to
/// create one.
enum CustomResolution {
    static let minimumWidth = 1024
    static let minimumHeight = 720
    static let maximumWidth = 7680
    static let maximumHeight = 4320

    /// Panel density used for custom point-perfect displays.
    ///
    /// This is the same 27-inch 4K density used by the 4K preset. If macOS
    /// decides to bring the display up at half size first, that mode is still
    /// about 81 DPI, above the ~72 DPI activation floor. The requested 1× mode
    /// is applied by the mode helper afterwards, like the built-in 4K/5K
    /// presets.
    static let panelPixelsPerInch = 163.0

    enum ValidationError: LocalizedError, Equatable {
        case notAWholeNumber
        case widthTooSmall
        case heightTooSmall
        case widthTooLarge
        case heightTooLarge

        var errorDescription: String? {
            switch self {
            case .notAWholeNumber:
                return "Enter width and height as whole numbers."
            case .widthTooSmall:
                return "Width must be at least \(CustomResolution.minimumWidth) px."
            case .heightTooSmall:
                return "Height must be at least \(CustomResolution.minimumHeight) px (720p)."
            case .widthTooLarge:
                return "Width must be at most \(CustomResolution.maximumWidth) px."
            case .heightTooLarge:
                return "Height must be at most \(CustomResolution.maximumHeight) px."
            }
        }
    }

    static func validate(width: Int, height: Int) -> Result<Void, ValidationError> {
        if width < minimumWidth { return .failure(.widthTooSmall) }
        if height < minimumHeight { return .failure(.heightTooSmall) }
        if width > maximumWidth { return .failure(.widthTooLarge) }
        if height > maximumHeight { return .failure(.heightTooLarge) }
        return .success(())
    }

    static func isValid(width: Int, height: Int) -> Bool {
        if case .success = validate(width: width, height: height) {
            return true
        }
        return false
    }

    static func validate(
        widthText: String,
        heightText: String
    ) -> Result<(width: Int, height: Int), ValidationError> {
        let widthText = widthText.trimmingCharacters(in: .whitespacesAndNewlines)
        let heightText = heightText.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let width = Int(widthText), let height = Int(heightText) else {
            return .failure(.notAWholeNumber)
        }

        switch validate(width: width, height: height) {
        case .success:
            return .success((width, height))
        case .failure(let error):
            return .failure(error)
        }
    }
}
