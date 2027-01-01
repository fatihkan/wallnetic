import Cocoa
import AVFoundation
import QuartzCore
import Combine

/// Protocol for video renderers (supports both AVFoundation and Metal-based renderers)
protocol WallpaperRenderer: AnyObject {
    var playbackMonitor: RendererPlaybackMonitor { get }
    var rendererView: NSView { get }
    /// Loads a video and loops only `trim`'s range while it still applies to
    /// the file; nil, or a range that cannot apply, plays the full video.
    func loadVideo(url: URL, trim: PlaybackTrim?)
    /// Reloads the current video with an edited loop range without changing
    /// play/pause intent. A paused renderer applies it when it next resumes.
    func applyTrim(_ trim: PlaybackTrim?)
    /// For the current player: the video it loaded, and whether that load's
    /// range applied (`true`) or fell back to the full video (`false`). Nil
    /// when there was no range, or while an edit waits for the next resume.
    var trimOutcome: (url: URL, applied: Bool)? { get }
    /// The scaling of the video about to be loaded. Called before `loadVideo`.
    func prepareScaling(_ scaling: WallpaperScaling)
    /// An edit to the loaded video's scaling, shown without a reload.
    func applyScaling(_ scaling: WallpaperScaling)
    /// The framing of the video about to be loaded. Called before `loadVideo`.
    func prepareFraming(_ framing: WallpaperFraming)
    /// An edit to the loaded video's framing, shown without a reload.
    func applyFraming(_ framing: WallpaperFraming)
    func play()
    func pause()
    func stop()
    func applyPerformanceMode(_ mode: PerformanceManager.PerformanceMode)
    /// Current playback position in seconds, or `nil` when no player is loaded.
    /// The watchdog samples this to detect a frozen player (time not advancing).
    var currentPlaybackTime: TimeInterval? { get }
    /// Nudge a stalled or rate-drifted renderer without seeking.
    /// Seeking rolls back to the previous keyframe (a few-frame rewind).
    func recoverPlayback()
    /// Current `AVPlayer.rate`, or 0 when no player is loaded.
    var currentPlaybackRate: Float { get }
    /// True once at least one frame has been presented. The desktop overlay
    /// must stay hidden until this is set, or it covers the real wallpaper
    /// with an opaque black window.
    var hasPresentedFrame: Bool { get }
    var onBecameReady: (() -> Void)? { get set }
    /// Layer that actually shows video pixels — CIFilter effects must land
    /// here, not on a container that AppKit uses for layout.
    var filterLayer: CALayer? { get }
    /// Keep decode/present running while the app is inactive or the desktop
    /// window is occluded by a windowed (non-fullscreen) app. A restart when
    /// that app leaves the foreground is the remaining hitch.
    func maintainPlayback()
}

extension WallpaperRenderer {
    /// The full video, for callers without a stored loop range.
    func loadVideo(url: URL) {
        loadVideo(url: url, trim: nil)
    }

    var trimOutcome: (url: URL, applied: Bool)? { nil }

    /// A renderer without a blurred backdrop keeps filling the display. The
    /// AVPlayer renderer is one: its video layer cannot be drawn twice.
    func prepareScaling(_ scaling: WallpaperScaling) {}
    func applyScaling(_ scaling: WallpaperScaling) {}

    /// For stand-ins that draw no video. Both real renderers frame it.
    func prepareFraming(_ framing: WallpaperFraming) {}
    func applyFraming(_ framing: WallpaperFraming) {}
}

// Conform VideoRenderer to the protocol
extension VideoRenderer: WallpaperRenderer {
    var rendererView: NSView { return view }
}

// Conform MetalVideoRenderer to the protocol
extension MetalVideoRenderer: WallpaperRenderer {
    var rendererView: NSView { return metalView }
}

