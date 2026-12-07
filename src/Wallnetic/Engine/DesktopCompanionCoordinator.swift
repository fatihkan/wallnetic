import AppKit
import Combine

/// Shows one companion per display in that display's wallpaper window (#370).
/// Like the clock's coordinator it works from values only: the display id,
/// whether its window shows a presented frame, and its pause reasons. It
/// holds no reference to renderers or playback, never changes playback, and
/// never orders, reveals or changes a window.
///
/// The pointer is followed, and the blink timer and a walking cat's own
/// timer run, only while some display's companion is active. With every
/// companion resting or hidden, nothing of the feature runs.
final class DesktopCompanionCoordinator {
    /// The same values the clock reads.
    typealias Display = DesktopClockCoordinator.Display
    typealias Geometry = DesktopClockCoordinator.Geometry
    /// Calls `action` once after an interval and returns a way to cancel it.
    typealias Schedule = (TimeInterval, @escaping () -> Void) -> () -> Void

    static let runLoopSchedule: Schedule = { interval, action in
        let timer = Timer(timeInterval: interval, repeats: false) { _ in action() }
        // A blink that comes a second late is still a blink.
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        return { timer.invalidate() }
    }

    /// Seconds from one blink to the next.
    static let blinkInterval: ClosedRange<TimeInterval> = 3...8
    /// The cat ducks when the pointer is nearer to its head than the first
    /// share of its width, and comes back up when it is farther than the
    /// second. The gap keeps it from bobbing at the border.
    static let duckDistance: (near: CGFloat, far: CGFloat) = (0.7, 0.9)

    private let settings: DesktopCompanionSettings
    private let pointer: CompanionPointerSource
    private let schedule: Schedule
    private let geometry: (CGDirectDisplayID) -> Geometry?
    private let reducesMotion: () -> Bool
    private let random: (ClosedRange<TimeInterval>) -> TimeInterval
    private let now: () -> TimeInterval
    /// Draws the cats' pictures; nil on a Mac without a Metal device.
    private let frames: CatFrameSource?
    private var preferences: DesktopCompanionSettings.Preferences
    private var views: [CGDirectDisplayID: DesktopCompanionView] = [:]
    /// The walking cats' walkers (#371), one per display that shows one.
    private var walkers: [CGDirectDisplayID: CompanionWalker] = [:]
    private var displays: [Display] = []
    /// The displays whose companion follows the pointer, with their window's
    /// origin in screen coordinates.
    private var active: [CGDirectDisplayID: CGPoint] = [:]
    private var motionReduced = false
    private var cancelBlink: (() -> Void)?
    private var settingsObserver: AnyCancellable?
    /// Backing-scale and accessibility changes, observed only while a
    /// companion shows.
    private var changeObservers: [(NotificationCenter, NSObjectProtocol)] = []

