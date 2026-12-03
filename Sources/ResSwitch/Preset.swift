import CoreGraphics
import Foundation

/// How a preset maps client pixels onto logical desktop points.
enum ScaleMode: String {
    /// One desktop point per physical pixel. The remote client receives an
    /// exact 1:1 image; UI is as small as it would be on the equivalent
    /// physical monitor running at 1x.
    case pointPerfect

    /// 2x rendering for the presets that benefit from it (4K, iPad, the
    /// MacBook Pro panels). The framebuffer is still the full client pixel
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
    /// presets use a large 110 PPI panel; custom sizes use a higher density so
    /// a possible half-size default mode still clears macOS's activation floor.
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

    /// The scale this preset always uses. Built-in 4K/5K/iPad/MacBook Pro
    /// presets default to 2×; 720p/1080p/2K/Ultrawide default to 1×. Saved
    /// custom definitions carry their own saved scale.
    var scaleMode: ScaleMode {
        fixedScaleMode ?? (supportsHiDPI ? .hiDPI : .pointPerfect)
    }

    var usesHiDPI: Bool { scaleMode == .hiDPI }

    var logicalWidth: Int { usesHiDPI ? width / 2 : width }

    var logicalHeight: Int { usesHiDPI ? height / 2 : height }

    /// Sizes passed to the virtual display. The first entry is the preset's own
    /// logical size and the one macOS selects by default. HiDPI presets may add
    /// smaller "looks like" sizes for UI-scale adjustment.
    var modeSizes: [CGSize] {
        let base = CGSize(width: logicalWidth, height: logicalHeight)
        guard usesHiDPI else { return [base] }
        return [base] + hiDPIExtraSizes
    }

    var pixelLabel: String { "\(width)×\(height)" }

    var menuTitle: String { "\(name) · \(pixelLabel)" }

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

    /// A virtual display must not be reported as a comically small monitor.
    /// Point-perfect mode normally declares a large panel (110 PPI) so macOS
    /// does not mistake a high-resolution mode for a Retina display and
    /// silently pick a half-sized "looks like" mode. Custom sizes use a
    /// 163 PPI panel instead: if macOS does bring them up at half size first,
    /// that mode is still ~81 DPI, above the ~72 DPI activation floor, and the
    /// requested 1× mode is applied explicitly afterwards. HiDPI mode declares
    /// the preset's real density (27" 4K/5K, 12.9" iPad) so macOS picks the
    /// intended 2x mode. A minimum area of 200 cm² avoids a macOS 26
    /// online-detection quirk.
    func sizeInMillimeters() -> CGSize {
        let ppi = usesHiDPI ? hiDPIPixelsPerInch : pointPerfectPixelsPerInch
        var w = Double(width) / ppi * 25.4
        var h = Double(height) / ppi * 25.4

        // macOS 26/27 always picks 1920×1080 as the "default" mode of a
        // 3840-pixel-wide 1x virtual display, whatever physical size we
        // declare. If the panel is so wide that this auto-selected mode falls
        // below macOS's 72 DPI activation floor, WindowServer never brings the
        // display online at all (4K at 110 PPI is a 35" panel: 1920 px on it
        // is 55 DPI, and the display stays inactive forever). Cap the declared
        // width of 4K-class 1x panels; the requested mode is then applied
        // explicitly after the display is online.
        if !usesHiDPI, width >= 3840 {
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
        // 1280×720, 1x — lowest resolution option
        Preset(id: "720p", name: "720p", width: 1280, height: 720, supportsHiDPI: false, hiDPIPixelsPerInch: 110),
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
        // iPad Pro 12.9" 2018; 2x mode looks like 1366×1024
        Preset(id: "ipad", name: "iPad Pro 2018", width: 2732, height: 2048, supportsHiDPI: true, hiDPIPixelsPerInch: 264),
        // MacBook Pro 15" 2016–2019; 2880×1800 native, 2x mode looks like
        // 1440×900, which is the panel's default "looks like" size. This is
        // the preset a 15" MacBook Pro remote client needs for 1:1 pixels,
        // because 1x would make the UI tiny on a ~220 PPI panel.
        Preset(
            id: "mbp15",
            name: "MacBook Pro 15″",
            width: 2880,
            height: 1800,
            supportsHiDPI: true,
            hiDPIPixelsPerInch: 220.5
        ),
        // MacBook Pro 16" 2021 (M1 Pro/Max); 2x mode looks like 1728×1117
        Preset(id: "mbp16", name: "MacBook Pro 16″", width: 3456, height: 2234, supportsHiDPI: true, hiDPIPixelsPerInch: 254),
        // 34" 3440×1440, 1x
        Preset(id: "3440", name: "Ultrawide", width: 3440, height: 1440, supportsHiDPI: false, hiDPIPixelsPerInch: 110)
    ]

    /// The default preset is 1080p even though 720p is listed first as the
    /// lowest-resolution option.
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
            hiDPIPixelsPerInch: CustomResolution.panelPixelsPerInch,
            pointPerfectPixelsPerInch: CustomResolution.panelPixelsPerInch,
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
            hiDPIPixelsPerInch: CustomResolution.panelPixelsPerInch,
            pointPerfectPixelsPerInch: CustomResolution.panelPixelsPerInch,
            hiDPIExtraSizes: [],
            customKey: definition.id,
            fixedScaleMode: definition.hiDPI ? .hiDPI : .pointPerfect
        )
    }

    static func preset(id: String) -> Preset? {
        all.first { $0.id == id }
    }
}
