import SwiftUI
import AppKit

// MARK: - Model

/// State of one wallpaper preview (#349). Nothing here changes the desktop
/// until `apply` runs.
@MainActor
final class WallpaperPreviewModel: ObservableObject {
    /// A display the wallpaper can be previewed for and applied to.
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

    let wallpaper: Wallpaper
    let targets: [Target]
    /// The Scaling choice needs the Metal renderer.
    let offersScaling: Bool
    @Published var targetID: CGDirectDisplayID
    /// A draft: saved with the wallpaper only when it is applied.
    @Published var scaling: WallpaperScaling {
        didSet { stage?.setScaling(scaling) }
    }
    @Published private(set) var isPlaying = false
    @Published private(set) var stage: WallpaperPreviewStaging?
    /// True once the stage has drawn the video's first frame.
    @Published private(set) var hasFirstFrame = false
    /// A still of the wallpaper, shown until the first frame (#395). A
    /// thumbnail already in memory is there from the start, so the sheet
    /// never opens on an empty stage; otherwise one is loaded.
    @Published private(set) var still: NSImage?
    private let savedScaling: WallpaperScaling
    private var resumeWhenShown = false
    private var isClosing = false
    private let makeStage: StageFactory
    private let loadStill: StillLoader
    private let schedule: Scheduler

    typealias StageFactory = (_ url: URL, _ scaling: WallpaperScaling, _ useMetal: Bool,
                              _ autoplay: Bool) -> WallpaperPreviewStaging
    typealias StillLoader = (_ url: URL) async -> SendableImage?
    typealias StillCache = (_ url: URL) -> NSImage?
    typealias Scheduler = (_ delay: TimeInterval, _ work: @escaping () -> Void) -> Void

    /// How long a closing sheet keeps its stage. The sheet fades out in about
    /// a quarter of a second; the player ends after that, out of sight.
    static let closeDelay: TimeInterval = 0.5

    /// - Parameters:
    ///   - offersScaling: nil reads the renderer setting.
    ///   - savedScaling: nil reads the wallpaper's saved scaling.
    ///   - makeStage, cachedStill, loadStill, schedule: replaced in tests.
    init(wallpaper: Wallpaper, targets: [Target] = Target.current(),
         offersScaling: Bool? = nil, savedScaling: WallpaperScaling? = nil,
         makeStage: @escaping StageFactory = {
             WallpaperPreviewStage(url: $0, scaling: $1, useMetal: $2, autoplay: $3)
         },
         cachedStill: StillCache = { ThumbnailCache.shared.cachedThumbnail(for: $0) },
         loadStill: @escaping StillLoader = { await ThumbnailCache.shared.thumbnail(for: $0) },
         schedule: @escaping Scheduler = { delay, work in
             DispatchQueue.main.asyncAfter(deadline: .now() + delay) { work() }
         }) {
        self.wallpaper = wallpaper
        self.targets = targets
        self.offersScaling = offersScaling
            ?? (WallpaperManager.shared.useMetalRenderer && MetalVideoRenderer.isSupported)
        let saved = savedScaling ?? WallpaperScalingStore.shared.scaling(for: wallpaper.url)
        self.savedScaling = saved
        scaling = saved
        self.makeStage = makeStage
        self.loadStill = loadStill
        self.schedule = schedule
        still = cachedStill(wallpaper.url)
        let main = NSScreen.main?.displayID
        targetID = targets.first { $0.id == main }?.id ?? targets.first?.id ?? 0
    }

    var target: Target? { targets.first { $0.id == targetID } }

    /// The scaling the stage draws with: the AVPlayer renderer always fills.
    var shownScaling: WallpaperScaling { offersScaling ? scaling : .fill }

    func start(autoplay: Bool) {
        guard stage == nil, !isClosing else { return }
        let stage = makeStage(wallpaper.url, scaling, offersScaling, autoplay)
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

    /// The window was hidden or minimized: nothing is watching the preview.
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

    /// The sheet is going away. It fades out with this view still in it, so
    /// nothing the view shows changes from here on: the stage keeps its
    /// picture and `isPlaying` its value. The player ends once the fade is
    /// over (#395). Safe to call more than once.
    func close() {
        guard !isClosing else { return }
        isClosing = true
        guard let stage else { return }
        schedule(Self.closeDelay) { stage.stop() }
    }

    /// Saves the scaling draft and sets the wallpaper: on every display, or
    /// only on the previewed one, which leaves the others as they are.
    func apply(toAllDisplays: Bool, manager: WallpaperManager) {
        if scaling != savedScaling {
            WallpaperScalingStore.shared.setScaling(scaling, for: wallpaper.url)
        }
        if toAllDisplays {
            manager.setWallpaper(wallpaper)
        } else if let screen = NSScreen.screens.first(where: { $0.displayID == targetID }) {
            if manager.wallpaperMode != .different { manager.setWallpaperMode(.different) }
            manager.setWallpaper(wallpaper, for: screen)
        }
    }
}

// MARK: - Sheet

/// Try a wallpaper before it reaches the desktop (#349): it plays here with
/// its loop range, scaling, the current effects and the Desktop Clock, at
/// the chosen display's shape. Close leaves the desktop untouched.
struct WallpaperPreviewSheet: View {
    @StateObject private var model: WallpaperPreviewModel
    @EnvironmentObject private var wallpaperManager: WallpaperManager
    @ObservedObject private var themeManager = ThemeManager.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The room the stage has in the sheet.
    private static let stageBounds = CGSize(width: 720, height: 420)

    init(wallpaper: Wallpaper) {
        _model = StateObject(wrappedValue: WallpaperPreviewModel(wallpaper: wallpaper))
    }

