import AppKit
import QuartzCore

/// The colours of a companion's coat (#370). Original artwork: every
/// companion is drawn with shape layers from these.
struct CompanionPalette: Equatable {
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
    /// Marks on the forehead and the back; nil for a plain coat.
    var stripes: CGColor?
    /// A soft edge around the cat, so that a dark cat stands out from a
    /// dark wallpaper and a light one from a light wallpaper.
    var rim: CGColor
}

extension CompanionPalette {
    private static func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
                blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
    }

    static let charcoal = CompanionPalette(
        fur: color(0x25262c), paw: color(0x33353e), innerEar: color(0xd98c98), iris: color(0xf0d548),
        pupil: color(0x101014), nose: color(0xd98c98), line: color(0x4d505c), lash: color(0x9a9da8),
        whisker: color(0xffffff, alpha: 0.75), stripes: nil, rim: color(0xffffff, alpha: 0.45))

    static let ginger = CompanionPalette(
        fur: color(0xe88b3c), paw: color(0xf4a85f), innerEar: color(0xf7c6b0), iris: color(0xa8d672),
        pupil: color(0x2b1a10), nose: color(0xd9737f), line: color(0xb5642a), lash: color(0x7a3e12),
        whisker: color(0xffffff, alpha: 0.85), stripes: color(0xc96f27), rim: color(0x000000, alpha: 0.35))

    static let gray = CompanionPalette(
        fur: color(0x8d95a3), paw: color(0xa3abb8), innerEar: color(0xe7b7be), iris: color(0xf2c14e),
        pupil: color(0x1b1d22), nose: color(0xd98c98), line: color(0x6b7280), lash: color(0x4b5160),
        whisker: color(0xffffff, alpha: 0.85), stripes: color(0x737b89), rim: color(0x000000, alpha: 0.35))

    static let cream = CompanionPalette(
        fur: color(0xf1e4ce), paw: color(0xfaf1e0), innerEar: color(0xf2b8b5), iris: color(0x6fb7e9),
        pupil: color(0x2a2420), nose: color(0xe08a8a), line: color(0xcdbb9c), lash: color(0x8a7658),
        whisker: color(0xffffff, alpha: 0.9), stripes: nil, rim: color(0x000000, alpha: 0.4))

    /// The fur a little darker, for the legs on the cat's far side.
    var shadedFur: CGColor {
        guard let parts = fur.components, parts.count >= 3 else { return fur }
        return CGColor(srgbRed: parts[0] * 0.8, green: parts[1] * 0.8, blue: parts[2] * 0.8, alpha: 1)
    }
}

/// What the companions' drawings share.
enum CompanionArt {
    /// Nothing animates by itself: every movement of a companion is explicit.
    static let noActions: [String: CAAction] = [
        "position": NSNull(), "bounds": NSNull(), "frame": NSNull(), "hidden": NSNull(), "opacity": NSNull(),
        "contents": NSNull(), "path": NSNull(), "fillColor": NSNull(), "strokeColor": NSNull(),
        "transform": NSNull(), "sublayers": NSNull(), "contentsScale": NSNull(), "shadowColor": NSNull(),
        "anchorPoint": NSNull(), "lineWidth": NSNull(),
    ]

    static func shape(_ path: CGPath, fill: CGColor?, stroke: CGColor? = nil, lineWidth: CGFloat = 0,
                      scale: CGFloat) -> CAShapeLayer {
        let layer = CAShapeLayer()
        layer.actions = noActions
        layer.contentsScale = scale
        layer.path = path
        layer.fillColor = fill
        layer.strokeColor = stroke
        layer.lineWidth = lineWidth
        layer.lineJoin = .round
        layer.lineCap = .round
        return layer
    }
}

/// A cat's head seen from the front: ears, head, forehead marks, whiskers
/// and nose, and where its eyes go.
///
/// Its design space has the origin 14 units under the middle of the head
/// (the edge the peeking cat looks over), with y up. The head is 184 units
/// wide; `unit` is the length of one of them in points.
struct CatHeadArt {
    static let eyeCenter = CGPoint(x: 36, y: 40)
    /// The middle of the head, above the origin.
    static let center = CGPoint(x: 0, y: 14)

