import AppKit

/// What the preview sheet and the framing sheet share: one wallpaper playing
/// on a stage in the shape of a display. Nothing here changes the desktop.
@MainActor
class WallpaperStageModel: ObservableObject {
    /// A display the wallpaper can be shown for and applied to.
    struct Target: Identifiable, Hashable {
        let id: CGDirectDisplayID
        let name: String
        let size: CGSize
        let visibleFraction: CGRect
        let scale: CGFloat

        static func current() -> [Target] {
            NSScreen.screens.compactMap { screen in
                guard let id = screen.displayID else { return nil }
                return Target(id: id, name: screen.localizedName, size: screen.frame.size,
                              visibleFraction: WallpaperPreviewLayout.visibleFraction(
                                screenFrame: screen.frame, visibleFrame: screen.visibleFrame),
                              scale: screen.backingScaleFactor)
            }
        }
    }

    typealias StageFactory = (_ url: URL, _ scaling: WallpaperScaling, _ framing: WallpaperFraming,
                              _ useMetal: Bool, _ autoplay: Bool) -> WallpaperPreviewStaging
    typealias StillLoader = (_ url: URL) async -> SendableImage?
    typealias StillCache = (_ url: URL) -> NSImage?
    typealias Scheduler = (_ delay: TimeInterval, _ work: @escaping () -> Void) -> Void

    nonisolated static let defaultStage: StageFactory = {
        WallpaperPreviewStage(url: $0, scaling: $1, framing: $2, useMetal: $3, autoplay: $4)
    }
    nonisolated static let defaultCachedStill: StillCache = { ThumbnailCache.shared.cachedThumbnail(for: $0) }
    nonisolated static let defaultStill: StillLoader = { await ThumbnailCache.shared.thumbnail(for: $0) }
    nonisolated static let defaultScheduler: Scheduler = { delay, work in
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { work() }
    }

    /// How long a closing sheet keeps its stage. The sheet fades out in about
    /// a quarter of a second; the player ends after that, out of sight.
    static let closeDelay: TimeInterval = 0.5

    let wallpaper: Wallpaper
    let targets: [Target]
    /// Whether the stage draws with the Metal renderer.
    let usesMetal: Bool
    @Published var targetID: CGDirectDisplayID
    @Published private(set) var isPlaying = false
    @Published private(set) var stage: WallpaperPreviewStaging?
    /// True once the stage has drawn the video's first frame.
    @Published private(set) var hasFirstFrame = false
    /// A still of the wallpaper, shown until the first frame (#395). A
    /// thumbnail already in memory is there from the start, so the sheet
    /// never opens on an empty stage; otherwise one is loaded.
    @Published private(set) var still: NSImage?
    private(set) var isClosing = false
    private var resumeWhenShown = false
    private let makeStage: StageFactory
    private let loadStill: StillLoader
    private let schedule: Scheduler

    /// - Parameter usesMetal: nil reads the renderer setting.
    init(wallpaper: Wallpaper, targets: [Target], usesMetal: Bool?, makeStage: @escaping StageFactory,
         cachedStill: StillCache, loadStill: @escaping StillLoader, schedule: @escaping Scheduler) {
        self.wallpaper = wallpaper
        self.targets = targets
        self.usesMetal = usesMetal ?? Self.rendererUsesMetal
        self.makeStage = makeStage
        self.loadStill = loadStill
        self.schedule = schedule
        still = cachedStill(wallpaper.url)
        let main = NSScreen.main?.displayID
        targetID = targets.first { $0.id == main }?.id ?? targets.first?.id ?? 0
    }

    static var rendererUsesMetal: Bool {
        WallpaperManager.shared.useMetalRenderer && MetalVideoRenderer.isSupported
    }

    var target: Target? { targets.first { $0.id == targetID } }

    /// How the stage draws the video, and the still before it.
    var stageScaling: WallpaperScaling { .fill }
    var stageFraming: WallpaperFraming { .standard }

    func start(autoplay: Bool) {
        guard stage == nil, !isClosing else { return }
        let stage = makeStage(wallpaper.url, stageScaling, stageFraming, usesMetal, autoplay)
        stage.onFirstFrame = { [weak self] in self?.hasFirstFrame = true }
        self.stage = stage
        isPlaying = stage.isPlaying
        guard still == nil else { return }
        Task { [weak self, loadStill, url = wallpaper.url] in
            let image = await loadStill(url)?.image
            guard let self, !self.hasFirstFrame else { return }
            self.still = image
        }
    }

    func togglePlayback() {
        guard let stage, !isClosing else { return }
        if stage.isPlaying { stage.pause() } else { stage.play() }
        isPlaying = stage.isPlaying
    }

    /// The window was hidden or minimized: nothing is watching the stage.
    func suspend() {
        guard let stage, !isClosing, stage.isPlaying else { return }
        resumeWhenShown = true
        stage.pause()
        isPlaying = false
    }

    func resume() {
        guard let stage, !isClosing, resumeWhenShown else { return }
        resumeWhenShown = false
        stage.play()
        isPlaying = stage.isPlaying
    }

    /// The sheet is going away. It fades out with its view still in it, so
    /// nothing the view shows changes from here on: the stage keeps its
    /// picture and `isPlaying` its value. The player ends once the fade is
    /// over (#395). Safe to call more than once.
    func close() {
        guard !isClosing else { return }
        isClosing = true
        guard let stage else { return }
        schedule(Self.closeDelay) { stage.stop() }
    }
}
