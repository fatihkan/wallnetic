import AppKit
import AVFoundation

/// Draft framing of one Library video, edited in the framing sheet (#419).
/// Only the sheet's stage shows the draft; `save` stores it, and the desktop
/// follows the store.
@MainActor
final class WallpaperFramingModel: WallpaperStageModel {
    enum State: Equatable {
        case loading
        case ready
        case failed(String)
    }

    enum Axis { case horizontal, vertical }

    typealias SizeLoader = (_ url: URL) async -> CGSize?

    @Published private(set) var state: State
    @Published private(set) var error: String?
    @Published private(set) var draft: WallpaperFraming {
        didSet { stage?.setFraming(draft) }
    }
    private let saved: WallpaperFraming
    private let fingerprint: VideoFileFingerprint?
    private var videoSize: CGSize = .zero
    private let store: WallpaperFramingStore
    private let isInLibrary: (URL) -> Bool
    private let loadVideoSize: SizeLoader
    /// How much of the gesture under way has been applied.
    private var dragged: CGSize = .zero
    private var magnified: Double = 1

    /// An axis that can move the picture by less than this share of it is
    /// treated as having no room: the move could not be seen.
    private static let minimumRoom = 0.005

    /// - Parameters:
    ///   - usesMetal: nil reads the renderer setting.
    ///   - shownOn: the displays showing this wallpaper; nil asks the desktop.
    init(wallpaper: Wallpaper, targets: [Target] = Target.current(), usesMetal: Bool? = nil,
         store: WallpaperFramingStore = .shared,
         shownOn: Set<CGDirectDisplayID>? = nil,
         isInLibrary: @escaping (URL) -> Bool = { url in
             WallpaperManager.shared.wallpapers.contains { $0.url.standardizedFileURL == url.standardizedFileURL }
         },
         loadVideoSize: @escaping SizeLoader = WallpaperFramingModel.displaySize,
         makeStage: @escaping StageFactory = WallpaperStageModel.defaultStage,
         cachedStill: StillCache = WallpaperStageModel.defaultCachedStill,
         loadStill: @escaping StillLoader = WallpaperStageModel.defaultStill,
         schedule: @escaping Scheduler = WallpaperStageModel.defaultScheduler) {
        self.store = store
        self.isInLibrary = isInLibrary
        self.loadVideoSize = loadVideoSize
        saved = store.framing(for: wallpaper.url)
        draft = saved
        fingerprint = VideoFileFingerprint(fileAt: wallpaper.url)
        state = fingerprint == nil ? Self.unreadable : .loading
        super.init(wallpaper: wallpaper, targets: targets, usesMetal: usesMetal, makeStage: makeStage,
                   cachedStill: cachedStill, loadStill: loadStill, schedule: schedule)
        // The main display, unless the wallpaper is only on others.
        let showing = shownOn ?? Self.displaysShowing(wallpaper.url)
        if !showing.contains(targetID), let other = targets.first(where: { showing.contains($0.id) }) {
            targetID = other.id
        }
    }

    /// Fit with Blurred Backdrop shows the whole picture, so there is nothing
    /// to frame. Only the Metal renderer draws it; AVPlayer always fills.
    static func isAvailable(scaling: WallpaperScaling, usesMetal: @autoclosure () -> Bool) -> Bool {
        scaling == .fill || !usesMetal()
    }

    override var stageFraming: WallpaperFraming { draft }

    override func start(autoplay: Bool) {
        guard fingerprint != nil else { return }
        super.start(autoplay: autoplay)
    }

    /// Reads the video's shape, which the positions are worked out from.
    func load() async {
        guard state == .loading else { return }
        guard let size = await loadVideoSize(wallpaper.url), size.width > 0, size.height > 0 else {
            state = Self.unreadable
            return
        }
        videoSize = size
        state = .ready
    }

    // MARK: - Zoom and position

    private var canEdit: Bool { state == .ready && !isClosing }

    func setZoom(_ zoom: Double) {
        guard canEdit, zoom.isFinite, zoom != draft.zoom else { return }
        edit(WallpaperFraming(zoom: zoom, anchorX: draft.anchorX, anchorY: draft.anchorY))
    }

    /// The centre of the picture on screen along `axis`, and the centres that
    /// can be reached on the chosen display before the picture's edge stops
    /// the move. Nil when the picture cannot move that way.
    private func reach(_ axis: Axis) -> (centre: Double, low: Double, high: Double)? {
        guard state == .ready, let target else { return nil }
        let shown = WallpaperAspectFill.textureRect(videoSize: videoSize, viewSize: target.size, framing: draft)
        let length = Double(axis == .horizontal ? shown.width : shown.height)
        guard 1 - length > Self.minimumRoom else { return nil }
        return (Double(axis == .horizontal ? shown.midX : shown.midY), length / 2, 1 - length / 2)
    }

