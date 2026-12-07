import AppKit

/// Walks one display's cat along the bottom of its display (#371).
///
/// The walker decides and the layer draws. It acts only when the cat changes
/// what it does: it starts a walk and arms one timer for its end, and in
/// between Core Animation moves the cat. Nothing here runs once per frame.
/// Asleep or stopped, it holds no timer.
final class CompanionWalker {
    enum Activity: Equatable {
        /// Not shown, or not started.
        case stopped
        /// Asleep, because playback is paused.
        case resting
        /// Sitting awake. A timer for walking on is armed, unless motion is
        /// reduced or the display has no room for a walk.
        case sitting
        /// On its way; a timer for its arrival is armed.
        case walking
        /// Standing and looking at a pointer that is near; a timer for losing
        /// interest is armed.
        case watching
        /// Standing for a moment before it walks on: at the end of a walk,
        /// or after the pointer has left. A timer for walking on is armed.
        case pausing
    }

    typealias Schedule = DesktopCompanionCoordinator.Schedule
    /// How long a cat waits before it asks again for the pictures of its walk.
    static let pictureWait: TimeInterval = 0.5
    private typealias Rules = CompanionWalkRules

    private struct Walk {
        var from: CGFloat
        var to: CGFloat
        var start: TimeInterval
        var duration: TimeInterval
        /// The walk ends where a pointer in its way comes near.
        var stopsForPointer: Bool
    }

    let cat: WalkingCatLayer
    private let schedule: Schedule
    private let now: () -> TimeInterval
    private let random: (ClosedRange<Double>) -> Double
    /// Where the cat is drawn on a walk, when it is on screen.
    private let drawnX: () -> CGFloat?

    private(set) var activity = Activity.stopped
    private var range: ClosedRange<CGFloat> = 0...0
    private var reducesMotion = false
    /// Where the cat last stood still. Nil before it was placed.
    private var x: CGFloat?
    /// The walk under way.
    private var walk: Walk?
    /// The pointer in the window's coordinates, as last heard.
    private var pointer: CGPoint?
    /// The cat lost interest in a pointer that stayed near, and does not
    /// stop for it again until the pointer has been away.
    private(set) var isBored = false
    private var cancelTimer: (() -> Void)?

    /// `drawnX` stands in for the screen in tests; left out, the cat's
    /// layer is asked.
    init(cat: WalkingCatLayer, schedule: @escaping Schedule, now: @escaping () -> TimeInterval,
         random: @escaping (ClosedRange<Double>) -> Double, drawnX: (() -> CGFloat?)? = nil) {
        self.cat = cat
        self.schedule = schedule
        self.now = now
        self.random = random
        self.drawnX = drawnX ?? { [weak cat] in cat?.presentedX }
    }

    var hasPendingTimer: Bool { cancelTimer != nil }

    /// Where the cat is now, also in the middle of a walk.
    var currentX: CGFloat {
        guard let walk else { return x ?? range.lowerBound }
        let expected = Rules.position(from: walk.from, to: walk.to, duration: walk.duration,
                                      elapsed: now() - walk.start)
        return Rules.position(drawn: drawnX(), from: walk.from, expected: expected)
    }

    // MARK: - What it is told

    /// The cat is awake: playback runs on its display. Called on every
    /// refresh; an awake cat with nothing changed goes on as it was.
    func wake(range: ClosedRange<CGFloat>, pointer: CGPoint, reducesMotion: Bool) {
        let wasAwake = activity != .stopped && activity != .resting
        // A new drawing (size, scale or coat) ended the walk's animations.
        let interrupted = activity == .walking && cat.stride == nil
        let changed = range != self.range || reducesMotion != self.reducesMotion || interrupted
        self.pointer = pointer
        self.reducesMotion = reducesMotion
        place(in: range)
        if !wasAwake { cat.setAsleep(false) }
        if !wasAwake || changed { sit(for: random(Rules.pauseTime)) }
        look()
    }

    /// The pointer moved, to a point in the window's coordinates.
    func pointerMoved(to point: CGPoint) {
        pointer = point
        guard activity != .stopped, activity != .resting else { return }
        let here = currentX
        let distance = Rules.distance(from: point, toCatAt: here, ground: cat.position.y, height: cat.centerHeight)
        if distance > Rules.pointerDistance.far * cat.width {
            isBored = false
            if activity == .watching { pause() }
        } else if distance < Rules.pointerDistance.near * cat.width, activity == .walking, !isBored {
            settle(at: here)
            watch()
        }
        look()
    }

