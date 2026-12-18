import Foundation

/// Bounds and validation for user-entered custom virtual-display resolutions.
///
/// Width and height are always the *client pixels* (the framebuffer the remote
/// client receives). With HiDPI enabled the logical desktop is half that size
/// and the display uses a 2x backing store, so a 2880×1800 client resolution
/// produces a crisp 2880×1800 image with a native-sized 1440×900 desktop.
///
/// The floor is 1024×720 logical. That is also the 1× pixel floor: it keeps the
/// classic 1024-pixel macOS desktop minimum and allows 720p / 1024×768 to be
/// saved as custom sizes. 2× keeps the same logical floor, so its pixel floor is
/// 2048×1440. This allows both 1024×768 and 1280×720 at 1× while rejecting
/// narrower or shorter modes such as 1024×600 and 800×600, where the desktop
/// UI and the menu bar stop fitting reliably. A virtual display that is the
/// only screen at such a size can leave a remote Mac effectively unusable, so
/// ResSwitch refuses to create one.
///
/// 2× also requires even dimensions: the backing store is exactly twice the
/// logical size, and a 1-pixel remainder would mean the display cannot be
/// point-perfect.
enum CustomResolution {
    static let minimumWidth = 1024
    static let minimumHeight = 720
    static let maximumWidth = 7680
    static let maximumHeight = 4320

    /// Pixel floors for 2×: the same logical floors as 1×, doubled.
    static let hiDPIMinimumWidth = minimumWidth * 2
    static let hiDPIMinimumHeight = minimumHeight * 2

    /// Panel density used for point-perfect (1×) custom displays.
    ///
    /// At this non-Retina density macOS considers the requested native mode
    /// the default and brings the display online at the right pixel size from
    /// the start. The previous 163 PPI panel made macOS default to a half-size
    /// scaled mode for a couple of seconds; remote tools (for example UURemote)
    /// could bind their ScreenCaptureKit stream to that low resolution and keep
    /// capturing it even after ResSwitch applied the native mode.
    static let pointPerfectPixelsPerInch = 110.0

    /// Panel density used for custom HiDPI (2×) displays.
    ///
    /// The 163 PPI panel keeps the half-sized point mode above macOS's ~72 DPI
    /// activation floor if the system brings the display up at half size
    /// before the mode helper applies the requested 2× backing mode.
    static let hiDPIPixelsPerInch = 163.0

    /// A validated custom size. `width`/`height` are client pixels; `hiDPI`
    /// selects a 2x backing store with half-sized logical points.
    struct Size: Equatable {
        let width: Int
        let height: Int
        let hiDPI: Bool

        var logicalWidth: Int { hiDPI ? width / 2 : width }
        var logicalHeight: Int { hiDPI ? height / 2 : height }
    }

    enum ValidationError: LocalizedError, Equatable {
        case notAWholeNumber
        case widthTooSmall(hiDPI: Bool)
        case heightTooSmall(hiDPI: Bool)
        case widthTooLarge
        case heightTooLarge
        case hiDPIRequiresEvenSize

        var errorDescription: String? {
            switch self {
            case .notAWholeNumber:
                return "Enter width and height as whole numbers."
            case .widthTooSmall(let hiDPI):
                if hiDPI {
                    return "HiDPI width must be at least \(CustomResolution.hiDPIMinimumWidth) px " +
                        "(\(CustomResolution.minimumWidth) pt)."
                }
                return "Width must be at least \(CustomResolution.minimumWidth) px."
            case .heightTooSmall(let hiDPI):
                if hiDPI {
                    return "HiDPI height must be at least \(CustomResolution.hiDPIMinimumHeight) px " +
                        "(\(CustomResolution.minimumHeight) pt)."
                }
                return "Height must be at least \(CustomResolution.minimumHeight) px (720p)."
            case .widthTooLarge:
                return "Width must be at most \(CustomResolution.maximumWidth) px."
            case .heightTooLarge:
                return "Height must be at most \(CustomResolution.maximumHeight) px."
            case .hiDPIRequiresEvenSize:
                return "HiDPI needs an even width and height (for example 2880×1800)."
            }
        }
    }

    static func validate(
        width: Int,
        height: Int,
        hiDPI: Bool
    ) -> Result<Size, ValidationError> {
        let minimumW = hiDPI ? hiDPIMinimumWidth : minimumWidth
        let minimumH = hiDPI ? hiDPIMinimumHeight : minimumHeight

        if width < minimumW { return .failure(.widthTooSmall(hiDPI: hiDPI)) }
        if height < minimumH { return .failure(.heightTooSmall(hiDPI: hiDPI)) }
        if width > maximumWidth { return .failure(.widthTooLarge) }
        if height > maximumHeight { return .failure(.heightTooLarge) }
        if hiDPI, !width.isMultiple(of: 2) || !height.isMultiple(of: 2) {
            return .failure(.hiDPIRequiresEvenSize)
        }
        return .success(Size(width: width, height: height, hiDPI: hiDPI))
    }

    static func isValid(width: Int, height: Int, hiDPI: Bool) -> Bool {
        if case .success = validate(width: width, height: height, hiDPI: hiDPI) {
            return true
        }
        return false
    }

    static func validate(
        widthText: String,
        heightText: String,
        hiDPI: Bool
    ) -> Result<Size, ValidationError> {
        let widthText = widthText.trimmingCharacters(in: .whitespacesAndNewlines)
        let heightText = heightText.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let width = Int(widthText), let height = Int(heightText) else {
            return .failure(.notAWholeNumber)
        }

        return validate(width: width, height: height, hiDPI: hiDPI)
    }
}
