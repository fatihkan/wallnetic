import CoreGraphics
import Foundation

/// The still picture a display needs for the video it plays. Two displays
/// whose stills have the same `fileName` share one file.
struct SystemWallpaperStill: Equatable {
    let video: URL
    /// A trimmed video's still comes from inside its loop range.
    let trim: PlaybackTrim?
    /// The standard framing means the whole picture, which macOS scales to
    /// fill any display. Another framing crops the still for one display.
    let framing: WallpaperFraming
    /// The display in pixels, or zero for the whole picture.
    let displaySize: CGSize

    /// - Parameter usesMetal: AVPlayer always fills, so it uses the framing
    ///   whatever the scaling. Metal ignores it in Fit with Blurred Backdrop.
    @MainActor
    init(video: URL, trim: PlaybackTrim?, framing: WallpaperFraming, scaling: WallpaperScaling,
         usesMetal: Bool, displaySize: CGSize) {
        let isFramed = framing != .standard && displaySize.width > 0 && displaySize.height > 0
            && WallpaperFramingModel.isAvailable(scaling: scaling, usesMetal: usesMetal)
        self.video = video
        self.trim = trim
        self.framing = isFramed ? framing : .standard
        self.displaySize = isFramed ? displaySize : .zero
    }

    var fileName: String {
        SystemWallpaperSync.frameFileName(for: video, trim: trim, framing: framing, displaySize: displaySize)
    }

    /// Splits displays by the still each needs, in the order given.
    static func group<Display>(
        _ displays: [Display], by still: (Display) -> SystemWallpaperStill
    ) -> [(still: SystemWallpaperStill, displays: [Display])] {
        var groups: [(still: SystemWallpaperStill, displays: [Display])] = []
        for display in displays {
            let needed = still(display)
            if let index = groups.firstIndex(where: { $0.still.fileName == needed.fileName }) {
                groups[index].displays.append(display)
            } else {
                groups.append((needed, [display]))
            }
        }
        return groups
    }

    // MARK: - Crop

    /// The size to extract the whole picture at so that its crop has the
    /// display's pixels, never larger than the video itself.
    func extractionSize(videoSize: CGSize) -> CGSize {
        let shown = WallpaperAspectFill.textureRect(videoSize: videoSize, viewSize: displaySize, framing: framing)
        return CGSize(width: min((displaySize.width / shown.width).rounded(.up), videoSize.width),
                      height: min((displaySize.height / shown.height).rounded(.up), videoSize.height))
    }

    /// The part of an extracted picture the display shows, in whole pixels
    /// from its top-left corner.
    func cropRect(imageSize: CGSize) -> CGRect {
        let shown = WallpaperAspectFill.textureRect(videoSize: imageSize, viewSize: displaySize, framing: framing)
        let width = min(max((shown.width * imageSize.width).rounded(), 1), imageSize.width)
        let height = min(max((shown.height * imageSize.height).rounded(), 1), imageSize.height)
        return CGRect(x: min((shown.minX * imageSize.width).rounded(), imageSize.width - width),
                      y: min((shown.minY * imageSize.height).rounded(), imageSize.height - height),
                      width: width, height: height)
    }
}

/// Which still each display asked for last, and which are being extracted.
struct SystemWallpaperStillRequests {
    /// The still each display asked for last. A finished extraction applies
    /// only to displays that still want it.
    private(set) var requested: [CGDirectDisplayID: URL] = [:]
    /// Extractions in flight, by still file, with the displays waiting for
    /// each. A later request for the same still joins them instead of
    /// starting a second extraction (slideshow, per-Space switching, two
    /// displays showing one video).
    private var inFlight: [URL: Set<CGDirectDisplayID>] = [:]

    mutating func request(_ frame: URL, for displays: [CGDirectDisplayID]) {
        for id in displays { requested[id] = frame }
    }

    /// False when the still is already being extracted; the displays then
    /// wait for that extraction.
    mutating func beginExtraction(of frame: URL, for displays: [CGDirectDisplayID]) -> Bool {
        let isNew = inFlight[frame] == nil
        inFlight[frame, default: []].formUnion(displays)
        return isNew
    }

    /// The displays to apply a finished still to. One that asked for another
    /// still meanwhile (a newer range, framing or wallpaper) keeps that one.
    mutating func finishExtraction(of frame: URL) -> Set<CGDirectDisplayID> {
        (inFlight.removeValue(forKey: frame) ?? []).filter { requested[$0] == frame }
    }

    mutating func forgetRequests() { requested.removeAll() }
}