    var unit: CGFloat
    /// Where the design origin is in the parent layer.
    var origin: CGPoint = .zero
    var scale: CGFloat

    func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: origin.x + x * unit, y: origin.y + y * unit)
    }

    func rect(_ rect: CGRect) -> CGRect {
        CGRect(x: origin.x + rect.minX * unit, y: origin.y + rect.minY * unit,
               width: rect.width * unit, height: rect.height * unit)
    }

    /// A closed shape through design points; `side` -1 mirrors it to the left.
    func polygon(_ points: [(CGFloat, CGFloat)], side: CGFloat = 1) -> CGPath {
        let path = CGMutablePath()
        for (index, corner) in points.enumerated() {
            let point = point(side * corner.0, corner.1)
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }

    func addLine(to path: CGMutablePath, from: (CGFloat, CGFloat), to: (CGFloat, CGFloat)) {
        path.move(to: point(from.0, from.1))
        path.addLine(to: point(to.0, to.1))
    }

    func shape(_ path: CGPath, fill: CGColor?, stroke: CGColor? = nil, lineWidth: CGFloat = 0) -> CAShapeLayer {
        CompanionArt.shape(path, fill: fill, stroke: stroke, lineWidth: lineWidth * unit, scale: scale)
    }

    /// Adds the head's shapes to `parent`, back to front.
    func add(to parent: CALayer, palette: CompanionPalette) {
        // Ears: a stroke in the fur's colour rounds their corners.
        for side in [-1.0, 1.0] as [CGFloat] {
            parent.addSublayer(shape(polygon([(84, 30), (73, 125), (20, 88), (50, 50)], side: side),
                                     fill: palette.fur, stroke: palette.fur, lineWidth: 10))
            parent.addSublayer(shape(polygon([(76, 63), (70, 110), (39, 89)], side: side),
                                     fill: palette.innerEar, stroke: palette.innerEar, lineWidth: 4))
        }
        parent.addSublayer(shape(CGPath(ellipseIn: rect(CGRect(x: -92, y: -66, width: 184, height: 160)),
                                        transform: nil), fill: palette.fur))
        if let stripes = palette.stripes {
            let marks = CGMutablePath()
            addLine(to: marks, from: (0, 91), to: (0, 75))
            addLine(to: marks, from: (-15, 88), to: (-12, 75))
            addLine(to: marks, from: (15, 88), to: (12, 75))
            parent.addSublayer(shape(marks, fill: nil, stroke: stripes, lineWidth: 5))
        }
        // Whiskers reach past the head.
        let whiskers = CGMutablePath()
        for side in [-1.0, 1.0] as [CGFloat] {
            addLine(to: whiskers, from: (side * 66, 17), to: (side * 122, 27))
            addLine(to: whiskers, from: (side * 67, 10), to: (side * 124, 9))
        }
        parent.addSublayer(shape(whiskers, fill: nil, stroke: palette.whisker, lineWidth: 1.4))
        parent.addSublayer(shape(polygon([(6.5, 15), (-6.5, 15), (0, 7.5)]), fill: palette.nose,
                                 stroke: palette.nose, lineWidth: 2.5))
    }
}

/// One eye of a companion: it looks where it is told, blinks and closes.
final class CompanionEye {
    /// -1 for the left eye, 1 for the right.
    let side: CGFloat
    let container = CALayer()
    private let iris = CAShapeLayer()
    private let clip = CALayer()
    private let pupil = CAShapeLayer()
    private let glint = CAShapeLayer()
    private let closedLine = CAShapeLayer()

    // In the head's design units.
    static let size = CGSize(width: 40, height: 36)
    static let pupilSize = CGSize(width: 19, height: 27)
    /// How far a pupil moves from the middle of its eye.
    static let reach = CGSize(width: 9.5, height: 6)

