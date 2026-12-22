import CoreGraphics
import Foundation

/// Both pairs matter. For example 1920×1080 points can describe either
/// a 1080p framebuffer or a 3840×2160 HiDPI framebuffer.
struct DisplayModeSize: Equatable, CustomStringConvertible {
    let width: Int
    let height: Int
    let pixelWidth: Int
    let pixelHeight: Int

    var description: String {
        "\(width)×\(height)pt / \(pixelWidth)×\(pixelHeight)px"
    }
}

extension DisplayModeSize {
    init?(_ output: String) {
        let fields = output.split(whereSeparator: { $0.isWhitespace })
        guard fields.count == 4,
              let width = Int(fields[0]), let height = Int(fields[1]),
              let pixelWidth = Int(fields[2]), let pixelHeight = Int(fields[3]),
              min(width, height, pixelWidth, pixelHeight) > 0 else { return nil }
        self.init(width: width, height: height, pixelWidth: pixelWidth, pixelHeight: pixelHeight)
    }

    init(_ mode: CGDisplayMode) {
        self.init(width: mode.width, height: mode.height,
                  pixelWidth: mode.pixelWidth, pixelHeight: mode.pixelHeight)
    }

    init(_ preset: Preset) {
        self.init(width: preset.logicalWidth, height: preset.logicalHeight,
                  pixelWidth: preset.width, pixelHeight: preset.height)
    }
}

enum DisplayInfo {
    static func onlineIDs() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }

    static func currentMode(_ id: CGDirectDisplayID) -> CGDisplayMode? {
        CGDisplayCopyDisplayMode(id)
    }

    static func modes(_ id: CGDirectDisplayID) -> [CGDisplayMode]? {
        let options = [kCGDisplayShowDuplicateLowResolutionModes as String: true] as CFDictionary
        return CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode]
    }

    static func describe(_ id: CGDirectDisplayID) -> String {
        let bounds = CGDisplayBounds(id)
        let mode = currentMode(id)
        let pixels = mode.map { "\($0.pixelWidth)×\($0.pixelHeight)px" } ?? "?"
        let points = mode.map { "\($0.width)×\($0.height)pt" } ?? "?"
        let hz = mode.map { String(format: "%.0fHz", $0.refreshRate) } ?? "?"
        let main = CGDisplayIsMain(id) > 0 ? " [main]" : ""
        let vendor = String(format: "0x%08x", CGDisplayVendorNumber(id))
        return "#\(id)  \(points)  \(pixels)  \(hz)  origin(\(Int(bounds.origin.x)),\(Int(bounds.origin.y)))  vendor=\(vendor)\(main)"
    }

    static func dump() -> String {
        var lines: [String] = []
        for id in onlineIDs() {
            lines.append(describe(id))
            guard let modes = modes(id) else {
                lines.append("    modes: read failed")
                continue
            }
            let sorted = modes.sorted {
                ($0.pixelWidth, $0.pixelHeight, $0.refreshRate) <
                ($1.pixelWidth, $1.pixelHeight, $1.refreshRate)
            }
            for mode in sorted {
                lines.append(
                    "    \(mode.width)×\(mode.height)pt  " +
                    "\(mode.pixelWidth)×\(mode.pixelHeight)px  " +
                    String(format: "@%.0fHz", mode.refreshRate)
                )
            }
        }
        if lines.isEmpty { lines.append("(no online displays)") }
        return lines.joined(separator: "\n")
    }
}