/// Controls the desktop-level window that displays live wallpapers behind desktop icons
/// Optimized for minimal resource usage
class DesktopWindowController {
    // Keyed by CGDirectDisplayID, not the NSScreen object. NSScreen identity
    // is recreated on display reconfiguration (sleep/wake, hot-plug,
    // resolution change), which left stale object keys here and made
    // per-screen lookups miss — the reported "main display doesn't update in
    // different mode" bug. displayID is stable across those events.
    private var desktopWindows: [CGDirectDisplayID: NSWindow] = [:]
    private var renderers: [CGDirectDisplayID: WallpaperRenderer] = [:]
    private var performanceBindings: [CGDirectDisplayID: AnyCancellable] = [:]
    private var effectOverlays: [CGDirectDisplayID: NSView] = [:]
    private let durationPlayback = PauseAfterPlayback(canPlay: { !PowerManager.shared.shouldBePaused })
    private var isPlaying: Bool { durationPlayback.isRequested }
    private var durationTimer: Timer?
    private var durationSettingsObserver: AnyCancellable?
    private var calmSettingsObserver: AnyCancellable?
    private var displayRuleObserver: AnyCancellable?
    private let desktopClearMonitor = DesktopClearMonitor()
    private var reportedPlaying: Bool?
    private var reportedDurationPause: Bool?
    var onPlaybackStateChanged: ((Bool, Bool) -> Void)?
    var onDisplayStatusesChanged: (([DisplayPlaybackStatus]) -> Void)? {
        didSet {
            reportedStatuses = []
            refreshPlaybackStatuses()
        }
    }
    private var reportedStatuses: [DisplayPlaybackStatus] = []
    private var statusObservers: [AnyCancellable] = []
    /// Last URL applied to *all* screens (uniform mode). Used to restore
    /// new screens on hot-plug and to skip redundant uniform reapplies.
    private var currentWallpaperURL: URL?
    /// Per-display URL state. Lets the per-screen path skip a redundant
    /// reload on the same display while still allowing two displays to share
    /// the same source URL in "different per display" mode.
    private var screenWallpaperURLs: [CGDirectDisplayID: URL] = [:]
    private var useMetalRenderer: Bool
    /// Keeps App Nap from throttling decode while a foreground app is active.
    private var playbackActivity: NSObjectProtocol?
    private let trimStore: PlaybackTrimStore
    private var trimObserver: AnyCancellable?
    private let scalingStore: WallpaperScalingStore
    private var scalingObserver: AnyCancellable?
    private let framingStore: WallpaperFramingStore
    private var framingObserver: AnyCancellable?
    /// The optional desktop clock (#311). It only receives values.
    private let clock: DesktopClockCoordinator
    /// The optional desktop companion (#370). It receives the same values.
    private let companion: DesktopCompanionCoordinator
    /// Makes a display's renderer; tests pass spies.
    private let makeRenderer: (_ useMetal: Bool) -> WallpaperRenderer

    init(trimStore: PlaybackTrimStore = .shared, scalingStore: WallpaperScalingStore = .shared,
         framingStore: WallpaperFramingStore = .shared,
         clock: DesktopClockCoordinator = DesktopClockCoordinator(),
         companion: DesktopCompanionCoordinator = DesktopCompanionCoordinator(),
         makeRenderer: @escaping (_ useMetal: Bool) -> WallpaperRenderer = DesktopWindowController.defaultRenderer) {
        self.useMetalRenderer = WallpaperManager.shared.useMetalRenderer
        self.trimStore = trimStore
        self.scalingStore = scalingStore
        self.framingStore = framingStore
        self.clock = clock
        self.companion = companion
        self.makeRenderer = makeRenderer
        setupDesktopWindows()
        setupEffectsObserver()
        // `@Published` emits before it stores, so use the emitted ranges.
        trimObserver = trimStore.$trims.dropFirst().sink { [weak self] trims in
            self?.applyTrimEdits(trims)
        }
        scalingObserver = scalingStore.$scalings.dropFirst().sink { [weak self] scalings in
            self?.applyScalingEdits(scalings)
        }
        framingObserver = framingStore.$framings.dropFirst().sink { [weak self] framings in
            self?.applyFramingEdits(framings)
        }
        durationPlayback.onChange = { [weak self] in self?.refreshPlaybackLifecycle() }
        // Calm Mode, the thermal hold and the playback rules (#350) are
        // holds of one set: releasing one never releases another.
        calmSettingsObserver = CalmPlaybackSettings.shared.$state.map(\.holds)
            .combineLatest(PlaybackRulesMonitor.shared.$holds)
            .map { $0.union($1) }
            .removeDuplicates().sink { [weak self] holds in
                self?.durationPlayback.setHolds(holds)
            }
        displayRuleObserver = PlaybackRulesMonitor.shared.$inactiveDisplays
            .removeDuplicates().sink { [weak self] displays in
                self?.durationPlayback.setInactiveDisplays(displays)
            }
        durationSettingsObserver = PauseAfterSettings.shared.$preferences.sink { [weak self] preferences in
            self?.durationPlayback.updatePreferences(preferences)
            self?.refreshPlaybackLifecycle(preferences: preferences)
        }
        desktopClearMonitor.onDesktopCleared = { [weak self] id in
            self?.durationPlayback.replayExpiredDisplay(id)
        }
        for name in [Notification.Name.playbackRestrictionsDidChange, UserDefaults.didChangeNotification] {
            statusObservers.append(NotificationCenter.default.publisher(for: name)
                .receive(on: RunLoop.main).sink { [weak self] _ in self?.refreshPlaybackStatuses() })
        }
    }

