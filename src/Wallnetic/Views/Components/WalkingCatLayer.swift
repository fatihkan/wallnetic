import AppKit
import QuartzCore

/// The walking cat (#371): a cat seen from the side that walks along the
/// bottom of a display, stands, sits and sleeps, with eyes that can look at
/// a point. Original artwork: pictures of the model in `CatModel`.
///
/// The cat faces right in its pictures; facing left, they are mirrored. The
/// layer's `position` is on the ground under the middle of the cat, with
/// y up.
///
/// Walking is two Core Animation animations that end by themselves: the
/// move along the ground, and the pictures of the walk's steps in turn. A
/// turn to the other side is pictures too: the cat comes round with its
/// front past the viewer, and where it faces the viewer the pictures change
/// to their mirror images. The app does nothing while they run. Like the
/// peeking cat, this layer reads no input and holds no timer: it is told
/// where to walk and look and when to stop, sit, blink and sleep.
final class WalkingCatLayer: CALayer {
    enum Pose: Equatable {
        /// On its four legs, looking where it goes.
        case standing
        /// On its four legs, with its head turned to the viewer.
        case watching
        case sitting
    }

    /// A walk as it was started.
    struct Stride: Equatable {
        var from: CGFloat
        var to: CGFloat
        var duration: TimeInterval
    }

    typealias Coat = DesktopCompanionSettings.Coat

    /// The model's units along the cat's length: its tail and its whiskers
    /// reach a little past half its length from its middle.
    static let unitsPerLength: CGFloat = 1.12
    /// The time of one walk cycle: every leg forward and back once.
    static let cycle: TimeInterval = 0.8
    /// Body lengths walked in a second: as far as the model's feet go back
    /// under it in a cycle, so that a foot on the ground stays where it is.
    static let speed: CGFloat = {
        let turn = CatModel.view(of: .stand).yaw * .pi / 180
        return CGFloat(CatModel.stride * cos(turn)) / unitsPerLength / CGFloat(cycle)
    }()
    /// The time a picture of a walk or of a turn shows.
    static let pictureTime: TimeInterval = cycle / TimeInterval(CatModel.walkSteps)
    /// The pupils are at full reach when the point is this many lengths away.
    static let falloffLengths: CGFloat = 1.6
    /// The middle of the cat above the ground, as a share of its length.
    static let centerHeightFraction: CGFloat = 0.3

    /// The cat's length in points.
    private(set) var width: CGFloat = 0
    private(set) var coat: Coat?
    private(set) var pose = Pose.sitting
    /// 1 facing right, -1 facing left.
    private(set) var facing: CGFloat = 1
    private(set) var isAsleep = false
    /// The walk in progress, as far as this layer was told.
    private(set) var stride: Stride?
    /// The pupils' offsets from the middle of their eyes in the figure's own
    /// space, left then right. Facing left, a positive width points left.
    private(set) var pupilOffsets: [CGSize] = [.zero, .zero]

    /// Mirrors the figure when the cat faces left, and puts a cat that is
    /// still on whole pixels.
    private let flip = CALayer()
    private let figure: CatFigureLayer
    private var scale: CGFloat = 1
    /// When the turn that was started last is over, in `CACurrentMediaTime`.
    private var turnEnd: CFTimeInterval = 0
    /// Where the eyes are in the model for each pose, left then right.
    private static let eyeMiddles: [Pose: [CGPoint]] = [
        .standing: CatModel.eyeMiddles(of: .stand), .watching: CatModel.eyeMiddles(of: .watch),
        .sitting: CatModel.eyeMiddles(of: .sit),
    ]

    init(frames: CatFrameSource? = CatRenderer.shared) {
        figure = CatFigureLayer(source: frames)
        super.init()
        actions = CompanionArt.noActions
        flip.actions = CompanionArt.noActions
        addSublayer(flip)
        flip.addSublayer(figure)
    }

    override init(layer: Any) {
        figure = CatFigureLayer(source: nil)
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) { nil }

    // MARK: - Drawing

    /// Shows the cat `width` points long for a display of `scale`. Its
    /// pictures are drawn again only when the size, the scale or the coat
    /// changes: first the one it shows now, then the steps of the walk,
    /// then the other poses. A walk in progress ends: the one who started
    /// it starts another.
    func build(width: CGFloat, scale: CGFloat, coat: Coat) {
        guard width != self.width || scale != self.scale || coat != self.coat else { return }
        self.width = width
        self.scale = scale
        self.coat = coat
        contentsScale = scale
        endWalkAnimations()
        endTurn()
        stride = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        figure.show(picture)
        figure.prepare(.init(coat: coat, pixelsPerUnit: width / Self.unitsPerLength * scale, scale: scale),
                       poses: [[picture], Self.walkPictures, [.sit, .watch, .sleep]])
        snap()
        showEyes()
        CATransaction.commit()
    }

