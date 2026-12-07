import AppKit
import QuartzCore

/// The walking cat (#371): a cat seen from the side that walks along the
/// bottom of a display, stands, sits and sleeps, with a head turned to the
/// viewer whose eyes can look at a point. Original artwork, drawn with shape
/// layers.
///
/// The drawing is described in a design space 200 units long, facing right.
/// Its origin is on the ground under the middle of the body, with y up; the
/// layer's `position` is that point.
///
/// Walking is a set of Core Animation animations that end by themselves: the
/// move along the ground, the legs, the tail and a slight bob. The app does
/// nothing while they run. Like the peeking cat, this layer reads no input
/// and holds no timer: it is told where to walk and look and when to stop,
/// sit, blink and sleep.
final class WalkingCatLayer: CALayer {
    enum Pose: Equatable { case standing, sitting }

    /// A walk as it was started.
    struct Stride: Equatable {
        var from: CGFloat
        var to: CGFloat
        var duration: TimeInterval
    }

    static let designLength: CGFloat = 200
    /// Body lengths walked in a second.
    static let speed: CGFloat = 0.45
    /// The time of one walk cycle: every leg forward and back once.
    static let cycle: TimeInterval = 0.76

    /// The cat's length in points.
    private(set) var width: CGFloat = 0
    private(set) var palette: CompanionPalette?
    private(set) var pose = Pose.sitting
    /// 1 facing right, -1 facing left.
    private(set) var facing: CGFloat = 1
    private(set) var isAsleep = false
    /// The walk in progress, as far as this layer was told.
    private(set) var stride: Stride?

    /// Mirrors the whole figure when the cat faces left.
    private let flip = CALayer()
    /// Everything but the eyes. A bitmap while the cat is still.
    private let fur = CALayer()
    private let standing = CALayer()
    private let sitting = CALayer()
    private let headFur = CALayer()
    private let eyeHolder = CALayer()
    private let tail = CALayer()
    /// Far hind, far front, near hind, near front.
    private let legs = [CALayer(), CALayer(), CALayer(), CALayer()]
    private let eyes = [CompanionEye(side: -1), CompanionEye(side: 1)]
    private var unit: CGFloat = 1

    // Design-space measures.
    private enum Design {
        /// The head's units in the body's units.
        static let headScale: CGFloat = 0.42
        /// Where the head's design origin is, standing and sitting.
        static let standingHead = CGPoint(x: 56, y: 88)
        static let sittingHead = CGPoint(x: 18, y: 106)
        static let tailBase = CGPoint(x: -70, y: 64)
        static let hipHeight: CGFloat = 41
        /// Far hind, far front, near hind, near front.
        static let hips: [CGFloat] = [-44, 38, -56, 28]
        /// How far a leg swings from straight down, in radians.
        static let swing: CGFloat = 0.42
        /// The pupils are at full reach when the point is this many lengths away.
        static let falloffLengths: CGFloat = 1.6
        static let furBounds = CGRect(x: -130, y: -10, width: 260, height: 190)
    }

    override init() {
        super.init()
        for layer in [self, flip, fur, standing, sitting, headFur, eyeHolder, tail] + legs {
            layer.actions = CompanionArt.noActions
        }
        addSublayer(flip)
        flip.addSublayer(fur)
        fur.addSublayer(standing)
        fur.addSublayer(sitting)
        fur.addSublayer(headFur)
        flip.addSublayer(eyeHolder)
        for eye in eyes { eyeHolder.addSublayer(eye.container) }
        standing.isHidden = true
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) { nil }

    // MARK: - Drawing

