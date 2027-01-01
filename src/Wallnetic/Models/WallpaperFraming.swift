import Foundation

/// Which part of a wallpaper's picture stays on screen in Fill (#419): how
/// far it is zoomed in, and the point of the picture to centre on. One
/// framing serves every display; each display crops to its own shape around
/// the point. Values are always finite and in range, also when decoded.
struct WallpaperFraming: Equatable {
    static let zoomRange: ClosedRange<Double> = 1...3
    /// Today's centred Fill crop.
    static let standard = WallpaperFraming()

    /// 1 shows as much of the picture as Fill can; 3 shows a third of that
    /// in each direction.
    let zoom: Double
    /// The point of the whole picture to centre on, as a share of its width
    /// and height from the top-left corner. A point too close to an edge to
    /// be centred is shown as near the centre as the picture's edge allows.
    let anchorX: Double
    let anchorY: Double

    init(zoom: Double = 1, anchorX: Double = 0.5, anchorY: Double = 0.5) {
        self.zoom = Self.sanitized(zoom, in: Self.zoomRange, fallback: 1)
        self.anchorX = Self.sanitized(anchorX, in: 0...1, fallback: 0.5)
        self.anchorY = Self.sanitized(anchorY, in: 0...1, fallback: 0.5)
    }

    private static func sanitized(_ value: Double, in range: ClosedRange<Double>, fallback: Double) -> Double {
        guard value.isFinite else { return fallback }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}

extension WallpaperFraming: Codable {
    private enum CodingKeys: String, CodingKey { case zoom, anchorX, anchorY }

    /// Never throws: a missing or unreadable value takes its default, so one
    /// damaged entry cannot lose the other wallpapers' framings.
    init(from decoder: Decoder) {
        let values = try? decoder.container(keyedBy: CodingKeys.self)
        func value(_ key: CodingKeys) -> Double? { try? values?.decode(Double.self, forKey: key) }
        self.init(zoom: value(.zoom) ?? 1, anchorX: value(.anchorX) ?? 0.5, anchorY: value(.anchorY) ?? 0.5)
    }
}