    private func setupEffectsObserver() {
        NotificationCenter.default.addObserver(
            forName: .wallpaperEffectsDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.applyEffects()
        }
    }

    // MARK: - Window Setup

    /// Creates desktop windows for all connected screens
    func setupDesktopWindows() {
        for screen in NSScreen.screens {
            createDesktopWindow(for: screen)
        }
    }

    /// Creates a single desktop window for a specific screen
    private func createDesktopWindow(for screen: NSScreen) {
        // A display with no NSScreenNumber can't be tracked stably; skipping
        // it is safer than keying by an unstable fallback.
        guard let displayID = screen.displayID else {
            Log.window.error("Skipping desktop window: screen has no displayID (\(screen.localizedName, privacy: .public))")
            return
        }

        // Defer creation for performance. isReleasedWhenClosed=false is baked
        // into the factory so ARC alone owns the window. [#206]
        // Start clear + fully transparent: an opaque black window ordered
        // front before the first decoded frame *is* the black-desktop bug.
        let window = OverlayWindowFactory.makeBackgroundWindow(
            contentRect: screen.frame,
            opaque: false,
            backgroundColor: .clear
        )

        // Position window at desktop level (behind icons, above actual desktop)
        let desktopIconLevel = Int(CGWindowLevelForKey(.desktopIconWindow))
        window.level = NSWindow.Level(rawValue: desktopIconLevel - 1)

        // Window behavior - optimized for background operation
        window.collectionBehavior = [
            .canJoinAllSpaces,      // Show on all spaces
            .stationary,             // Don't move with space switches
            .ignoresCycle,           // Don't include in Cmd+Tab
            .fullScreenNone          // Never go fullscreen
        ]

        // Visual properties - optimized for performance (opaque is faster)
        window.ignoresMouseEvents = true
        window.acceptsMouseMovedEvents = false

        // Disable window animations
        window.animationBehavior = .none

        // Prevent window from being closed/minimized
        window.styleMask.remove(.closable)
        window.styleMask.remove(.miniaturizable)

        // Create and attach video renderer (Metal or AVFoundation based)
        let renderer = makeRenderer(useMetalRenderer)

        let contentFrame = NSRect(origin: .zero, size: screen.frame.size)
        window.contentView = Self.wallpaperContent(rendererView: renderer.rendererView, size: screen.frame.size,
                                                   companionView: companion.makeView(for: displayID, frame: contentFrame),
                                                   clockView: clock.makeView(for: displayID, frame: contentFrame))
        renderer.onBecameReady = { [weak self] in
            self?.revealDesktopWindow(for: displayID)
        }
        // Readiness can change while an old frame remains visible. Start/stop
        // the duration timer on those events instead of polling a pending load.
        renderer.playbackMonitor.onChange = { [weak self] in self?.refreshPlaybackLifecycle() }

        // Create effect overlay view
        let effectOverlay = Self.makeEffectOverlay(in: renderer.rendererView, size: screen.frame.size)
        effectOverlays[displayID] = effectOverlay

        // Store references
        desktopWindows[displayID] = window
        renderers[displayID] = renderer
        performanceBindings[displayID] = PerformanceManager.shared.bind(to: renderer)

        // Apply current effects
        Self.applyOverlayEffects(to: effectOverlay)

        // Park the window off the desktop until a frame exists. orderFront
        // of an empty opaque surface is a black screen; alpha=0 keeps it
        // in the window list (for later reveal) without covering anything.
        window.alphaValue = 0
        window.orderFront(nil)

        let rendererName = useMetalRenderer ? "Metal" : "AVFoundation" // l10n:ignore
        Log.window.debug("Created window for: \(screen.localizedName, privacy: .public) using \(rendererName, privacy: .public) renderer")
    }