    func canMove(_ axis: Axis) -> Bool { reach(axis) != nil }

    /// Where the picture stands between its two edges: 0 shows its left or
    /// top edge, 1 its right or bottom edge.
    func position(_ axis: Axis) -> Double {
        guard let reach = reach(axis) else { return 0.5 }
        return min(max((reach.centre - reach.low) / (reach.high - reach.low), 0), 1)
    }

    func setPosition(_ position: Double, _ axis: Axis) {
        // A slider can report the value it was given. That is not an edit,
        // and must not replace an anchor the edge holds back.
        guard canEdit, position.isFinite, abs(position - self.position(axis)) > 1e-6,
              let reach = reach(axis) else { return }
        move(axis, to: reach.low + position * (reach.high - reach.low))
    }

    /// Moves the picture with the pointer. `translation` is the whole drag so
    /// far, in points with y pointing down. Each step starts from what is on
    /// screen, so after pulling past an edge the way back moves at once.
    func drag(to translation: CGSize, stageSize: CGSize) {
        let step = CGSize(width: translation.width - dragged.width, height: translation.height - dragged.height)
        dragged = translation
        guard canEdit, let target, stageSize.width > 0, stageSize.height > 0 else { return }
        let shown = WallpaperAspectFill.textureRect(videoSize: videoSize, viewSize: target.size, framing: draft)
        // Pulling the picture right shows more of its left side.
        move(.horizontal, by: -step.width / stageSize.width * shown.width)
        move(.vertical, by: -step.height / stageSize.height * shown.height)
    }

    func endDrag() { dragged = .zero }

    /// Zooms with a pinch. `magnification` is the whole pinch so far; travel
    /// past the zoom's limits is dropped, as in `drag`.
    func pinch(to magnification: Double) {
        guard magnification.isFinite, magnification > 0 else { return }
        let step = magnification / magnified
        magnified = magnification
        setZoom(WallpaperFraming(zoom: draft.zoom * step).zoom)
    }

    func endPinch() { magnified = 1 }

    private func move(_ axis: Axis, by distance: Double) {
        guard distance != 0, let reach = reach(axis) else { return }
        move(axis, to: reach.centre + distance)
    }

    /// Changes one axis only: the other keeps its stored anchor, which can
    /// lie beyond what this display reaches.
    private func move(_ axis: Axis, to centre: Double) {
        guard let reach = reach(axis) else { return }
        let centre = min(max(centre, reach.low), reach.high)
        guard centre != reach.centre else { return }
        edit(WallpaperFraming(zoom: draft.zoom,
                              anchorX: axis == .horizontal ? centre : draft.anchorX,
                              anchorY: axis == .vertical ? centre : draft.anchorY))
    }

    private func edit(_ framing: WallpaperFraming) {
        guard framing != draft else { return }
        error = nil
        draft = framing
    }

    // MARK: - Reset and save

    var canReset: Bool { state == .ready && draft != .standard }

    func reset() {
        guard canEdit else { return }
        edit(.standard)
    }

    /// Stores the draft and returns true. Stores nothing, and says why, when
    /// the item left the Library or its file changed while the sheet was open.
    func save() -> Bool {
        guard state == .ready else { return false }
        guard draft != saved else { return true }
        let url = wallpaper.url
        guard isInLibrary(url), let current = VideoFileFingerprint(fileAt: url) else {
            error = String(localized: "This video is no longer in the Library, so nothing was saved.")
            return false
        }
        guard current == fingerprint else {
            error = String(localized: "This video's file changed while the editor was open, so nothing was saved.")
            return false
        }
        store.setFraming(draft, for: url)
        return true
    }

    // MARK: - Defaults

    private static var unreadable: State {
        .failed(String(localized: "The video file is missing or cannot be read."))
    }

    private static func displaysShowing(_ url: URL) -> Set<CGDirectDisplayID> {
        let shown = NSScreen.screens.filter {
            WallpaperManager.shared.wallpaper(for: $0)?.url.standardizedFileURL == url.standardizedFileURL
        }
        return Set(shown.compactMap(\.displayID))
    }

    nonisolated static func displaySize(of url: URL) async -> CGSize? {
        guard let track = try? await AVURLAsset(url: url).loadTracks(withMediaType: .video).first else { return nil }
        return try? await TrimmedVideoAsset.displaySize(of: track)
    }
}