    /// Draws the cat `width` points long for a display of `scale`. Called
    /// again only when the size, the scale or the coat changes. A walk in
    /// progress ends: the one who started it starts another.
    func build(width: CGFloat, scale: CGFloat, palette: CompanionPalette) {
        guard width != self.width || scale != contentsScale || palette != self.palette else { return }
        self.width = width
        self.palette = palette
        unit = width / Self.designLength
        contentsScale = scale
        endWalkAnimations()
        stride = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fur.bounds = rect(Design.furBounds)
        fur.anchorPoint = .zero
        fur.position = fur.bounds.origin
        fur.shadowColor = palette.rim
        fur.shadowOpacity = 1
        fur.shadowRadius = 2.2 * unit
        fur.shadowOffset = .zero
        fur.rasterizationScale = scale
        fur.shouldRasterize = true
        buildStanding(palette, scale: scale)
        buildSitting(palette, scale: scale)
        let head = CatHeadArt(unit: unit * Design.headScale, scale: scale)
        headFur.sublayers?.forEach { $0.removeFromSuperlayer() }
        head.add(to: headFur, palette: palette)
        for eye in eyes {
            eye.build(unit: head.unit, center: head.point(eye.side * CatHeadArt.eyeCenter.x, CatHeadArt.eyeCenter.y),
                      scale: scale, palette: palette)
            eye.setClosed(isAsleep)
        }
        apply(pose)
        CATransaction.commit()
    }

    private func shape(_ path: CGPath, fill: CGColor?, stroke: CGColor? = nil, lineWidth: CGFloat = 0,
                       scale: CGFloat) -> CAShapeLayer {
        CompanionArt.shape(path, fill: fill, stroke: stroke, lineWidth: lineWidth * unit, scale: scale)
    }