    init(settings: DesktopCompanionSettings = .shared,
         pointer: CompanionPointerSource = CompanionPointerMonitor(),
         schedule: @escaping Schedule = DesktopCompanionCoordinator.runLoopSchedule,
         geometry: @escaping (CGDirectDisplayID) -> Geometry? = DesktopClockCoordinator.screenGeometry,
         reducesMotion: @escaping () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion },
         random: @escaping (ClosedRange<TimeInterval>) -> TimeInterval = { TimeInterval.random(in: $0) },
         now: @escaping () -> TimeInterval = { CACurrentMediaTime() },
         frames: CatFrameSource? = CatRenderer.shared) {
        self.frames = frames
        self.settings = settings
        self.pointer = pointer
        self.schedule = schedule
        self.geometry = geometry
        self.reducesMotion = reducesMotion
        self.random = random
        self.now = now
        preferences = settings.preferences
        // `@Published` emits before it stores, so use the emitted value.
        settingsObserver = settings.$preferences.dropFirst().sink { [weak self] next in
            self?.preferences = next
            self?.refresh()
        }
    }

    var isFollowingPointer: Bool { pointer.isRunning }
    var hasPendingBlink: Bool { cancelBlink != nil }
    var isObservingChanges: Bool { !changeObservers.isEmpty }

    func view(for id: CGDirectDisplayID) -> DesktopCompanionView? { views[id] }
    func walker(for id: CGDirectDisplayID) -> CompanionWalker? { walkers[id] }

    /// A companion view for a display, to be added to its wallpaper window's
    /// content above the renderer view and below the clock.
    func makeView(for id: CGDirectDisplayID, frame: NSRect) -> NSView {
        let view = DesktopCompanionView(frame: frame, frames: frames)
        view.autoresizingMask = [.width, .height]
        views[id] = view
        // A walker belongs to the view it was made for.
        walkers.removeValue(forKey: id)?.stop()
        return view
    }

    func removeView(for id: CGDirectDisplayID) {
        views.removeValue(forKey: id)?.removeFromSuperview()
        walkers.removeValue(forKey: id)?.stop()
        displays.removeAll { $0.id == id }
        refresh()
    }

    /// The latest state of every display; shows, hides, wakes and rests.
    func update(_ displays: [Display]) {
        self.displays = displays
        refresh()
    }

    func cleanup() {
        settingsObserver = nil
        stopFollowing()
        stopObservingChanges()
        walkers.values.forEach { $0.stop() }
        walkers.removeAll()
        views.values.forEach { $0.hide() }
        views.removeAll()
        displays.removeAll()
        active.removeAll()
    }

    private func refresh() {
        motionReduced = reducesMotion()
        var anyVisible = false
        active.removeAll()
        for (id, view) in views {
            let state = state(of: id)
            guard state != .hidden, let geometry = geometry(id) else {
                view.hide()
                walkers[id]?.stop()
                continue
            }
            anyVisible = true
            let visible = DesktopClockLayout.visibleRect(screenFrame: geometry.frame, visibleFrame: geometry.visibleFrame)
            let content = content(visible, scale: geometry.scale)
            view.show(content)
            if state == .active { active[id] = geometry.frame.origin }
            switch preferences.character {
            case .peekingCat:
                walkers.removeValue(forKey: id)?.stop()
                view.cat.setAsleep(state == .resting)
                if state == .resting { view.look(at: nil) }
            case .walkingCat:
                let walker = walker(for: id, in: view)
                let range = CompanionWalkRules.range(length: content.width, visible: visible)
                if state == .active {
                    let location = pointer.location, origin = geometry.frame.origin
                    walker.wake(range: range, pointer: CGPoint(x: location.x - origin.x, y: location.y - origin.y),
                                reducesMotion: motionReduced)
                } else {
                    walker.rest(range: range)
                }
            }
        }
        if anyVisible { observeChanges() } else { stopObservingChanges() }
        guard !active.isEmpty else { return stopFollowing() }
        pointer.onMove = { [weak self] location in self?.follow(location) }
        pointer.start()
        follow(pointer.location)
        if motionReduced {
            cancelBlink?()
            cancelBlink = nil
        } else if cancelBlink == nil {
            scheduleBlink()
        }
    }

    private func state(of id: CGDirectDisplayID) -> DesktopCompanionPolicy.State {
        guard let display = displays.first(where: { $0.id == id }) else { return .hidden }
        return DesktopCompanionPolicy.state(enabled: preferences.isEnabled, hasPresentedFrame: display.hasPresentedFrame,
                                            reasons: display.reasons)
    }

    /// The walker of the cat in `view`, made when there is none yet.
    private func walker(for id: CGDirectDisplayID, in view: DesktopCompanionView) -> CompanionWalker {
        if let walker = walkers[id], walker.cat === view.walker { return walker }
        walkers[id]?.stop()
        let walker = CompanionWalker(cat: view.walker, schedule: schedule, now: now, random: random)
        walkers[id] = walker
        return walker
    }

    /// What a display's view draws, for the visible part of its window.
    private func content(_ visible: CGRect, scale: CGFloat) -> DesktopCompanionView.Content {
        let width = DesktopCompanionLayout.width(preferences.size, in: visible)
        switch preferences.character {
        case .peekingCat:
            return DesktopCompanionView.Content(
                character: .peekingCat, width: width,
                base: DesktopCompanionLayout.base(width: width, position: preferences.position, visible: visible),
                scale: scale, coat: preferences.coat)
        case .walkingCat:
            // It walks on the display's own bottom edge, behind a Dock that
            // is there, like everything else in the wallpaper window.
            return DesktopCompanionView.Content(
                character: .walkingCat, width: (width * CompanionWalkRules.lengthFraction).rounded(),
                base: CGPoint(x: visible.midX, y: 0), scale: scale, coat: preferences.coat)
        }
    }

    /// Turns every active companion's eyes to the pointer. A peeking cat
    /// ducks while the pointer is close; a walking cat's walker decides what
    /// it does. With Reduce Motion the eyes still follow; nothing else moves.
    private func follow(_ location: CGPoint) {
        for (id, origin) in active {
            guard let view = views[id], let content = view.content else { continue }
            let point = CGPoint(x: location.x - origin.x, y: location.y - origin.y)
            if content.character == .walkingCat {
                walkers[id]?.pointerMoved(to: point)
                continue
            }
            let width = content.width
            if motionReduced {
                view.cat.setDucked(false, animated: false)
            } else {
                let distance = view.distanceFromHead(to: point)
                if distance < Self.duckDistance.near * width {
                    view.cat.setDucked(true, animated: true)
                } else if distance > Self.duckDistance.far * width {
                    view.cat.setDucked(false, animated: true)
                }
            }
            view.look(at: point)
        }
    }

    private func scheduleBlink() {
        cancelBlink = schedule(random(Self.blinkInterval)) { [weak self] in
            guard let self else { return }
            self.cancelBlink = nil
            for id in self.active.keys { self.views[id]?.blink() }
            // Also the moment to notice a Dock that moved or changed size:
            // nothing announces that. The refresh arms the next blink, or
            // none when it rested or hid every companion.
            self.refresh()
        }
    }

    private func stopFollowing() {
        pointer.stop()
        pointer.onMove = nil
        cancelBlink?()
        cancelBlink = nil
    }

    private func observeChanges() {
        guard changeObservers.isEmpty else { return }
        let refresh: (Notification) -> Void = { [weak self] _ in self?.refresh() }
        changeObservers = [
            (NotificationCenter.default, NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeBackingPropertiesNotification, object: nil, queue: .main, using: refresh)),
            (NSWorkspace.shared.notificationCenter, NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main,
                using: refresh)),
        ]
    }

    private func stopObservingChanges() {
        for (center, observer) in changeObservers { center.removeObserver(observer) }
        changeObservers.removeAll()
    }
}
