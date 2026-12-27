import CoreGraphics

/// Install the available modes once, before the display starts streaming.
/// Calling CGVirtualDisplay.apply again powers the display off and on even
/// though the numeric ID survives. A regular CoreGraphics mode change does
/// not require replacing the list.
struct DisplayModeCatalog {
    let hiDPI: Bool
    let sizes: [CGSize]
    let panelSize: CGSize

    init(selected: Preset, saved: [Preset]) {
        let maxWidth = CustomResolution.maximumWidth / 2
        let maxHeight = CustomResolution.maximumHeight / 2
        // With HiDPI on, a logical size also advertises a backing mode at
        // twice the width and height. Never double a large 1× size past
        // the descriptor bounds or round a custom size with odd dimensions.
        guard selected.logicalWidth <= maxWidth, selected.logicalHeight <= maxHeight else {
            hiDPI = selected.advertisesHiDPI
            sizes = selected.modeSizes
            panelSize = selected.sizeInMillimeters()
            return
        }

        hiDPI = true
        // UU can size its capture surface before the first mode correction.
        // Match an ultrawide desktop's backing pixels from the start. For
        // 3440×1440, CoreGraphics also exposes the 1× mode for 1720×720 @2×.
        // Listing 3440×1440 again would make 6880×2880 the native buffer.
        let pixels = CGSize(width: selected.width, height: selected.height)
        let wideNative = !selected.usesHiDPI && selected.width * 9 > selected.height * 16 &&
            CustomResolution.isValid(width: selected.width, height: selected.height, hiDPI: true)
        var list: [CGSize]
        if wideNative {
            panelSize = CGSize(width: 336, height: 336 * pixels.height / pixels.width)
            list = [CGSize(width: selected.width / 2, height: selected.height / 2)]
        } else {
            // The panel aspect ratio influences which 1× modes are exposed.
            // Starting at 4K keeps both 1080p and ultrawide available at 1×.
            panelSize = CGSize(width: 336, height: 189)
            list = [CGSize(width: 1920, height: 1080)]
        }
        for preset in [selected] + Preset.all + saved {
            let logical = CGSize(width: preset.logicalWidth, height: preset.logicalHeight)
            for size in [logical] + preset.hiDPIExtraSizes {
                guard size.width <= CGFloat(maxWidth), size.height <= CGFloat(maxHeight),
                      !(wideNative && size == pixels), !list.contains(size) else { continue }
                list.append(size)
            }
        }
        sizes = list
    }
}