    private func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: x * unit, y: y * unit)
    }

    private func rect(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX * unit, y: rect.minY * unit, width: rect.width * unit, height: rect.height * unit)
    }

    private func capsule(_ rect: CGRect) -> CGPath {
        let radius = min(rect.width, rect.height) / 2 * unit
        return CGPath(roundedRect: self.rect(rect), cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    private func buildStanding(_ palette: CompanionPalette, scale: CGFloat) {
        standing.sublayers?.forEach { $0.removeFromSuperlayer() }
        tail.sublayers?.forEach { $0.removeFromSuperlayer() }
        legs.forEach { $0.sublayers?.forEach { $0.removeFromSuperlayer() } }

        // The tail turns about its base: its shape is drawn from there.
        tail.position = point(Design.tailBase.x, Design.tailBase.y)
        let curve = CGMutablePath()
        curve.move(to: point(4, 0))
        curve.addCurve(to: point(-30, 48), control1: point(-26, -2), control2: point(-36, 22))
        curve.addQuadCurve(to: point(-18, 62), control: point(-28, 60))
        tail.addSublayer(shape(curve, fill: nil, stroke: palette.fur, lineWidth: 12, scale: scale))
        standing.addSublayer(tail)

        // A leg turns about its hip: its shapes hang down from there.
        for (index, leg) in legs.enumerated() {
            let near = index >= 2
            leg.position = point(Design.hips[index], Design.hipHeight)
            leg.addSublayer(shape(capsule(CGRect(x: -7, y: -Design.hipHeight + 4, width: 14, height: Design.hipHeight)),
                                  fill: near ? palette.fur : palette.shadedFur, scale: scale))
            leg.addSublayer(shape(CGPath(ellipseIn: rect(CGRect(x: -8, y: -Design.hipHeight, width: 22, height: 12)),
                                         transform: nil),
                                  fill: near ? palette.paw : palette.shadedFur, scale: scale))
        }
        standing.addSublayer(legs[0])
        standing.addSublayer(legs[1])
        standing.addSublayer(shape(capsule(CGRect(x: -78, y: 36, width: 126, height: 50)), fill: palette.fur,
                                   scale: scale))
        if let stripes = palette.stripes {
            let marks = CGMutablePath()
            for x in [-52, -32, -12] as [CGFloat] {
                marks.move(to: point(x, 84))
                marks.addLine(to: point(x + 3, 71))
            }
            standing.addSublayer(shape(marks, fill: nil, stroke: stripes, lineWidth: 5, scale: scale))
        }
        standing.addSublayer(legs[2])
        standing.addSublayer(legs[3])
    }

    private func buildSitting(_ palette: CompanionPalette, scale: CGFloat) {
        sitting.sublayers?.forEach { $0.removeFromSuperlayer() }
        // The tail lies on the ground behind the cat and curls up at its end.
        let curve = CGMutablePath()
        curve.move(to: point(-40, 8))
        curve.addCurve(to: point(-90, 26), control1: point(-66, 4), control2: point(-92, 4))
        sitting.addSublayer(shape(curve, fill: nil, stroke: palette.fur, lineWidth: 12, scale: scale))
        // The haunch, then the upright body.
        sitting.addSublayer(shape(CGPath(ellipseIn: rect(CGRect(x: -58, y: 0, width: 74, height: 56)), transform: nil),
                                  fill: palette.fur, scale: scale))
        sitting.addSublayer(shape(CGPath(ellipseIn: rect(CGRect(x: -46, y: 2, width: 84, height: 96)), transform: nil),
                                  fill: palette.fur, scale: scale))
        if let stripes = palette.stripes {
            let marks = CGMutablePath()
            for (x, y) in [(-41, 62), (-45, 48), (-45, 34)] as [(CGFloat, CGFloat)] {
                marks.move(to: point(x, y))
                marks.addLine(to: point(x + 12, y - 3))
            }
            sitting.addSublayer(shape(marks, fill: nil, stroke: stripes, lineWidth: 5, scale: scale))
        }
        // The front legs, straight down from the chest, and their paws.
        for x in [6, 26] as [CGFloat] {
            sitting.addSublayer(shape(capsule(CGRect(x: x - 7, y: 2, width: 14, height: 50)), fill: palette.fur,
                                      stroke: palette.line, lineWidth: 1, scale: scale))
            sitting.addSublayer(shape(CGPath(ellipseIn: rect(CGRect(x: x - 9, y: 0, width: 22, height: 12)),
                                             transform: nil),
                                      fill: palette.paw, stroke: palette.line, lineWidth: 1, scale: scale))
        }
    }

    private func apply(_ pose: Pose) {
        standing.isHidden = pose != .standing
        sitting.isHidden = pose != .sitting
        let head = pose == .standing ? Design.standingHead : Design.sittingHead
        headFur.position = point(head.x, head.y)
        eyeHolder.position = headFur.position
    }

    // MARK: - Behaviour

    /// Stands up or sits down, at once. Sitting down ends a walk.
    func setPose(_ next: Pose) {
        guard next != pose else { return }
        CATransaction.begin()
        defer { CATransaction.commit() }
        if next == .sitting { halt(at: position.x) }
        pose = next
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        apply(next)
        CATransaction.commit()
    }

    /// Turns the cat to the right (1) or to the left (-1).
    func setFacing(_ next: CGFloat, animated: Bool) {
        let next: CGFloat = next < 0 ? -1 : 1
        guard next != facing else { return }
        let previous = facing
        facing = next
        // The new facing and the turn towards it reach the screen together.
        CATransaction.begin()
        defer { CATransaction.commit() }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        flip.transform = CATransform3DMakeScale(next, 1, 1)
        CATransaction.commit()
        flip.removeAnimation(forKey: "turn")
        guard animated else { return }
        let turn = CABasicAnimation(keyPath: "transform.scale.x")
        turn.fromValue = previous
        turn.toValue = next
        turn.duration = 0.22
        turn.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        flip.add(turn, forKey: "turn")
    }

    /// Walks along the ground from `from` to `to` (the x of `position`) in
    /// `duration` seconds, standing and facing where it goes. Every
    /// animation ends with the walk; the cat then stands at `to`.
    func walk(from: CGFloat, to: CGFloat, duration: TimeInterval) {
        // One transaction for the whole start. The layer's own place is the
        // walk's end from here on; sent ahead of the animations, it would
        // show the cat there for a frame.
        CATransaction.begin()
        defer { CATransaction.commit() }
        endWalkAnimations()
        setPose(.standing)
        setFacing(to < from ? -1 : 1, animated: true)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        position.x = to
        // Moving parts would be drawn into the bitmap again for every frame.
        fur.shouldRasterize = false
        CATransaction.commit()
        stride = Stride(from: from, to: to, duration: duration)
        guard duration > 0, from != to else { return }

        let move = CABasicAnimation(keyPath: "position.x")
        move.fromValue = from
        move.toValue = to
        move.duration = duration
        add(move, forKey: "walk")

        for (index, leg) in legs.enumerated() {
            let step = CAKeyframeAnimation(keyPath: "transform.rotation.z")
            step.values = [Design.swing, -Design.swing, Design.swing]
            step.keyTimes = [0, 0.5, 1]
            step.timingFunctions = [CAMediaTimingFunction(name: .easeInEaseOut),
                                    CAMediaTimingFunction(name: .easeInEaseOut)]
            step.duration = Self.cycle
            step.repeatDuration = duration
            // Diagonal legs move together.
            if index == 0 || index == 3 { step.timeOffset = Self.cycle / 2 }
            leg.add(step, forKey: "walk")
        }
        let sway = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        sway.values = [-0.1, 0.12, -0.1]
        sway.keyTimes = [0, 0.5, 1]
        sway.duration = Self.cycle * 2
        sway.repeatDuration = duration
        tail.add(sway, forKey: "walk")
        let bob = CAKeyframeAnimation(keyPath: "position.y")
        bob.values = [0, 1.6 * unit, 0]
        bob.keyTimes = [0, 0.5, 1]
        bob.duration = Self.cycle / 2
        bob.repeatDuration = duration
        standing.add(bob, forKey: "walk")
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
        fur.shouldRasterize = true
        CATransaction.commit()
    }

    private func endWalkAnimations() {
        removeAnimation(forKey: "walk")
        flip.removeAnimation(forKey: "turn")
        for layer in legs + [tail, standing] { layer.removeAnimation(forKey: "walk") }
    }

    /// Where the cat is drawn on its walk right now, when it is on screen.
    /// Asked before the walk's first frame, the layer answers with its own
    /// place, the walk's end: `CompanionWalkRules.position(drawn:from:expected:)`
    /// tells the two apart.
    var presentedX: CGFloat? {
        guard animation(forKey: "walk") != nil else { return nil }
        return presentation()?.position.x
    }

    /// Whether the walk's animations are attached.
    var isWalking: Bool { animation(forKey: "walk") != nil }

    /// The animations of the walk under way: the move, the legs, the tail
    /// and the bob.
    var walkAnimations: [CAAnimation] {
        ([self] + legs + [tail, standing]).compactMap { $0.animation(forKey: "walk") }
    }

    /// Turns the eyes to a point in the superlayer's coordinates, for a cat
    /// that is at `x` there. Nil looks straight ahead.
    func look(at point: CGPoint?, from x: CGFloat) {
        let head = pose == .standing ? Design.standingHead : Design.sittingHead
        let headUnit = unit * Design.headScale
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for eye in eyes {
            var offset = CGSize.zero
            if let point {
                // In the figure's own space, which is mirrored when it faces left.
                let target = CGPoint(x: facing * (point.x - x), y: point.y - position.y)
                let center = CGPoint(x: head.x * unit + eye.side * CatHeadArt.eyeCenter.x * headUnit,
                                     y: head.y * unit + CatHeadArt.eyeCenter.y * headUnit)
                offset = CompanionGaze.offset(
                    toward: target, from: center,
                    reach: CGSize(width: CompanionEye.reach.width * headUnit,
                                  height: CompanionEye.reach.height * headUnit),
                    falloff: Design.falloffLengths * width)
            }
            eye.offset = offset
        }
        CATransaction.commit()
    }

    /// The pupils' offsets from the middle of their eyes in the figure's own
    /// space, left then right. Facing left, a positive width points left.
    var pupilOffsets: [CGSize] { eyes.map(\.offset) }

    var eyesAreOpen: Bool { eyes.allSatisfy(\.isOpen) }

    /// The middle of the cat above the ground, for deciding how near a point is.
    var centerHeight: CGFloat { 60 * unit }

    /// Asleep, the cat sits with closed eyes.
    func setAsleep(_ asleep: Bool) {
        guard asleep != isAsleep else { return }
        isAsleep = asleep
        if asleep { setPose(.sitting) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for eye in eyes { eye.setClosed(asleep) }
        CATransaction.commit()
    }

    /// One blink. Nothing happens while the cat sleeps.
    func blink() {
        guard !isAsleep else { return }
        for eye in eyes { eye.blink() }
    }

    /// Whether an animation of the cat's own is running.
    var isAnimating: Bool {
        isWalking || flip.animation(forKey: "turn") != nil || eyes.contains(where: \.isBlinking)
    }
}
