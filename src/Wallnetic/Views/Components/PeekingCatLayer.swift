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
    struct Palette: Equatable {
        var fur: CGColor
        var paw: CGColor
        var innerEar: CGColor
        var iris: CGColor
        var pupil: CGColor
        var nose: CGColor
        /// Toe lines and the outline of eyes and paws.
        var line: CGColor
        /// The line of a closed eye.
        var lash: CGColor
        var whisker: CGColor
        /// Marks on the forehead; nil for a plain coat.
        var stripes: CGColor?
        /// A soft edge around the cat, so that a dark cat stands out from a
        /// dark wallpaper and a light one from a light wallpaper.
        var rim: CGColor
    }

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
    private var eyes: [Eye] = []
    private var unit: CGFloat = 1

    private struct Eye {
        let side: CGFloat
        let container = CALayer()
        let iris = CAShapeLayer()
        let clip = CALayer()
        let pupil = CAShapeLayer()
        let glint = CAShapeLayer()
        let closed = CAShapeLayer()
    }

    // Design-space measures.
    private enum Design {
        static let eyeCenter = CGPoint(x: 36, y: 40)
        static let eyeSize = CGSize(width: 40, height: 36)
        static let pupilSize = CGSize(width: 19, height: 27)
        /// How far a pupil moves from the middle of its eye.
        static let reach = CGSize(width: 9.5, height: 6)
        /// The pupils are at full reach when the point is this many cat widths away.
        static let falloffWidths: CGFloat = 2.2
        static let duckDepth: CGFloat = 20
        static let furBounds = CGRect(x: -132, y: -380, width: 264, height: 520)
    }

    override init() {
        super.init()
        setUp()
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) { nil }

    private func setUp() {
        actions = Self.noActions
        figure.actions = Self.noActions
        fur.actions = Self.noActions
        paws.actions = Self.noActions
        addSublayer(figure)
        figure.addSublayer(fur)
        eyes = [Eye(side: -1), Eye(side: 1)]
        for eye in eyes {
            for layer in [eye.container, eye.iris, eye.clip, eye.pupil, eye.glint, eye.closed] as [CALayer] {
                layer.actions = Self.noActions
            }
            eye.clip.mask = CAShapeLayer()
            eye.container.addSublayer(eye.iris)
            eye.container.addSublayer(eye.clip)
            eye.clip.addSublayer(eye.pupil)
            eye.pupil.addSublayer(eye.glint)
            eye.container.addSublayer(eye.closed)
            figure.addSublayer(eye.container)
        }
        addSublayer(paws)
    }

    /// Nothing here animates by itself; the blink and the duck are explicit.
    private static let noActions: [String: CAAction] = [
        "position": NSNull(), "bounds": NSNull(), "frame": NSNull(), "hidden": NSNull(), "opacity": NSNull(),
        "contents": NSNull(), "path": NSNull(), "fillColor": NSNull(), "strokeColor": NSNull(),
        "transform": NSNull(), "sublayers": NSNull(), "contentsScale": NSNull(), "shadowColor": NSNull(),
    ]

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
        buildFur(palette, scale: scale)
        for eye in eyes { build(eye, palette, scale: scale) }
        figure.position = CGPoint(x: 0, y: isDucked ? -Design.duckDepth * unit : 0)
        apply(asleep: isAsleep)
        CATransaction.commit()
    }

    private func buildFur(_ palette: Palette, scale: CGFloat) {
        fur.sublayers?.forEach { $0.removeFromSuperlayer() }
        paws.sublayers?.forEach { $0.removeFromSuperlayer() }
        // Sublayers use design coordinates: the bounds' origin puts (0, 0)
        // on the edge.
        fur.bounds = scaled(Design.furBounds)
        fur.anchorPoint = .zero
        fur.position = fur.bounds.origin
        fur.shadowColor = palette.rim
        fur.shadowOpacity = 1
        fur.shadowRadius = 2.5 * unit
        fur.shadowOffset = .zero
        fur.shouldRasterize = true
        fur.rasterizationScale = scale

        func shape(_ path: CGPath, fill: CGColor?, stroke: CGColor? = nil, lineWidth: CGFloat = 0,
                   in parent: CALayer? = nil) {
            let layer = CAShapeLayer()
            layer.actions = Self.noActions
            layer.contentsScale = scale
            layer.path = path
            layer.fillColor = fill
            layer.strokeColor = stroke
            layer.lineWidth = lineWidth * unit
            layer.lineJoin = .round
            layer.lineCap = .round
            (parent ?? fur).addSublayer(layer)
        }

        // The body, down to wherever the window ends.
        shape(CGPath(roundedRect: scaled(CGRect(x: -78, y: -380, width: 156, height: 400)),
                     cornerWidth: 40 * unit, cornerHeight: 40 * unit, transform: nil), fill: palette.fur)
        // Ears: a stroke in the fur's colour rounds their corners.
        for side in [-1.0, 1.0] as [CGFloat] {
            shape(polygon([(84, 30), (73, 125), (20, 88), (50, 50)], side: side), fill: palette.fur,
                  stroke: palette.fur, lineWidth: 10)
            shape(polygon([(76, 63), (70, 110), (39, 89)], side: side), fill: palette.innerEar,
                  stroke: palette.innerEar, lineWidth: 4)
        }
        shape(CGPath(ellipseIn: scaled(CGRect(x: -92, y: -66, width: 184, height: 160)), transform: nil),
              fill: palette.fur)
        if let stripes = palette.stripes {
            let marks = CGMutablePath()
            addLine(to: marks, from: (0, 91), to: (0, 75))
            addLine(to: marks, from: (-15, 88), to: (-12, 75))
            addLine(to: marks, from: (15, 88), to: (12, 75))
            shape(marks, fill: nil, stroke: stripes, lineWidth: 5)
        }
        // Whiskers reach past the head.
        let whiskers = CGMutablePath()
        for side in [-1.0, 1.0] as [CGFloat] {
            addLine(to: whiskers, from: (side * 66, 17), to: (side * 122, 27))
            addLine(to: whiskers, from: (side * 67, 10), to: (side * 124, 9))
        }
        shape(whiskers, fill: nil, stroke: palette.whisker, lineWidth: 1.4)
        shape(polygon([(6.5, 15), (-6.5, 15), (0, 7.5)], side: 1), fill: palette.nose, stroke: palette.nose,
              lineWidth: 2.5)
        // Paws hooked over the edge: their lower half is under it.
        for side in [-1.0, 1.0] as [CGFloat] {
            shape(CGPath(ellipseIn: scaled(CGRect(x: side * 64 - 26, y: -15, width: 52, height: 34)), transform: nil),
                  fill: palette.paw, stroke: palette.line, lineWidth: 1.2, in: paws)
            let toes = CGMutablePath()
            addLine(to: toes, from: (side * 64 - 8.5, -6), to: (side * 64 - 8.5, 8))
            addLine(to: toes, from: (side * 64 + 8.5, -6), to: (side * 64 + 8.5, 8))
            shape(toes, fill: nil, stroke: palette.line, lineWidth: 1.6, in: paws)
        }
    }

    private func build(_ eye: Eye, _ palette: Palette, scale: CGFloat) {
        let size = CGSize(width: Design.eyeSize.width * unit, height: Design.eyeSize.height * unit)
        let bounds = CGRect(origin: .zero, size: size)
        let oval = CGPath(ellipseIn: bounds, transform: nil)
        eye.container.bounds = bounds
        eye.container.position = CGPoint(x: eye.side * Design.eyeCenter.x * unit, y: Design.eyeCenter.y * unit)

        eye.iris.contentsScale = scale
        eye.iris.frame = bounds
        eye.iris.path = oval
        eye.iris.fillColor = palette.iris
        eye.iris.strokeColor = palette.line
        eye.iris.lineWidth = 1.2 * unit

        // The pupil is cut to the eye, so it can go a little under its edge.
        eye.clip.frame = bounds
        if let mask = eye.clip.mask as? CAShapeLayer {
            mask.actions = Self.noActions
            mask.contentsScale = scale
            mask.frame = bounds
            mask.path = oval
        }
        let pupil = CGSize(width: Design.pupilSize.width * unit, height: Design.pupilSize.height * unit)
        eye.pupil.contentsScale = scale
        eye.pupil.bounds = CGRect(origin: .zero, size: pupil)
        eye.pupil.path = CGPath(ellipseIn: eye.pupil.bounds, transform: nil)
        eye.pupil.fillColor = palette.pupil
        eye.pupil.position = CGPoint(x: size.width / 2, y: size.height / 2)
        let glint = 3.2 * unit
        eye.glint.contentsScale = scale
        eye.glint.frame = CGRect(x: pupil.width / 2 - 4.5 * unit - glint, y: pupil.height / 2 + 4.5 * unit - glint,
                                 width: glint * 2, height: glint * 2)
        eye.glint.path = CGPath(ellipseIn: eye.glint.bounds, transform: nil)
        eye.glint.fillColor = CGColor(gray: 1, alpha: 0.92)

        // A closed eye is one line that sags in the middle.
        let line = CGMutablePath()
        line.move(to: CGPoint(x: 3 * unit, y: 21 * unit))
        line.addQuadCurve(to: CGPoint(x: 37 * unit, y: 21 * unit), control: CGPoint(x: 20 * unit, y: 6 * unit))
        eye.closed.contentsScale = scale
        eye.closed.frame = bounds
        eye.closed.path = line
        eye.closed.fillColor = nil
        eye.closed.strokeColor = palette.lash
        eye.closed.lineWidth = 3 * unit
        eye.closed.lineCap = .round
    }

    private func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: x * unit, y: y * unit)
    }

    private func addLine(to path: CGMutablePath, from: (CGFloat, CGFloat), to: (CGFloat, CGFloat)) {
        path.move(to: point(from.0, from.1))
        path.addLine(to: point(to.0, to.1))
    }

    private func scaled(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX * unit, y: rect.minY * unit, width: rect.width * unit, height: rect.height * unit)
    }

    /// A closed shape through design points; `side` -1 mirrors it to the left.
    private func polygon(_ points: [(CGFloat, CGFloat)], side: CGFloat) -> CGPath {
        let path = CGMutablePath()
        for (index, corner) in points.enumerated() {
            let point = point(side * corner.0, corner.1)
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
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
                let center = CGPoint(x: eye.side * Design.eyeCenter.x * unit,
                                     y: Design.eyeCenter.y * unit + figure.position.y)
                offset = CompanionGaze.offset(toward: point, from: center,
                                              reach: CGSize(width: Design.reach.width * unit, height: Design.reach.height * unit),
                                              falloff: Design.falloffWidths * width)
            }
            eye.pupil.position = CGPoint(x: eye.container.bounds.midX + offset.width,
                                         y: eye.container.bounds.midY + offset.height)
        }
        CATransaction.commit()
    }

    /// The pupils' offsets from the middle of their eyes, left then right.
    var pupilOffsets: [CGSize] {
        eyes.map { CGSize(width: $0.pupil.position.x - $0.container.bounds.midX,
                          height: $0.pupil.position.y - $0.container.bounds.midY) }
    }

    /// Whether the open eyes are drawn, and not the lines of closed ones.
    var eyesAreOpen: Bool { eyes.allSatisfy { !$0.iris.isHidden && !$0.clip.isHidden && $0.closed.isHidden } }

    /// Where the middle of the head is, for deciding how near a point is.
    var headCenter: CGPoint { CGPoint(x: 0, y: 40 * unit) }

    /// Asleep, the eyes are closed lines and the cat stands at full height.
    func setAsleep(_ asleep: Bool) {
        guard asleep != isAsleep else { return }
        isAsleep = asleep
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        apply(asleep: asleep)
        CATransaction.commit()
        if asleep { setDucked(false, animated: false) }
    }

    private func apply(asleep: Bool) {
        for eye in eyes {
            eye.container.removeAnimation(forKey: "blink")
            eye.iris.isHidden = asleep
            eye.clip.isHidden = asleep
            eye.closed.isHidden = !asleep
        }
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
        for eye in eyes {
            let blink = CAKeyframeAnimation(keyPath: "transform.scale.y")
            blink.values = [1, 0.08, 1]
            blink.keyTimes = [0, 0.45, 1]
            blink.duration = 0.18
            eye.container.add(blink, forKey: "blink")
        }
    }

    /// Whether an animation of the cat's own is running.
    var isAnimating: Bool {
        figure.animation(forKey: "duck") != nil || eyes.contains { $0.container.animation(forKey: "blink") != nil }
    }
}