    static func defaultRenderer(useMetal: Bool) -> WallpaperRenderer {
        useMetal && MetalVideoRenderer.isSupported ? MetalVideoRenderer() : VideoRenderer()
    }

    /// A wallpaper window's content: the renderer view, with the clock as its
    /// last sibling. The clock then sits above the video and the effect
    /// overlay (a subview of the renderer view), outside the renderer's
    /// filtered layer, so wallpaper effects never alter it. A companion view
    /// goes between the two, for the same reason, and under the clock.
    static func wallpaperContent(rendererView: NSView, size: NSSize, companionView: NSView? = nil,
                                 clockView: NSView) -> NSView {
        let container = NSView(frame: NSRect(origin: .zero, size: size))
        container.autoresizingMask = [.width, .height]
        container.wantsLayer = true
        rendererView.frame = container.bounds
        rendererView.autoresizingMask = [.width, .height]
        rendererView.wantsLayer = true
        container.addSubview(rendererView)
        if let companionView {
            companionView.frame = container.bounds
            companionView.autoresizingMask = [.width, .height]
            container.addSubview(companionView)
        }
        clockView.frame = container.bounds
        clockView.autoresizingMask = [.width, .height]
        container.addSubview(clockView)
        return container
    }

    /// Makes the overlay visible only after the renderer has a frame.
    private func revealDesktopWindow(for displayID: CGDirectDisplayID) {
        guard let window = desktopWindows[displayID],
              let renderer = renderers[displayID],
              WallpaperVisibilityPolicy.shouldShowOverlay(hasPresentedFrame: renderer.hasPresentedFrame)
        else { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        window.alphaValue = 1
        window.isOpaque = true
        window.backgroundColor = .black
        window.orderFront(nil)
        CATransaction.commit()
        Log.window.debug("Revealed desktop window for display \(displayID, privacy: .public)")
        // The clock may show once the window shows a frame.
        refreshPlaybackStatuses()
    }

    // MARK: - Playback Control

    func wallpaperURL(on displayID: UInt32) -> URL? { screenWallpaperURLs[displayID] }

    /// Sets the wallpaper video on one screen, or on every screen when
    /// `screen` is nil. The change is instant.
    func setWallpaper(url: URL, for screen: NSScreen? = nil, forceReload: Bool = false) {
        // Resolve the optional target screen to a stable display id up front.
        // A target screen with no displayID can't be addressed — bail rather
        // than silently apply to the wrong display.
        let targetID: CGDirectDisplayID?
        if let screen {
            guard let id = screen.displayID else {
                Log.window.error("setWallpaper: target screen has no displayID")
                return
            }
            targetID = id
        } else {
            targetID = nil
        }

        // Guard per scope: uniform-mode (screen=nil) skips redundant
        // reapplies only when the URL hasn't changed at all; per-screen
        // mode keys the skip check on the target display so two displays
        // can share the same source URL without one being silently dropped.
        if let targetID {
            guard forceReload || screenWallpaperURLs[targetID] != url else { return }
            screenWallpaperURLs[targetID] = url
        } else {
            guard forceReload || currentWallpaperURL != url ||
                    renderers.keys.contains(where: { screenWallpaperURLs[$0] != url }) else { return }
            currentWallpaperURL = url
            // Uniform reapply: reset per-display state so hot-plug and
            // mode transitions see a consistent picture.
            for id in desktopWindows.keys {
                screenWallpaperURLs[id] = url
            }
        }

        let displayIDs = targetID.map { [$0] } ?? Array(desktopWindows.keys)

        for s in displayIDs {
            // Window presence gates the apply; the renderer does the work.
            guard desktopWindows[s] != nil,
                  let renderer = renderers[s] else { continue }

            // Do not put CATransition on the renderer view: its backing layer
            // is the AVPlayerLayer, and a transition there animates every
            // frame (or every looper item swap) as a visible twitch.
            // The renderer keeps the previous player until the next item is
            // ready, which is the hitch-free swap.
            renderer.prepareScaling(scalingStore.scaling(for: url))
            renderer.prepareFraming(framingStore.framing(for: url))
            renderer.loadVideo(url: url, trim: trimStore.trim(for: url))
            durationPlayback.setWallpaper(url, renderer: renderer, on: s,
                                          preferences: PauseAfterSettings.shared.preferences)
        }
    }

    /// Tells the Library which ranges a renderer could not build (the full
    /// video plays instead) and which it applied, once a load has its frame.
    /// Each outcome counts for the video that renderer loaded; displays that
    /// disagree about one video leave its mark unchanged.
    private func reportTrimOutcomes() {
        var outcomes: [String: (url: URL, applied: Bool)] = [:]
        var conflicting: Set<String> = []
        for renderer in renderers.values where renderer.playbackMonitor.hasFrameForCurrentLoad {
            guard let outcome = renderer.trimOutcome else { continue }
            let path = outcome.url.standardizedFileURL.path
            if let known = outcomes[path], known.applied != outcome.applied { conflicting.insert(path) }
            outcomes[path] = outcome
        }
        for (path, outcome) in outcomes where !conflicting.contains(path) {
            trimStore.noteTrim(applied: outcome.applied, for: outcome.url)
        }
    }

    /// A loop-range edit reloads only the displays showing that video,
    /// through the renderer's own reload; the others ignore an unchanged
    /// range. Not `setWallpaper`: it replaces the display's Pause After entry,
    /// which would resume a pause and restart its interval.
    private func applyTrimEdits(_ trims: [String: PlaybackTrim]) {
        for (id, url) in screenWallpaperURLs {
            renderers[id]?.applyTrim(PlaybackTrimStore.trim(for: url, in: trims))
        }
    }

    /// A scaling edit redraws the displays showing that video. It never
    /// reloads a player, so playback, Pause After and Trim carry on.
    private func applyScalingEdits(_ scalings: [String: WallpaperScaling]) {
        for (id, url) in screenWallpaperURLs {
            renderers[id]?.applyScaling(WallpaperScalingStore.scaling(for: url, in: scalings))
        }
    }

    /// A framing edit moves the picture on the displays showing that video,
    /// in the same way as a scaling edit.
    private func applyFramingEdits(_ framings: [String: WallpaperFraming]) {
        for (id, url) in screenWallpaperURLs {
            renderers[id]?.applyFraming(WallpaperFramingStore.framing(for: url, in: framings))
        }
    }

    /// Starts playback on all screens
    func play(explicit: Bool = false) {
        durationPlayback.play(explicit: explicit)
    }

    /// Pauses playback on all screens
    func pause(manual: Bool = false) {
        durationPlayback.pause(manual: manual)
    }

    private func refreshPlaybackLifecycle(preferences: PauseAfterSettings.Preferences? = nil) {
        defer { refreshPlaybackStatuses() }
        reportTrimOutcomes()
        if durationPlayback.hasActivePlayback {
            beginPlaybackActivity()
            startWatchdog()
        } else {
            stopWatchdog()
            endPlaybackActivity()
        }
        if durationPlayback.needsTimer {
            if durationTimer == nil {
                let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
                    self?.durationPlayback.tick()
                }
                timer.tolerance = 0.05
                RunLoop.main.add(timer, forMode: .common)
                durationTimer = timer
            }
        } else {
            durationTimer?.invalidate()
            durationTimer = nil
        }
        let preferences = preferences ?? PauseAfterSettings.shared.preferences
        desktopClearMonitor.setEnabled(isPlaying && durationPlayback.holds.isEmpty && durationPlayback.hasTimedWallpapers && preferences.replayWhenDesktopClears)
        let playing = durationPlayback.hasActivePlayback
        let held = durationPlayback.isPausedAfterDuration
        if reportedPlaying != playing || reportedDurationPause != held {
            reportedPlaying = playing
            reportedDurationPause = held
            onPlaybackStateChanged?(playing, held)
        }
    }