    /// Playback is paused: the cat sits down where it is and sleeps.
    func rest(range: ClosedRange<CGFloat>) {
        cancel()
        place(in: range)
        settle(at: currentX)
        cat.setAsleep(true)
        cat.look(at: nil, from: currentX)
        isBored = false
        activity = .resting
    }

    /// The cat is not shown: it stays where it is, with no timer.
    func stop() {
        cancel()
        if x != nil { settle(at: currentX) }
        activity = .stopped
    }

    // MARK: - What it does

    /// Keeps the cat inside `range`: the first time it is put somewhere in
    /// it, and a range that changed ends a walk and brings the cat inside.
    private func place(in range: ClosedRange<CGFloat>) {
        let previous = self.range
        self.range = range
        guard x != nil else {
            return settle(at: CGFloat(random(Double(range.lowerBound)...Double(range.upperBound))))
        }
        guard range != previous else { return }
        settle(at: min(max(currentX, range.lowerBound), range.upperBound))
    }

    /// Ends a walk with the cat standing at `x`.
    private func settle(at x: CGFloat) {
        walk = nil
        self.x = x
        cat.halt(at: x)
    }

    /// Sits down, and walks on after `delay` when there is somewhere to go.
    private func sit(for delay: TimeInterval) {
        cancel()
        settle(at: currentX)
        cat.setPose(.sitting)
        activity = .sitting
        guard !reducesMotion, range.upperBound - range.lowerBound >= Rules.minimumStride * cat.width else { return }
        after(delay) { [weak self] in self?.walkOn() }
    }

    /// Starts the next walk, or looks at a pointer that is near.
    private func walkOn() {
        // The steps of a walk are pictures that are drawn once, in the
        // background: until they are there the cat stays as it is.
        guard cat.isReadyToWalk else { return after(Self.pictureWait) { [weak self] in self?.walkOn() } }
        let here = currentX
        guard !reducesMotion,
              let target = Rules.target(from: here, in: range, length: cat.width,
                                        pick: CGFloat(random(Double(range.lowerBound)...Double(range.upperBound))))
        else { return sit(for: 0) }
        var destination = target, stops = false
        if let pointer, !isBored {
            let ground = cat.position.y, height = cat.centerHeight
            if Rules.distance(from: pointer, toCatAt: here, ground: ground, height: height)
                < Rules.pointerDistance.near * cat.width {
                settle(at: here)
                return watch()
            }
            if let stop = Rules.stop(for: pointer, from: here, to: target, ground: ground, height: height,
                                     length: cat.width) {
                destination = stop
                stops = true
            }
        }
        let duration = Rules.duration(from: here, to: destination, length: cat.width, speed: WalkingCatLayer.speed)
        // A cat that faces the other way turns round before it sets off.
        let turn = cat.walk(from: here, to: destination, duration: duration)
        walk = Walk(from: here, to: destination, start: now() + turn, duration: duration, stopsForPointer: stops)
        activity = .walking
        look()
        after(turn + duration) { [weak self] in self?.arrived() }
    }

    private func arrived() {
        guard let walk else { return }
        settle(at: walk.to)
        if walk.stopsForPointer, !isBored { return watch() }
        // It stands for a moment before the next walk.
        decide(otherwise: pause)
    }

    /// After a walk, or after losing interest: sits down for a while, or
    /// goes on with `next`.
    private func decide(otherwise next: () -> Void) {
        if random(0...1) < Rules.sitChance {
            sit(for: random(Rules.sitTime))
        } else {
            next()
        }
    }

    /// Stands where it is for a moment, then walks on. A cat that turned
    /// round the instant it arrived looked like a toy on a rail.
    private func pause() {
        cat.setPose(.standing)
        activity = .pausing
        after(random(Rules.pauseTime)) { [weak self] in self?.walkOn() }
    }

    /// Stands on the pointer's side with its head turned to the viewer,
    /// until the pointer leaves or the cat loses interest.
    private func watch() {
        cat.setPose(.watching)
        if let pointer, let x, pointer.x != x { cat.setFacing(pointer.x < x ? -1 : 1, animated: true) }
        activity = .watching
        look()
        after(random(Rules.watchTime)) { [weak self] in
            guard let self else { return }
            self.isBored = true
            // It has stood long enough: it walks off at once.
            self.decide(otherwise: self.walkOn)
        }
    }

    private func look() {
        guard activity != .stopped, activity != .resting else { return }
        cat.look(at: pointer, from: currentX)
    }

    private func after(_ delay: TimeInterval, _ action: @escaping () -> Void) {
        cancel()
        cancelTimer = schedule(delay) { [weak self] in
            self?.cancelTimer = nil
            action()
        }
    }

    private func cancel() {
        cancelTimer?()
        cancelTimer = nil
    }
}
