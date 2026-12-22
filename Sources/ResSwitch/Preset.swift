import CoreGraphics
import Foundation

/// How a preset maps client pixels onto logical desktop points.
enum ScaleMode: String {
    /// One desktop point per physical pixel. The remote client receives an
    /// exact 1:1 image; UI is as small as it would be on the equivalent
    /// physical monitor running at 1x.
    case pointPerfect

    /// 2x rendering for presets/definitions that benefit from it (4K, 5K,
    /// custom HiDPI sizes). The framebuffer is still the full client pixel
    /// size (1:1), but the logical desktop is half the pixel size, so UI is
    /// native-sized.
    case hiDPI
}

/// A client-resolution preset.
///
/// `width`/`height` are always the *physical pixels* the remote client expects.
/// In point-perfect mode the logical desktop is the same size. In HiDPI mode
/// supported presets use a half-sized logical desktop with a 2x backing store.
struct Preset: Identifiable, Hashable {
    let id: String
    let name: String
    let width: Int
    let height: Int
    /// Whether a built-in preset prefers 2x. Custom definitions set
    /// `fixedScaleMode` instead.
    let supportsHiDPI: Bool
    /// Real-world density for the HiDPI mode, used so macOS picks the intended
    /// default mode. Point-perfect mode uses `pointPerfectPixelsPerInch` below.
    let hiDPIPixelsPerInch: Double
    /// Panel density used when this preset runs point-perfect (1×). Built-in
    /// and custom presets normally declare non-Retina panels at 110 PPI.
    var pointPerfectPixelsPerInch: Double = 110
    /// Additional "looks like" sizes offered by the HiDPI virtual display, so
    /// the user can adjust the UI scale from System Settings like on a native
    /// panel. Each size is a logical point size backed at 2x; all of them must
    /// fit inside `width` × `height` physical pixels.
    var hiDPIExtraSizes: [CGSize] = []
    /// Stable ID of a saved custom resolution. Nil for built-in presets and for
    /// the unnamed custom preset used by the CLI self-test.
    var customKey: String? = nil
    /// The scale a custom definition always uses. Nil for built-in presets,
    /// which derive it from `supportsHiDPI`.
    var fixedScaleMode: ScaleMode? = nil

    /// The scale this preset always uses. Built-in 4K/5K presets default to
    /// 2×; 1080p/2K/Ultrawide default to 1×. Saved custom definitions carry
    /// their own saved scale.
    var scaleMode: ScaleMode {
        fixedScaleMode ?? (supportsHiDPI ? .hiDPI : .pointPerfect)
    }

    var usesHiDPI: Bool { scaleMode == .hiDPI }

    var logicalWidth: Int { usesHiDPI ? width / 2 : width }

    var logicalHeight: Int { usesHiDPI ? height / 2 : height }

    /// On 4K-class 1× panels WindowServer can start with half as many
    /// pixels in both directions. Advertising 2× also exposes a native 1×
    /// mode on macOS. Start with the full pixel buffer and select the
    /// requested logical size separately. Never round odd dimensions.
    var advertisesHiDPI: Bool {
        usesHiDPI || (width >= 3840 &&
            CustomResolution.isValid(width: width, height: height, hiDPI: true))
    }

    var modeSizes: [CGSize] {
        let base = advertisesHiDPI
            ? CGSize(width: width / 2, height: height / 2)
            : CGSize(width: width, height: height)
        return [base] + (usesHiDPI ? hiDPIExtraSizes : [])
    }

    var pixelLabel: String { "\(width)×\(height)" }

    /// Appends "HiDPI" to menu titles that use the 2× backing mode so the
    /// menu makes it visible; 1× presets keep the shorter title.
    var menuTitle: String {
        usesHiDPI ? "\(name) · \(pixelLabel) · HiDPI" : "\(name) · \(pixelLabel)"
    }

    var isCustom: Bool { customKey != nil || id == Self.customID }

    var displayName: String {
        if customKey != nil {
            return "ResSwitch · \(name)"
        }
        if isCustom {
            return "ResSwitch · Custom \(pixelLabel)"
        }
        return "ResSwitch · \(name)"
    }