    func refreshPlaybackStatuses() {
        let restrictions = PowerManager.shared.pauseReasons
        var clockDisplays: [DesktopClockCoordinator.Display] = []
        let statuses = NSScreen.screens.compactMap { screen -> DisplayPlaybackStatus? in
            guard let id = screen.displayID, let renderer = renderers[id] else { return nil }
            var reasons = restrictions
            reasons.append(contentsOf: durationPlayback.holds.map(\.pauseReason))
            if durationPlayback.isManuallyPaused { reasons.append(.manual) }
            if durationPlayback.inactiveDisplays.contains(id) { reasons.append(.otherDisplay) }
            if durationPlayback.isExpired(on: id) { reasons.append(.timer) }
            clockDisplays.append(.init(id: id, hasPresentedFrame: renderer.hasPresentedFrame, reasons: reasons))
            return DisplayPlaybackStatus(id: id, displayName: screen.localizedName,
                hasWallpaper: screenWallpaperURLs[id] != nil,
                renderer: renderer.playbackMonitor.state, reasons: reasons)
        }
        // The clock reads the same reasons, plus whether a frame is shown.
        clock.update(clockDisplays)
        companion.update(clockDisplays)
        guard statuses != reportedStatuses else { return }
        reportedStatuses = statuses
        onDisplayStatusesChanged?(statuses)
    }