    init(side: CGFloat) {
        self.side = side
        for layer in [container, iris, clip, pupil, glint, closedLine] as [CALayer] {
            layer.actions = CompanionArt.noActions
        }
        let mask = CAShapeLayer()
        mask.actions = CompanionArt.noActions
        clip.mask = mask
        container.addSublayer(iris)
        container.addSublayer(clip)
        clip.addSublayer(pupil)
        pupil.addSublayer(glint)
        container.addSublayer(closedLine)
        closedLine.isHidden = true
    }

    /// Draws the eye for a head of `unit`, with its middle at `center` in
    /// the layer that holds `container`.
    func build(unit: CGFloat, center: CGPoint, scale: CGFloat, palette: CompanionPalette) {
        let size = CGSize(width: Self.size.width * unit, height: Self.size.height * unit)
        let bounds = CGRect(origin: .zero, size: size)
        let oval = CGPath(ellipseIn: bounds, transform: nil)
        container.bounds = bounds
        container.position = center

        iris.contentsScale = scale
        iris.frame = bounds
        iris.path = oval
        iris.fillColor = palette.iris
        iris.strokeColor = palette.line
        iris.lineWidth = 1.2 * unit

        // The pupil is cut to the eye, so it can go a little under its edge.
        clip.frame = bounds
        if let mask = clip.mask as? CAShapeLayer {
            mask.contentsScale = scale
            mask.frame = bounds
            mask.path = oval
        }
        let pupilSize = CGSize(width: Self.pupilSize.width * unit, height: Self.pupilSize.height * unit)
        pupil.contentsScale = scale
        pupil.bounds = CGRect(origin: .zero, size: pupilSize)
        pupil.path = CGPath(ellipseIn: pupil.bounds, transform: nil)
        pupil.fillColor = palette.pupil
        pupil.position = CGPoint(x: size.width / 2, y: size.height / 2)
        let radius = 3.2 * unit
        glint.contentsScale = scale
        glint.frame = CGRect(x: pupilSize.width / 2 - 4.5 * unit - radius, y: pupilSize.height / 2 + 4.5 * unit - radius,
                             width: radius * 2, height: radius * 2)
        glint.path = CGPath(ellipseIn: glint.bounds, transform: nil)
        glint.fillColor = CGColor(gray: 1, alpha: 0.92)

        // A closed eye is one line that sags in the middle.
        let line = CGMutablePath()
        line.move(to: CGPoint(x: 3 * unit, y: 21 * unit))
        line.addQuadCurve(to: CGPoint(x: 37 * unit, y: 21 * unit), control: CGPoint(x: 20 * unit, y: 6 * unit))
        closedLine.contentsScale = scale
        closedLine.frame = bounds
        closedLine.path = line
        closedLine.fillColor = nil
        closedLine.strokeColor = palette.lash
        closedLine.lineWidth = 3 * unit
        closedLine.lineCap = .round
    }

    /// The pupil's offset from the middle of the eye.
    var offset: CGSize {
        get {
            CGSize(width: pupil.position.x - container.bounds.midX, height: pupil.position.y - container.bounds.midY)
        }
        set {
            pupil.position = CGPoint(x: container.bounds.midX + newValue.width,
                                     y: container.bounds.midY + newValue.height)
        }
    }

    /// Whether the open eye is drawn, and not the line of a closed one.
    var isOpen: Bool { !iris.isHidden && !clip.isHidden && closedLine.isHidden }

    /// Closed, the eye is a line. Closing ends a blink.
    func setClosed(_ closed: Bool) {
        container.removeAnimation(forKey: "blink")
        iris.isHidden = closed
        clip.isHidden = closed
        closedLine.isHidden = !closed
    }

    func blink() {
        let blink = CAKeyframeAnimation(keyPath: "transform.scale.y")
        blink.values = [1, 0.08, 1]
        blink.keyTimes = [0, 0.45, 1]
        blink.duration = 0.18
        container.add(blink, forKey: "blink")
    }

    var isBlinking: Bool { container.animation(forKey: "blink") != nil }
}