    /// Drops the pictures of a cat that is not shown. It keeps its place.
    func clear() {
        endWalkAnimations()
        endTurn()
        stride = nil
        figure.clear()
        width = 0
        coat = nil
    }

    /// The picture of the cat as it is now.
    private var picture: CatPose {
        if isAsleep { return .sleep }
        switch pose {
        case .standing: return .stand
        case .watching: return .watch
        case .sitting: return .sit
        }
    }

    private var pointsPerUnit: CGFloat { width / Self.unitsPerLength }

    /// How far a pupil goes from the middle of its eye.
    var reach: CGSize {
        CGSize(width: CGFloat(CatModel.gazeReach.x * CatModel.eyeSize.x) * pointsPerUnit,
               height: CGFloat(CatModel.gazeReach.y * CatModel.eyeSize.y) * pointsPerUnit)
    }

    private func showEyes() {
        figure.eyes = CatEyes(offsets: pupilOffsets, reach: reach)
    }

    /// A cat that is still lies on whole pixels: a picture between two
    /// pixels would be blurred. A walking one moves with its place.
    private func snap() {
        let x = position.x
        flip.position.x = isWalking ? 0 : (x * scale).rounded() / scale - x
    }

    // MARK: - Behaviour

    /// Stands up, turns its head or sits down, at once. Sitting down ends a
    /// walk and a turn.
    func setPose(_ next: Pose) {
        guard next != pose else { return }
        CATransaction.begin()
        defer { CATransaction.commit() }
        if next == .sitting {
            halt(at: position.x)
            endTurn()
        }
        pose = next
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        figure.show(picture)
        CATransaction.commit()
    }

    /// Turns the cat to the right (1) or to the left (-1). Animated, a cat
    /// on its legs turns round where it stands, and the time that takes is
    /// returned: 0 for a cat that faces there already, and for one that
    /// faces there at once because it sits, sleeps or has no pictures of a
    /// turn yet.
    @discardableResult
    func setFacing(_ next: CGFloat, animated: Bool) -> TimeInterval {
        let next: CGFloat = next < 0 ? -1 : 1
        guard next != facing else { return 0 }
        let previous = facing
        facing = next
        // The new facing and the turn towards it reach the screen together.
        CATransaction.begin()
        defer { CATransaction.commit() }
        endTurn()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        flip.transform = CATransform3DMakeScale(next, 1, 1)
        CATransaction.commit()
        guard animated, !isAsleep, pose != .sitting else { return 0 }
        // Round to the front as it faced, and on as it faces now: the same
        // pictures mirrored, in the order back. A cat that then looks at
        // the viewer leaves out the last one, in which its head has turned
        // away again.
        let front = CatPose.turning
        let poses = front + front.dropLast().reversed().dropLast(pose == .watching ? 1 : 0)
        let start = CACurrentMediaTime()
        guard figure.play(poses, interval: Self.pictureTime, from: start) else { return 0 }
        let duration = Self.pictureTime * TimeInterval(poses.count)
        let turn = CAKeyframeAnimation(keyPath: "transform.scale.x")
        turn.values = [previous, next]
        turn.keyTimes = [0, NSNumber(value: Double(front.count) / Double(poses.count)), 1]
        turn.calculationMode = .discrete
        turn.duration = duration
        turn.beginTime = flip.convertTime(start, from: nil)
        flip.add(turn, forKey: "turn")
        turnEnd = start + duration
        return duration
    }