    func retryWallpaper(on displayID: UInt32) {
        guard let screen = NSScreen.screens.first(where: { $0.displayID == displayID }),
              let url = screenWallpaperURLs[displayID],
              renderers[displayID]?.playbackMonitor.state.isFailed == true else { return }
        setWallpaper(url: url, for: screen, forceReload: true)
        // setWallpaper resumes only an already requested session. Retry must
        // also preserve a power pause whose automatic resume was disabled.
    }

    func clearWallpaper(url: URL) {
        for id in Array(screenWallpaperURLs.keys) where screenWallpaperURLs[id] == url {
            clearWallpaper(on: id)
        }
        if currentWallpaperURL == url { currentWallpaperURL = nil }
        refreshPlaybackStatuses()
    }

    func clearWallpaper(on displayID: UInt32) {
        guard screenWallpaperURLs[displayID] != nil else { return }
        renderers[displayID]?.stop()
        screenWallpaperURLs.removeValue(forKey: displayID)
        desktopWindows[displayID]?.alphaValue = 0
        durationPlayback.remove(displayID)
        if screenWallpaperURLs.isEmpty { currentWallpaperURL = nil }
        refreshPlaybackStatuses()
    }

    /// Keep decode running when we resign active. Do not `orderFront` or
    /// re-`play()` — and do not pulse this while a windowed app stays in front.
    func maintainPlayback() {
        guard isPlaying,
              WallpaperPlaybackPolicy.shouldKeepPresentingWhileInactive(intendedToPlay: true)
        else { return }
        for (id, renderer) in renderers where durationPlayback.shouldPlay(on: id) {
            renderer.maintainPlayback()
        }
    }

    private func beginPlaybackActivity() {
        guard playbackActivity == nil else { return }
        playbackActivity = ProcessInfo.processInfo.beginActivity(
            options: [
                .userInitiatedAllowingIdleSystemSleep,
                .suddenTerminationDisabled,
                .automaticTerminationDisabled
            ],
            reason: "Live wallpaper playback" // l10n:ignore
        )
    }

    private func endPlaybackActivity() {
        if let playbackActivity {
            ProcessInfo.processInfo.endActivity(playbackActivity)
            self.playbackActivity = nil
        }
    }

    var isCurrentlyPlaying: Bool {
        return durationPlayback.hasActivePlayback
    }

    /// Power pauses must still claim an intended session held by Calm/thermal
    /// policy; otherwise their resume path would strand that session.
    var hasPlaybackResumeIntent: Bool { durationPlayback.isRequested }

    // MARK: - Playback Watchdog (v1.4 Wave 1)

    /// Samples each renderer's playback clock while playback is intended and,
    /// when the clock stops advancing, nudges the renderer back to life — the
    /// honest fix for the category's #1 complaint ("freezes, I have to reopen
    /// it"). Lives here because this controller owns the renderers and the
    /// recovery path; the stall decision is the pure ``PlaybackWatchdog``.
    private var watchdogTimer: Timer?
    private var lastPlaybackTimes: [CGDirectDisplayID: TimeInterval] = [:]
    private var frozenSampleCounts: [CGDirectDisplayID: Int] = [:]

    private func startWatchdog() {
        guard watchdogTimer == nil else { return }
        lastPlaybackTimes.removeAll()
        frozenSampleCounts.removeAll()
        let timer = Timer(timeInterval: PlaybackWatchdog.interval, repeats: true) { [weak self] _ in
            self?.checkPlaybackHealth()
        }
        // .common keeps it firing while a tracking run-loop is active (menu
        // open, live resize) rather than silently suspending.
        RunLoop.main.add(timer, forMode: .common)
        watchdogTimer = timer
    }

