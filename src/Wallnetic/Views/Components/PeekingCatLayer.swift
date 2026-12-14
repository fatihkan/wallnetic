import AppKit
import QuartzCore

/// The peeking cat (#370): a cat that looks over an edge, with eyes that can
/// look at a point. Original artwork: pictures of the model in `CatModel`.
///
/// The layer's `position` is the middle of the edge the cat looks over, with
/// y up. What lies under the edge is drawn too (the paws' lower half, the
/// body), because in the middle of a display the edge is the top of the Dock
/// and not the end of the window.
///
/// The cat never reads input and holds no timer: it is told where to look,
/// when to blink, duck and sleep.
final class PeekingCatLayer: CALayer {
    typealias Coat = DesktopCompanionSettings.Coat

    /// The model's units across the cat's width: the head takes nine tenths
    /// of it, and the whiskers reach a little past it.
    static let unitsPerWidth: CGFloat = 0.59
    /// How high the eyes are over the edge, as a share of the width.
    static let eyeHeight: CGFloat = 0.2
    /// How far the head goes down when the cat ducks, as a share of the width.
    static let duckDepth: CGFloat = 0.1
    /// The pupils are at full reach when the point is this many cat widths away.
    static let falloffWidths: CGFloat = 2.2
    /// Where the eyes are in the model: the viewer's left one, then the right.
    private static let eyeMiddles = CatModel.eyeMiddles(of: .peek)

    /// The cat's width in points.
    private(set) var width: CGFloat = 0
    private(set) var coat: Coat?
    private(set) var isAsleep = false
    private(set) var isDucked = false
    /// The pupils' offsets from the middle of their eyes, left then right.
    private(set) var pupilOffsets: [CGSize] = [.zero, .zero]

    /// The head and the body; they move down when the cat ducks.
    private let figure: CatFigureLayer
    /// The paws stay on the edge, in front of the head.
    private let paws: CatFigureLayer
    private var scale: CGFloat = 1

    init(frames: CatFrameSource? = CatRenderer.shared) {
        figure = CatFigureLayer(source: frames)
        paws = CatFigureLayer(source: frames)
        super.init()
        actions = CompanionArt.noActions
        addSublayer(figure)
        addSublayer(paws)
    }

    override init(layer: Any) {
        figure = CatFigureLayer(source: nil)
        paws = CatFigureLayer(source: nil)
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) { nil }

    // MARK: - Drawing

    /// Shows the cat `width` points wide for a display of `scale`. Its
    /// pictures are drawn again only when the size, the scale or the coat
    /// changes.
    func build(width: CGFloat, scale: CGFloat, coat: Coat) {
        guard width != self.width || scale != self.scale || coat != self.coat else { return }
        self.width = width
        self.scale = scale
        self.coat = coat
        contentsScale = scale
        let pixelsPerUnit = width / Self.unitsPerWidth * scale
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        figure.show(.peek)
        paws.show(.peek)
        figure.prepare(.init(coat: coat, pixelsPerUnit: pixelsPerUnit, scale: scale, part: .figure), poses: [[.peek]])
        paws.prepare(.init(coat: coat, pixelsPerUnit: pixelsPerUnit, scale: scale, part: .paws), poses: [[.peek]])
        figure.position = CGPoint(x: 0, y: isDucked ? -duck : 0)
        showEyes()
        CATransaction.commit()
    }

    /// Drops the pictures of a cat that is not shown.
    func clear() {
        figure.clear()
        paws.clear()
        width = 0
        coat = nil
    }

    private var pointsPerUnit: CGFloat { width / Self.unitsPerWidth }

    /// How far the head goes down, in whole pixels.
    private var duck: CGFloat { (Self.duckDepth * width * scale).rounded() / scale }

    /// How far a pupil goes from the middle of its eye.
    var reach: CGSize {
        CGSize(width: CGFloat(CatModel.gazeReach.x * CatModel.eyeSize.x) * pointsPerUnit,
               height: CGFloat(CatModel.gazeReach.y * CatModel.eyeSize.y) * pointsPerUnit)
    }

    private func showEyes() {
        figure.eyes = CatEyes(offsets: pupilOffsets, reach: reach, lid: isAsleep ? Int8(CatEyes.closed) : 0)
    }

    // MARK: - Behaviour

    /// Turns the eyes to a point in this layer's coordinates (its origin is
    /// the middle of the edge). Nil looks straight ahead.
    func look(at point: CGPoint?) {
        let unit = pointsPerUnit, reach = reach
        pupilOffsets = Self.eyeMiddles.map { middle in
            guard let point else { return .zero }
            let eye = CGPoint(x: middle.x * unit, y: middle.y * unit + figure.position.y)
            return CompanionGaze.offset(toward: point, from: eye, reach: reach, falloff: Self.falloffWidths * width)
        }
        showEyes()
    }

    /// Whether the open eyes are drawn, and not the lines of closed ones.
    var eyesAreOpen: Bool { !isAsleep }

    /// Where the middle of the face is, for deciding how near a point is.
    var headCenter: CGPoint { CGPoint(x: 0, y: Self.eyeHeight * width) }

    /// Asleep, the eyes are closed lines and the cat stands at full height.
    func setAsleep(_ asleep: Bool) {
        guard asleep != isAsleep else { return }
        isAsleep = asleep
        figure.endBlink()
        showEyes()
        if asleep { setDucked(false, animated: false) }
    }

    /// Ducked, the head is lower behind its edge and looks over the paws.
    func setDucked(_ ducked: Bool, animated: Bool) {
        guard ducked != isDucked else { return }
        isDucked = ducked
        let target = CGPoint(x: 0, y: ducked ? -duck : 0)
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
        figure.blink()
    }

    /// Whether an animation of the cat's own is running.
    var isAnimating: Bool {
        figure.animation(forKey: "duck") != nil || figure.isBlinking
    }
}