extension PeekingCatLayer.Palette {
    private static func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
                blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
    }

    static let charcoal = PeekingCatLayer.Palette(
        fur: color(0x25262c), paw: color(0x33353e), innerEar: color(0xd98c98), iris: color(0xf0d548),
        pupil: color(0x101014), nose: color(0xd98c98), line: color(0x4d505c), lash: color(0x9a9da8),
        whisker: color(0xffffff, alpha: 0.75), stripes: nil, rim: color(0xffffff, alpha: 0.45))

    static let ginger = PeekingCatLayer.Palette(
        fur: color(0xe88b3c), paw: color(0xf4a85f), innerEar: color(0xf7c6b0), iris: color(0xa8d672),
        pupil: color(0x2b1a10), nose: color(0xd9737f), line: color(0xb5642a), lash: color(0x7a3e12),
        whisker: color(0xffffff, alpha: 0.85), stripes: color(0xc96f27), rim: color(0x000000, alpha: 0.35))

    static let gray = PeekingCatLayer.Palette(
        fur: color(0x8d95a3), paw: color(0xa3abb8), innerEar: color(0xe7b7be), iris: color(0xf2c14e),
        pupil: color(0x1b1d22), nose: color(0xd98c98), line: color(0x6b7280), lash: color(0x4b5160),
        whisker: color(0xffffff, alpha: 0.85), stripes: color(0x737b89), rim: color(0x000000, alpha: 0.35))

    static let cream = PeekingCatLayer.Palette(
        fur: color(0xf1e4ce), paw: color(0xfaf1e0), innerEar: color(0xf2b8b5), iris: color(0x6fb7e9),
        pupil: color(0x2a2420), nose: color(0xe08a8a), line: color(0xcdbb9c), lash: color(0x8a7658),
        whisker: color(0xffffff, alpha: 0.9), stripes: nil, rim: color(0x000000, alpha: 0.4))
}