    private func stopWatchdog() {
        watchdogTimer?.invalidate()
        watchdogTimer = nil
        lastPlaybackTimes.removeAll()
        frozenSampleCounts.removeAll()
    }

    private func checkPlaybackHealth() {
        // Don't fight an intentional pause (battery, fullscreen, sleep, screen
        // saver). When PowerManager pauses us it calls pause(), which already
        // stops the timer; this is belt-and-braces for an in-flight tick.
        let shouldBePaused = PowerManager.shared.shouldBePaused

        for (id, renderer) in renderers {
            if !durationPlayback.shouldPlay(on: id) {
                // This display is meant to be paused (a manual or power pause,
                // a Calm Mode or thermal hold, or an expired Pause After
                // timer), so its clock is frozen *on purpose*. Recovering it
                // would undo a pause another feature owns, so reset the
                // baseline instead.
                frozenSampleCounts[id] = 0
                lastPlaybackTimes[id] = renderer.currentPlaybackTime
                continue
            }

            let current = renderer.currentPlaybackTime
            let previous = lastPlaybackTimes[id]
            lastPlaybackTimes[id] = current

            let frozen = PlaybackWatchdog.isFrozen(
                previous: previous,
                current: current,
                intendedToPlay: isPlaying,
                shouldBePaused: shouldBePaused
            )

            guard frozen else {
                frozenSampleCounts[id] = 0
                if WallpaperPlaybackPolicy.shouldCorrectRate(
                    currentRate: renderer.currentPlaybackRate,
                    intendedToPlay: isPlaying
                ) {
                    renderer.recoverPlayback()
                }
                continue
            }

            let count = (frozenSampleCounts[id] ?? 0) + 1
            frozenSampleCounts[id] = count
            if count >= PlaybackWatchdog.frozenSamplesBeforeRecovery {
                Log.video.error("Playback stalled on display \(id, privacy: .public) — auto-recovering")
                renderer.recoverPlayback()
                revealDesktopWindow(for: id)
                // Reset the baseline so the post-recovery position isn't
                // mistaken for a fresh stall on the next sample.
                frozenSampleCounts[id] = 0
                lastPlaybackTimes[id] = renderer.currentPlaybackTime
            }
        }
    }

    // MARK: - Display Changes

    /// Handles display configuration changes (connect/disconnect monitors)
    func handleDisplayChange() {
        defer { refreshPlaybackStatuses() }
        let currentIDs = Set(NSScreen.screens.compactMap { $0.displayID })
        let knownIDs = Set(desktopWindows.keys)

        // Remove windows for disconnected displays
        for id in knownIDs.subtracting(currentIDs) {
            renderers[id]?.playbackMonitor.onChange = nil
            renderers[id]?.stop()
            desktopWindows[id]?.close()
            desktopWindows.removeValue(forKey: id)
            renderers.removeValue(forKey: id)
            performanceBindings.removeValue(forKey: id)
            effectOverlays.removeValue(forKey: id)
            clock.removeView(for: id)
            companion.removeView(for: id)
            screenWallpaperURLs.removeValue(forKey: id)
            lastPlaybackTimes.removeValue(forKey: id)
            frozenSampleCounts.removeValue(forKey: id)
            durationPlayback.remove(id)
        }

        // Add windows for newly connected displays
        for screen in NSScreen.screens {
            guard let id = screen.displayID, !knownIDs.contains(id) else { continue }
            createDesktopWindow(for: screen)

            // Load current wallpaper on the new display
            let url = WallpaperManager.shared.wallpaperMode == .different
                ? WallpaperManager.shared.wallpaper(for: screen)?.url : currentWallpaperURL
            if let url, let renderer = renderers[id] {
                screenWallpaperURLs[id] = url
                renderer.prepareScaling(scalingStore.scaling(for: url))
                renderer.prepareFraming(framingStore.framing(for: url))
                renderer.loadVideo(url: url, trim: trimStore.trim(for: url))
                durationPlayback.setWallpaper(url, renderer: renderer, on: id,
                                              preferences: PauseAfterSettings.shared.preferences)
            }
            if renderers[id]?.hasPresentedFrame == true {
                revealDesktopWindow(for: id)
            }
        }

        // Update existing windows for resolution / arrangement changes
        for screen in NSScreen.screens {
            guard let id = screen.displayID, let window = desktopWindows[id] else { continue }
            if window.frame != screen.frame {
                window.setFrame(screen.frame, display: false)
            }
        }
    }