    /// Walks along the ground from `from` to `to` (the x of `position`) in
    /// `duration` seconds, standing and facing where it goes. Both
    /// animations end with the walk; the cat then stands at `to`. A cat
    /// that faces the other way turns round first, where it stands, and
    /// sets off when it has: the time of that turn is returned, and the
    /// walk ends that much later.
    @discardableResult
    func walk(from: CGFloat, to: CGFloat, duration: TimeInterval) -> TimeInterval {
        // One transaction for the whole start. The layer's own place is the
        // walk's end from here on; sent ahead of the animations, it would
        // show the cat there for a frame.
        CATransaction.begin()
        defer { CATransaction.commit() }
        endWalkAnimations()
        setPose(.standing)
        let turn = setFacing(to < from ? -1 : 1, animated: true)
        let still = flip.position.x
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        position.x = to
        CATransaction.commit()
        stride = Stride(from: from, to: to, duration: duration)
        if duration > 0, from != to {
            let move = CABasicAnimation(keyPath: "position.x")
            move.fromValue = from
            move.toValue = to
            move.duration = duration
            if turn > 0 {
                // Until the turn is over the cat is at the walk's start.
                move.beginTime = convertTime(turnEnd, from: nil)
                move.fillMode = .backwards
            }
            add(move, forKey: "walk")
            figure.run(CatPose.walkCycle, period: Self.cycle, for: duration, from: turn > 0 ? turnEnd : nil)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        snap()
        CATransaction.commit()
        if turn > 0, isWalking {
            // And on the whole pixels it stood on.
            let hold = CABasicAnimation(keyPath: "position.x")
            hold.fromValue = still
            hold.toValue = still
            hold.duration = turn
            flip.add(hold, forKey: "hold")
        }
        return turn
    }

    /// Stops a walk with the cat at `x`, standing still.
    func halt(at x: CGFloat) {
        CATransaction.begin()
        defer { CATransaction.commit() }
        endWalkAnimations()
        stride = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        position.x = x
        snap()
        CATransaction.commit()
    }

    /// A turn goes on when a walk ends: the cat is where it stood.
    private func endWalkAnimations() {
        removeAnimation(forKey: "walk")
        flip.removeAnimation(forKey: "hold")
        figure.stopRunning()
    }

    private func endTurn() {
        flip.removeAnimation(forKey: "turn")
        figure.stopPlaying()
    }

    /// Where the cat is drawn on its walk right now, when it is on screen.
    /// Asked before the walk's first frame, the layer answers with its own
    /// place, the walk's end: `CompanionWalkRules.position(drawn:from:expected:)`
    /// tells the two apart.
    var presentedX: CGFloat? {
        guard animation(forKey: "walk") != nil else { return nil }
        return presentation()?.position.x
    }

    /// Whether the walk's move is attached.
    var isWalking: Bool { animation(forKey: "walk") != nil }

    /// The pictures a walk needs: the standing cat, the steps of the walk
    /// and the turn to the other side.
    private static let walkPictures: [CatPose] = [.stand] + CatPose.walkCycle + CatPose.turning

    /// Whether the pictures of a walk are there. A cat that set off before
    /// would glide along standing, and flip over to turn round.
    var isReadyToWalk: Bool { figure.isReady(for: Self.walkPictures) }

    /// The animations of the walk under way: the move, and the pictures of
    /// its steps once they are there.
    var walkAnimations: [CAAnimation] {
        [animation(forKey: "walk"), figure.runAnimation].compactMap { $0 }
    }

    /// The animations of the turn under way: the pictures, and the change
    /// to their mirror images.
    var turnAnimations: [CAAnimation] {
        [figure.playAnimation, flip.animation(forKey: "turn")].compactMap { $0 }
    }

    /// Turns the eyes to a point in the superlayer's coordinates, for a cat
    /// that is at `x` there. Nil looks straight ahead.
    func look(at point: CGPoint?, from x: CGFloat) {
        let unit = pointsPerUnit, reach = reach
        pupilOffsets = (Self.eyeMiddles[pose] ?? []).map { middle in
            guard let point else { return .zero }
            // In the figure's own space, which is mirrored when it faces left.
            let target = CGPoint(x: facing * (point.x - x), y: point.y - position.y)
            let eye = CGPoint(x: middle.x * unit, y: middle.y * unit)
            return CompanionGaze.offset(toward: target, from: eye, reach: reach, falloff: Self.falloffLengths * width)
        }
        showEyes()
    }

    var eyesAreOpen: Bool { !isAsleep }

    /// The middle of the cat above the ground, for deciding how near a point is.
    var centerHeight: CGFloat { Self.centerHeightFraction * width }

    /// Asleep, the cat lies down with closed eyes; it wakes sitting.
    func setAsleep(_ asleep: Bool) {
        guard asleep != isAsleep else { return }
        isAsleep = asleep
        if asleep { setPose(.sitting) }
        figure.endBlink()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        figure.show(picture)
        CATransaction.commit()
    }

    /// One blink. Nothing happens while the cat sleeps.
    func blink() {
        guard !isAsleep else { return }
        figure.blink()
    }

    /// Whether an animation of the cat's own is running.
    var isAnimating: Bool {
        isWalking || flip.animation(forKey: "turn") != nil || figure.isBlinking
    }
}