    /// Most 1× panels start at their native mode at 110 PPI. When
    /// advertising HiDPI, keep half-size logical points above the activation
    /// floor. A minimum area of 200 cm² avoids a macOS 26 detection quirk.
    func sizeInMillimeters() -> CGSize {
        let ppi = advertisesHiDPI ? hiDPIPixelsPerInch : pointPerfectPixelsPerInch
        var w = Double(width) / ppi * 25.4
        var h = Double(height) / ppi * 25.4

        // For large 1× sizes that cannot advertise an exact 2× mode,
        // keep the scaled startup mode above the activation density floor.
        if !advertisesHiDPI, width >= 3840 {
            let maxOneXPanelWidthMM = 600.0
            if w > maxOneXPanelWidthMM {
                h *= maxOneXPanelWidthMM / w
                w = maxOneXPanelWidthMM
            }
        }

        let areaCM2 = (w / 10.0) * (h / 10.0)
        if areaCM2 < 200.0, areaCM2 > 0 {
            let factor = sqrt(200.0 / areaCM2)
            w *= factor
            h *= factor
        }
        return CGSize(width: w, height: h)
    }

    static let all: [Preset] = [
        // 1920×1080, 1x — default
        Preset(id: "1080p", name: "1080p", width: 1920, height: 1080, supportsHiDPI: false, hiDPIPixelsPerInch: 110),
        // 27" 2560×1440, 1x
        Preset(id: "2k", name: "2K", width: 2560, height: 1440, supportsHiDPI: false, hiDPIPixelsPerInch: 110),
        // 27" 3840×2160; 2x mode looks like 1920×1080
        Preset(
            id: "4k",
            name: "4K",
            width: 3840,
            height: 2160,
            supportsHiDPI: true,
            hiDPIPixelsPerInch: 163,
            hiDPIExtraSizes: [
                CGSize(width: 1680, height: 945),
                CGSize(width: 1600, height: 900),
                CGSize(width: 1440, height: 810),
                CGSize(width: 1280, height: 720)
            ]
        ),
        // 27" 5120×2880; 2x mode looks like 2560×1440
        Preset(id: "5k", name: "5K", width: 5120, height: 2880, supportsHiDPI: true, hiDPIPixelsPerInch: 218),
        // 34" 3440×1440, 1x
        Preset(id: "3440", name: "Ultrawide", width: 3440, height: 1440, supportsHiDPI: false, hiDPIPixelsPerInch: 110)
    ]

    /// 1080p is the default preset.
    static let `default` = preset(id: "1080p")!

    static let customID = "custom"

    /// Creates a custom preset. Returns nil when the requested size is outside
    /// the safe range enforced by `CustomResolution`.
    ///
    /// `hiDPI` fixes the display's scale. There is no global Scale switch any
    /// more; to get the other variant, create a separate custom definition.
    static func custom(width: Int, height: Int, hiDPI: Bool) -> Preset? {
        guard CustomResolution.isValid(width: width, height: height, hiDPI: hiDPI) else {
            return nil
        }
        return Preset(
            id: customID,
            name: "Custom",
            width: width,
            height: height,
            supportsHiDPI: hiDPI,
            hiDPIPixelsPerInch: CustomResolution.hiDPIPixelsPerInch,
            pointPerfectPixelsPerInch: CustomResolution.pointPerfectPixelsPerInch,
            hiDPIExtraSizes: [],
            fixedScaleMode: hiDPI ? .hiDPI : .pointPerfect
        )
    }

    /// Creates a preset from a named, persisted custom resolution.
    ///
    /// `customKey` is the definition's stable ID, so the menu can keep the
    /// checkmark on the same saved entry even after its name or size is edited.
    static func custom(definition: CustomResolutionDefinition) -> Preset? {
        let name = definition.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty,
              name.count <= CustomResolutionDefinition.maximumNameLength,
              CustomResolution.isValid(
                  width: definition.width,
                  height: definition.height,
                  hiDPI: definition.hiDPI
              ) else {
            return nil
        }
        return Preset(
            id: "custom:\(definition.id)",
            name: name,
            width: definition.width,
            height: definition.height,
            supportsHiDPI: definition.hiDPI,
            hiDPIPixelsPerInch: CustomResolution.hiDPIPixelsPerInch,
            pointPerfectPixelsPerInch: CustomResolution.pointPerfectPixelsPerInch,
            hiDPIExtraSizes: [],
            customKey: definition.id,
            fixedScaleMode: definition.hiDPI ? .hiDPI : .pointPerfect
        )
    }

    static func preset(id: String) -> Preset? {
        all.first { $0.id == id }
    }
}