    // MARK: - Effects

    /// Applies current effects to all screen overlays
    func applyEffects() {
        for (displayID, overlay) in effectOverlays {
            Self.applyOverlayEffects(to: overlay)
            if let renderer = renderers[displayID] { Self.applyVideoEffects(to: renderer) }
        }
    }

    /// The view tint and vignette are drawn into: a subview of the renderer
    /// view, above the video. The preview stage builds the same one (#349).
    static func makeEffectOverlay(in rendererView: NSView, size: NSSize) -> NSView {
        let overlay = NSView(frame: NSRect(origin: .zero, size: size))
        overlay.autoresizingMask = [.width, .height]
        overlay.wantsLayer = true
        overlay.layer?.zPosition = 100
        rendererView.addSubview(overlay)
        return overlay
    }

    /// Brightness, contrast, saturation and blur, on the layer that shows
    /// the video pixels.
    static func applyVideoEffects(to renderer: WallpaperRenderer) {
        let effects = WallpaperEffectsManager.shared
        let layer = renderer.filterLayer ?? renderer.rendererView.layer

        // Build combined filter array for the video layer
        var filters: [CIFilter] = []

        // Brightness + Contrast + Saturation
        if let colorFilter = CIFilter(name: "CIColorControls") {
            colorFilter.setValue(effects.brightness, forKey: kCIInputBrightnessKey)
            colorFilter.setValue(effects.contrast, forKey: kCIInputContrastKey)
            colorFilter.setValue(effects.saturation, forKey: kCIInputSaturationKey)
            filters.append(colorFilter)
        }

        // Blur applied to the video content itself (not backgroundFilters)
        if effects.blur > 0 {
            if let blurFilter = CIFilter(name: "CIGaussianBlur") {
                blurFilter.setValue(effects.blur, forKey: kCIInputRadiusKey)
                filters.append(blurFilter)
            }
        }

        layer?.filters = effects.hasActiveEffects ? filters : []
    }

    /// Applies tint and vignette overlay effects
    static func applyOverlayEffects(to overlay: NSView) {
        let effects = WallpaperEffectsManager.shared
        guard let layer = overlay.layer else { return }

        // Clear sublayers
        layer.sublayers?.removeAll()

        // Tint overlay
        if effects.tintEnabled {
            let tintLayer = CALayer()
            tintLayer.frame = overlay.bounds
            tintLayer.backgroundColor = effects.tintColor.withAlphaComponent(effects.tintOpacity).cgColor
            tintLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            layer.addSublayer(tintLayer)
        }

        // Vignette overlay
        if effects.vignetteEnabled {
            let vignetteLayer = CAGradientLayer()
            vignetteLayer.frame = overlay.bounds
            vignetteLayer.type = .radial
            vignetteLayer.colors = [
                NSColor.clear.cgColor,
                NSColor.black.withAlphaComponent(0.3 * effects.vignetteIntensity).cgColor,
                NSColor.black.withAlphaComponent(0.7 * effects.vignetteIntensity).cgColor
            ]
            vignetteLayer.locations = [0.3, 0.7, 1.0]
            vignetteLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
            vignetteLayer.endPoint = CGPoint(x: 1.0, y: 1.0)
            vignetteLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            layer.addSublayer(vignetteLayer)
        }
    }

    // MARK: - Cleanup

    func cleanup() {
        clock.cleanup()
        companion.cleanup()
        statusObservers.removeAll()
        trimObserver = nil
        scalingObserver = nil
        framingObserver = nil
        onDisplayStatusesChanged = nil
        durationSettingsObserver = nil
        calmSettingsObserver = nil
        displayRuleObserver = nil
        durationTimer?.invalidate()
        durationTimer = nil
        desktopClearMonitor.stop()
        durationPlayback.onChange = nil
        durationPlayback.removeAll()
        stopWatchdog()
        endPlaybackActivity()

        for renderer in renderers.values {
            renderer.playbackMonitor.onChange = nil
            renderer.stop()
        }

        for window in desktopWindows.values {
            window.close()
        }

        desktopWindows.removeAll()
        renderers.removeAll()
        performanceBindings.removeAll()
    }
}