    private var stageSize: CGSize {
        WallpaperPreviewLayout.stageSize(displaySize: model.target?.size ?? CGSize(width: 16, height: 9),
                                         fitting: Self.stageBounds)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.wallpaper.displayName)
                    .font(.headline)
                    .lineLimit(1)
                Text("A preview. Your desktop stays as it is until you apply.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            stage
                .frame(width: stageSize.width, height: stageSize.height)
                .frame(maxWidth: .infinity)

            controls

            Divider()

            HStack(spacing: Space.xs) {
                Button("Close") { close() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                if model.targets.count > 1, let target = model.target {
                    Button("Apply to \(target.name)") { apply(toAllDisplays: false) }
                    Button("Apply to All Displays") { apply(toAllDisplays: true) }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button("Apply") { apply(toAllDisplays: true) }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(Space.lg)
        .frame(width: Self.stageBounds.width + Space.lg * 2)
        .preferredColorScheme(themeManager.appearanceMode.swiftUIColorScheme)
        .onAppear { model.start(autoplay: !reduceMotion) }
        .onDisappear { model.close() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didHideNotification)) { _ in
            model.suspend()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didUnhideNotification)) { _ in
            model.resume()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didMiniaturizeNotification)) { note in
            if (note.object as? NSWindow)?.attachedSheet != nil { model.suspend() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didDeminiaturizeNotification)) { note in
            if (note.object as? NSWindow)?.attachedSheet != nil { model.resume() }
        }
    }

    @ViewBuilder
    private var stage: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .fill(Color.black)
            if let stage = model.stage, let target = model.target {
                PreviewStageHost(stage: stage, visibleFraction: target.visibleFraction, scale: target.scale)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            }
            // Until the video's first frame the renderer is black: cover it
            // with a still drawn the same way, then fade to the video. The
            // z-index keeps the leaving still above the stage while it
            // fades; without it a ZStack moves a removed view to the back.
            if !model.hasFirstFrame {
                if let still = model.still {
                    PreviewStill(image: still, scaling: model.shownScaling)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                        .transition(.opacity)
                        .zIndex(1)
                } else {
                    ProgressView().controlSize(.small)
                        .zIndex(1)
                }
            }
        }
        // The renderer reports its first frame a frame or two before it is
        // on screen. Easing in keeps the still opaque over that gap.
        .animation(reduceMotion ? nil : .easeIn(duration: 0.25), value: model.hasFirstFrame)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.target.map {
            String(localized: "Preview of \(model.wallpaper.displayName) on \($0.name)")
        } ?? String(localized: "Preview of \(model.wallpaper.displayName)"))
        .accessibilityValue(model.isPlaying ? "Playing" : "Paused")
    }

    private var controls: some View {
        HStack(spacing: Space.md) {
            Button {
                model.togglePlayback()
            } label: {
                Label(model.isPlaying ? "Pause Preview" : "Play Preview",
                      systemImage: model.isPlaying ? "pause.fill" : "play.fill")
            }
            .keyboardShortcut(.space, modifiers: [])

            if model.targets.count > 1 {
                Picker("Display", selection: $model.targetID) {
                    ForEach(model.targets) { target in
                        Text(target.name).tag(target.id)
                    }
                }
                .frame(maxWidth: 240)
            }

            if model.offersScaling {
                Picker("Scaling", selection: $model.scaling) {
                    ForEach(WallpaperScaling.allCases) { scaling in
                        Text(scaling.title).tag(scaling)
                    }
                }
                .frame(maxWidth: 300)
            }

            Spacer(minLength: 0)
        }
    }

    private func apply(toAllDisplays: Bool) {
        model.apply(toAllDisplays: toAllDisplays, manager: wallpaperManager)
        close()
    }

    private func close() {
        model.close()
        dismiss()
    }
}

// MARK: - Still

/// A still of the wallpaper, drawn the way the stage draws the video so the
/// change to the first frame does not jump (#395).
private struct PreviewStill: View {
    let image: NSImage
    let scaling: WallpaperScaling

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                switch scaling {
                case .fill:
                    filling(proxy.size)
                case .fitBlurred:
                    // The renderer's backdrop: the same frame, blurred and
                    // dimmed to 55 %, with the whole frame over it.
                    filling(proxy.size)
                        .blur(radius: 24)
                        .overlay(Color.black.opacity(0.45))
                    picture
                        .aspectRatio(contentMode: .fit)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
    }

    private var picture: Image { Image(nsImage: image).resizable() }

    private func filling(_ size: CGSize) -> some View {
        picture
            .aspectRatio(contentMode: .fill)
            .frame(width: size.width, height: size.height)
            .clipped()
    }
}

// MARK: - Stage host

/// Hosts the stage's AppKit view and tells the stage its size after layout.
private struct PreviewStageHost: NSViewRepresentable {
    let stage: WallpaperPreviewStaging
    let visibleFraction: CGRect
    let scale: CGFloat

    func makeNSView(context: Context) -> HostView {
        let host = HostView()
        host.wantsLayer = true
        // The host has no size yet. Its `layout` sizes the stage; shrinking
        // the stage to nothing here would collapse the views inside it.
        stage.view.autoresizingMask = []
        host.addSubview(stage.view)
        return host
    }

    func updateNSView(_ host: HostView, context: Context) {
        host.onLayout = { [weak stage] size in
            stage?.layout(size: size, visibleFraction: visibleFraction, scale: scale)
        }
        host.needsLayout = true
    }

    final class HostView: NSView {
        var onLayout: ((CGSize) -> Void)?

        override func layout() {
            super.layout()
            guard bounds.width > 0, bounds.height > 0 else { return }
            subviews.forEach { $0.frame = bounds }
            onLayout?(bounds.size)
        }

        // The stage only shows; clicks belong to the sheet's controls.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
