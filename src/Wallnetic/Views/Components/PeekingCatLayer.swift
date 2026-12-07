import AppKit
import QuartzCore

/// The peeking cat (#370): a cat that looks over an edge, with eyes that can
/// look at a point. Original artwork, drawn with shape layers.
///
/// The drawing is described in a design space 200 units wide. Its origin is
/// the middle of the edge the cat looks over, with y up; the layer's
/// `position` is that point. What lies under the edge is drawn too (the paws'
/// lower half, the body), because in the middle of a display the edge is the
/// top of the Dock and not the end of the window.
///
/// The cat never reads input and holds no timer: it is told where to look,
/// when to blink, duck and sleep.
final class PeekingCatLayer: CALayer {
    typealias Palette = CompanionPalette

    static let designWidth: CGFloat = 200

    /// The cat's width in points.
    private(set) var width: CGFloat = 0
    private(set) var palette: Palette?
    private(set) var isAsleep = false
    private(set) var isDucked = false

    /// The head with its eyes; it moves down when the cat ducks.
    private let figure = CALayer()
    /// The head's shapes, which never change, kept as one bitmap.
    private let fur = CALayer()
    /// The paws stay on the edge, in front of the head.
    private let paws = CALayer()
    private let eyes = [CompanionEye(side: -1), CompanionEye(side: 1)]
    private var unit: CGFloat = 1

    // Design-space measures.
    private enum Design {
        /// The pupils are at full reach when the point is this many cat widths away.
        static let falloffWidths: CGFloat = 2.2
        static let duckDepth: CGFloat = 20
        static let furBounds = CGRect(x: -132, y: -380, width: 264, height: 520)
    }

    override init() {
        super.init()
        actions = CompanionArt.noActions
        figure.actions = CompanionArt.noActions
        fur.actions = CompanionArt.noActions
        paws.actions = CompanionArt.noActions
        addSublayer(figure)
        figure.addSublayer(fur)
        for eye in eyes { figure.addSublayer(eye.container) }
        addSublayer(paws)
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) { nil }

    // MARK: - Drawing

    /// Draws the cat `width` points wide for a display of `scale`. Called
    /// again only when the size, the scale or the coat changes.
    func build(width: CGFloat, scale: CGFloat, palette: Palette) {
        guard width != self.width || scale != contentsScale || palette != self.palette else { return }
        self.width = width
        self.palette = palette
        unit = width / Self.designWidth
        contentsScale = scale
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let head = CatHeadArt(unit: unit, scale: scale)
        buildFur(head, palette)
        for eye in eyes {
            eye.build(unit: unit, center: head.point(eye.side * CatHeadArt.eyeCenter.x, CatHeadArt.eyeCenter.y),
                      scale: scale, palette: palette)
        }
        figure.position = CGPoint(x: 0, y: isDucked ? -Design.duckDepth * unit : 0)
        for eye in eyes { eye.setClosed(isAsleep) }
        CATransaction.commit()
    }

    private func buildFur(_ head: CatHeadArt, _ palette: Palette) {
        fur.sublayers?.forEach { $0.removeFromSuperlayer() }
        paws.sublayers?.forEach { $0.removeFromSuperlayer() }
        // Sublayers use design coordinates: the bounds' origin puts (0, 0)
        // on the edge.
        fur.bounds = head.rect(Design.furBounds)
        fur.anchorPoint = .zero
        fur.position = fur.bounds.origin
        fur.shadowColor = palette.rim
        fur.shadowOpacity = 1
        fur.shadowRadius = 2.5 * unit
        fur.shadowOffset = .zero
        fur.shouldRasterize = true
        fur.rasterizationScale = head.scale

        // The body, down to wherever the window ends.
        fur.addSublayer(head.shape(CGPath(roundedRect: head.rect(CGRect(x: -78, y: -380, width: 156, height: 400)),
                                          cornerWidth: 40 * unit, cornerHeight: 40 * unit, transform: nil),
                                   fill: palette.fur))
        head.add(to: fur, palette: palette)
        // Paws hooked over the edge: their lower half is under it.
        for side in [-1.0, 1.0] as [CGFloat] {
            paws.addSublayer(head.shape(
                CGPath(ellipseIn: head.rect(CGRect(x: side * 64 - 26, y: -15, width: 52, height: 34)), transform: nil),
                fill: palette.paw, stroke: palette.line, lineWidth: 1.2))
            let toes = CGMutablePath()
            head.addLine(to: toes, from: (side * 64 - 8.5, -6), to: (side * 64 - 8.5, 8))
            head.addLine(to: toes, from: (side * 64 + 8.5, -6), to: (side * 64 + 8.5, 8))
            paws.addSublayer(head.shape(toes, fill: nil, stroke: palette.line, lineWidth: 1.6))
        }
    }

    // MARK: - Behaviour

    /// Turns the eyes to a point in this layer's coordinates (its origin is
    /// the middle of the edge). Nil looks straight ahead.
    func look(at point: CGPoint?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for eye in eyes {
            var offset = CGSize.zero
            if let point {
                let center = CGPoint(x: eye.side * CatHeadArt.eyeCenter.x * unit,
                                     y: CatHeadArt.eyeCenter.y * unit + figure.position.y)
                offset = CompanionGaze.offset(
                    toward: point, from: center,
                    reach: CGSize(width: CompanionEye.reach.width * unit, height: CompanionEye.reach.height * unit),
                    falloff: Design.falloffWidths * width)
            }
            eye.offset = offset
        }
        CATransaction.commit()
    }

    /// The pupils' offsets from the middle of their eyes, left then right.
    var pupilOffsets: [CGSize] { eyes.map(\.offset) }

    /// Whether the open eyes are drawn, and not the lines of closed ones.
    var eyesAreOpen: Bool { eyes.allSatisfy(\.isOpen) }

    /// Where the middle of the head is, for deciding how near a point is.
    var headCenter: CGPoint { CGPoint(x: 0, y: 40 * unit) }

    /// Asleep, the eyes are closed lines and the cat stands at full height.
    func setAsleep(_ asleep: Bool) {
        guard asleep != isAsleep else { return }
        isAsleep = asleep
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for eye in eyes { eye.setClosed(asleep) }
        CATransaction.commit()
        if asleep { setDucked(false, animated: false) }
    }

    /// Ducked, the head is lower behind its edge and looks over the paws.
    func setDucked(_ ducked: Bool, animated: Bool) {
        guard ducked != isDucked else { return }
        isDucked = ducked
        let target = CGPoint(x: 0, y: ducked ? -Design.duckDepth * unit : 0)
        // From where the cat is now, also in the middle of a move.
        let current = figure.presentation()?.position ?? figure.position
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        figure.position = target
        CATransaction.commit()
        figure.removeAnimation(forKey: "duck")
        guard animated else { return }
        let move = CABasicAnimation(keyPath: "position")
        move.fromValue = NSValue(point: current)
        move.toValue = NSValue(point: target)
        move.duration = ducked ? 0.16 : 0.3
        move.timingFunction = CAMediaTimingFunction(name: .easeOut)
        figure.add(move, forKey: "duck")
    }

    /// One blink. Nothing happens while the cat sleeps.
    func blink() {
        guard !isAsleep else { return }
        for eye in eyes { eye.blink() }
    }

    /// Whether an animation of the cat's own is running.
    var isAnimating: Bool {
        figure.animation(forKey: "duck") != nil || eyes.contains(where: \.isBlinking)
    }
}
