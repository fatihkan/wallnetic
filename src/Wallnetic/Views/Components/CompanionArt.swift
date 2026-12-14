import AppKit
import QuartzCore

/// What the companions' drawings share.
enum CompanionArt {
    /// Nothing animates by itself: every movement of a companion is explicit.
    static let noActions: [String: CAAction] = [
        "position": NSNull(), "bounds": NSNull(), "frame": NSNull(), "hidden": NSNull(), "opacity": NSNull(),
        "contents": NSNull(), "transform": NSNull(), "sublayers": NSNull(), "contentsScale": NSNull(),
        "anchorPoint": NSNull(),
    ]
}

/// A cat, or a part of one, as pictures (#370, #371): the picture of the
/// pose it is in, and over it the paint of its eyes when they look somewhere
/// or close.
///
/// The layer's origin is the companion's own origin; a picture knows where
/// it lies around that. The pictures come from a `CatFrameSource` and may
/// arrive later than they are asked for: until then the layer shows what it
/// has. Once they are there, nothing is drawn again for this look.
final class CatFigureLayer: CALayer {
    /// What every picture of a figure has in common.
    struct Look: Equatable {
        var coat: DesktopCompanionSettings.Coat
        /// The pictures' pixels for one unit of the model.
        var pixelsPerUnit: CGFloat
        /// The display's pixels for a point.
        var scale: CGFloat
        var part = CatFrame.Part.whole
    }

    /// Poses to show in turn from a time on, once their pictures are there.
    private struct Cycle {
        var poses: [CatPose]
        var period: TimeInterval
        var starts: CFTimeInterval
        var duration: TimeInterval
    }

    /// The lids of one blink, in the steps of `CatEyes.closed`.
    private static let blinkLids: [Int8] = [5, 9, 10, 9, 5]
    static let blinkDuration: TimeInterval = 0.2

    private var source: CatFrameSource?
    private let body = CALayer()
    private let eyeLayer = CALayer()

    private(set) var look: Look?
    /// The pose that was asked for.
    private(set) var pose: CatPose?
    /// The pose whose picture is shown; nil before the first one is there.
    private(set) var shownPose: CatPose?
    private var pictures: [CatPose: CGImage] = [:]
    /// Counts the looks, so that pictures of an earlier one are not used.
    private var generation = 0
    /// The requests that are not answered yet.
    private var drawings: [Int: CatDrawing] = [:]
    private var nextDrawing = 0

    /// The eye picture that is shown; nil when the pose's own eyes are.
    private(set) var shownEyes: CatFrame?
    private var isDrawingEyes = false
    /// The eyes a pose waits for before it shows, the pose that has waited,
    /// and what came of it.
    private var awaitedEyes: CatFrame?
    private var eyesWaitedFor: CatPose?
    private var arrivedEyes: (frame: CatFrame, image: CGImage)?
    private var blinkID = 0
    private var isBlinkPending = false
    private var cycle: Cycle?

    init(source: CatFrameSource?) {
        self.source = source
        super.init()
        for layer in [self, body, eyeLayer] {
            layer.actions = CompanionArt.noActions
            layer.anchorPoint = .zero
        }
        addSublayer(body)
        addSublayer(eyeLayer)
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) { nil }

    // MARK: - Pictures

    /// Makes the figure ready for `groups` of poses with `look`: the first
    /// group is drawn at once, the others after each other. Pictures of
    /// another look are dropped, but what is on screen stays until the new
    /// picture is there; pictures that are there are not drawn again.
    func prepare(_ look: Look, poses groups: [[CatPose]]) {
        if look != self.look {
            drop()
            self.look = look
        }
        for (index, group) in groups.enumerated() { request(group, urgent: index == 0) }
        refresh()
    }

    /// Shows the picture of `pose`, as soon as it is there.
    func show(_ pose: CatPose) {
        self.pose = pose
        if look != nil, pictures[pose] == nil { request([pose], urgent: true) }
        refresh()
    }

    /// Drops every picture and everything that is under way, and shows
    /// nothing.
    func clear() {
        drop()
        look = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body.contents = nil
        eyeLayer.contents = nil
        CATransaction.commit()
    }

    /// Forgets the pictures of the look that was, and ends what is under
    /// way for it.
    private func drop() {
        generation += 1
        drawings.values.forEach { $0.cancel() }
        drawings.removeAll()
        isDrawingEyes = false
        awaitedEyes = nil
        eyesWaitedFor = nil
        arrivedEyes = nil
        pictures.removeAll()
        shownPose = nil
        shownEyes = nil
        endBlink()
        stopRunning()
        stopPlaying()
    }

    /// Whether the picture of `pose` is there.
    func has(_ pose: CatPose) -> Bool { pictures[pose] != nil }

    /// Whether nothing is left to wait for before `poses` can show: their
    /// pictures are there, or nobody draws any.
    func isReady(for poses: [CatPose]) -> Bool { source == nil || poses.allSatisfy(has) }

    private func frame(_ pose: CatPose, _ look: Look, eyes: CatEyes? = nil) -> CatFrame {
        CatFrame(pose: pose, part: look.part, coat: look.coat, pixelsPerUnit: look.pixelsPerUnit, eyes: eyes)
    }

    /// Asks the source for pictures. The answer is for the look that asked:
    /// after another look or a `clear` it never comes.
    private func draw(_ frames: [CatFrame], urgent: Bool, then completion: @escaping ([CatFrame: CGImage]) -> Void) {
        guard let source else { return }
        let id = nextDrawing, generation = generation
        nextDrawing += 1
        var isAnswered = false
        let drawing = source.draw(frames, urgent: urgent) { [weak self] found in
            isAnswered = true
            guard let self, generation == self.generation else { return }
            self.drawings[id] = nil
            completion(found)
        }
        // Pictures that are kept are answered before `draw` returns.
        if !isAnswered { drawings[id] = drawing }
    }

    private func request(_ poses: [CatPose], urgent: Bool) {
        guard let look else { return }
        let wanted = poses.filter { pictures[$0] == nil }
        guard !wanted.isEmpty else { return }
        let frames = wanted.map { frame($0, look) }
        draw(frames, urgent: urgent) { [weak self] found in
            guard let self else { return }
            for (pose, frame) in zip(wanted, frames) {
                if let image = found[frame] { self.pictures[pose] = image }
            }
            self.refresh()
        }
    }

    private func pixels(of pose: CatPose, _ look: Look) -> CatModel.Pixels {
        CatModel.pixels(of: pose, part: look.part, pixelsPerUnit: look.pixelsPerUnit)
    }

    /// Shows what is there of what was asked for. A pose waits for the
    /// picture of its eyes, unless `waitsForEyes` is false.
    private func refresh(waitsForEyes: Bool = true) {
        guard let look, let pose, let image = pictures[pose] else { return }
        if shownPose != pose {
            // A pose and its eyes change in one step: eyes that looked
            // ahead for a frame in between would twitch.
            var eyePicture: (frame: CatFrame, image: CGImage)?
            if let wanted = eyeFrame(of: pose) {
                if let kept = source?.picture(wanted) {
                    eyePicture = (wanted, kept)
                } else if let arrivedEyes, arrivedEyes.frame.pose == wanted.pose {
                    // The look moved on while these were drawn: they are
                    // nearly right, and the right ones follow.
                    eyePicture = arrivedEyes
                } else if waitsForEyes, eyesWaitedFor != wanted.pose {
                    return awaitEyes(wanted)
                }
            }
            arrivedEyes = nil
            eyesWaitedFor = nil
            // Pictures that are played lie where the pose before did.
            if let shownPose, pixels(of: shownPose, look) != pixels(of: pose, look) { stopPlaying() }
            let rect = pixels(of: pose, look).rect(scale: look.scale)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            body.contents = image
            body.contentsScale = look.scale
            body.bounds = CGRect(origin: .zero, size: rect.size)
            body.position = rect.origin
            shownPose = pose
            // The eyes of the pose before are not this one's.
            endBlink()
            eyeLayer.contents = eyePicture?.image
            shownEyes = eyePicture?.frame
            if look.part != .paws, let eyePose = CatModel.eyePose(of: pose) {
                let eyes = CatModel.eyePixels(of: eyePose, part: look.part, pixelsPerUnit: look.pixelsPerUnit)
                    .rect(scale: look.scale)
                eyeLayer.contentsScale = look.scale
                eyeLayer.bounds = CGRect(origin: .zero, size: eyes.size)
                eyeLayer.position = eyes.origin
            }
            CATransaction.commit()
        }
        showEyes()
        if let cycle, body.animation(forKey: "run") == nil {
            let now = CACurrentMediaTime()
            if cycle.starts + cycle.duration <= now || startRunning(cycle, at: now) { self.cycle = nil }
        }
    }

    // MARK: - Eyes

    /// Where the eyes look and how far they are closed.
    var eyes = CatEyes.ahead {
        didSet {
            if eyes != oldValue { showEyes() }
        }
    }

    /// The picture of the eyes as they are now, for a cat in `shown`; nil
    /// when the pose's own picture has them so.
    private func eyeFrame(of shown: CatPose?) -> CatFrame? {
        guard let look, look.part != .paws, let shown, let pose = CatModel.eyePose(of: shown) else { return nil }
        let settled = eyes.settled
        return settled == .ahead ? nil : frame(pose, look, eyes: settled)
    }

    /// Has the eyes of a pose that is about to show drawn. The pose waits
    /// for them once, and shows without them when they cannot be drawn.
    private func awaitEyes(_ frame: CatFrame) {
        guard awaitedEyes == nil else { return }
        awaitedEyes = frame
        draw([frame], urgent: true) { [weak self] found in
            guard let self else { return }
            self.awaitedEyes = nil
            // The pose may have shown without them meanwhile.
            if self.shownPose != self.pose {
                self.eyesWaitedFor = frame.pose
                if let image = found[frame] { self.arrivedEyes = (frame, image) }
            }
            self.refresh()
        }
    }

    private func setEyePicture(_ image: CGImage?, for frame: CatFrame?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        eyeLayer.contents = image
        CATransaction.commit()
        shownEyes = frame
    }

    private func showEyes() {
        guard let frame = eyeFrame(of: shownPose) else { return setEyePicture(nil, for: nil) }
        guard frame != shownEyes else { return }
        if let image = source?.picture(frame) { return setEyePicture(image, for: frame) }
        // One look is drawn at a time; where the eyes look by then is
        // asked for when it is done.
        guard !isDrawingEyes, source != nil else { return }
        isDrawingEyes = true
        draw([frame], urgent: true) { [weak self] found in
            guard let self else { return }
            self.isDrawingEyes = false
            // Without a picture the eyes stay as they are.
            guard let image = found[frame] else { return }
            let current = self.eyeFrame(of: self.shownPose)
            if frame.pose == current?.pose { self.setEyePicture(image, for: frame) }
            if frame != current { self.showEyes() }
        }
    }

    /// One blink: the lids close over the eyes as they look now, and open.
    func blink() {
        guard let look, look.part != .paws, source != nil, let shownPose,
              let pose = CatModel.eyePose(of: shownPose), !isBlinking, eyes.lid < Int8(CatEyes.closed) else { return }
        let frames = Self.blinkLids.map { lid -> CatFrame in
            var closing = eyes
            closing.lid = max(closing.lid, lid)
            return frame(pose, look, eyes: closing.settled)
        }
        blinkID += 1
        isBlinkPending = true
        let id = blinkID
        draw(frames, urgent: true) { [weak self] found in
            guard let self, id == self.blinkID, self.isBlinkPending else { return }
            self.isBlinkPending = false
            let images = frames.compactMap { found[$0] }
            guard images.count == frames.count else { return }
            let blink = CAKeyframeAnimation(keyPath: "contents")
            blink.values = images
            blink.calculationMode = .discrete
            blink.duration = Self.blinkDuration
            self.eyeLayer.add(blink, forKey: "blink")
        }
    }

    var isBlinking: Bool { isBlinkPending || eyeLayer.animation(forKey: "blink") != nil }

    func endBlink() {
        blinkID += 1
        isBlinkPending = false
        eyeLayer.removeAnimation(forKey: "blink")
    }

    // MARK: - Walking

    /// Shows `poses` in turn, each cycle taking `period`, for `duration`
    /// seconds; then the figure's own pose shows again. Core Animation
    /// changes the pictures: the app does nothing while they run. Pictures
    /// that are not there yet join in when they arrive. With `start`, a
    /// time of `CACurrentMediaTime`, the first cycle begins then.
    func run(_ poses: [CatPose], period: TimeInterval, for duration: TimeInterval, from start: CFTimeInterval? = nil) {
        stopRunning()
        guard duration > 0, period > 0, !poses.isEmpty else { return }
        let now = CACurrentMediaTime()
        let wanted = Cycle(poses: poses, period: period, starts: start ?? now, duration: duration)
        if !startRunning(wanted, at: now) { cycle = wanted }
    }

    /// Starts a cycle at `now`: at its own time when that is still to come,
    /// and for what is left of it when its pictures arrived late.
    private func startRunning(_ cycle: Cycle, at now: CFTimeInterval) -> Bool {
        // The pictures of a walk lie where the standing cat's does.
        guard let pose, shownPose == pose else { return false }
        let images = cycle.poses.compactMap { pictures[$0] }
        guard images.count == cycle.poses.count else { return false }
        let run = CAKeyframeAnimation(keyPath: "contents")
        run.values = images
        run.calculationMode = .discrete
        run.duration = cycle.period
        run.repeatDuration = cycle.duration - max(0, now - cycle.starts)
        if cycle.starts > now { run.beginTime = body.convertTime(cycle.starts, from: nil) }
        body.add(run, forKey: "run")
        return true
    }

    func stopRunning() {
        cycle = nil
        body.removeAnimation(forKey: "run")
    }

    /// The animation that changes the pictures of a walk, while it runs.
    var runAnimation: CAAnimation? { body.animation(forKey: "run") }

    // MARK: - Turning

    /// Shows the pictures of `poses` once, each for `interval` seconds, from
    /// `start` on, a time of `CACurrentMediaTime`; then the figure's own
    /// pose shows again. The pictures have eyes of their own: the figure's
    /// are hidden meanwhile. False, with nothing shown, when a picture is
    /// missing or the pictures lie elsewhere than the figure's pose.
    func play(_ poses: [CatPose], interval: TimeInterval, from start: CFTimeInterval) -> Bool {
        stopPlaying()
        guard let look, let pose, let first = poses.first, interval > 0, pictures[pose] != nil,
              pixels(of: first, look) == pixels(of: pose, look) else { return false }
        let images = poses.compactMap { pictures[$0] }
        guard images.count == poses.count else { return false }
        // The pose is under the pictures from now on, also when its eyes
        // are still being drawn: they are hidden until the pictures end.
        if shownPose != pose { refresh(waitsForEyes: false) }
        guard shownPose == pose else { return false }
        endBlink()
        let duration = interval * TimeInterval(poses.count)
        let play = CAKeyframeAnimation(keyPath: "contents")
        play.values = images
        play.calculationMode = .discrete
        play.duration = duration
        play.beginTime = body.convertTime(start, from: nil)
        body.add(play, forKey: "play")
        let hide = CABasicAnimation(keyPath: "opacity")
        hide.fromValue = 0
        hide.toValue = 0
        hide.duration = duration
        hide.beginTime = eyeLayer.convertTime(start, from: nil)
        eyeLayer.add(hide, forKey: "play")
        return true
    }

    func stopPlaying() {
        body.removeAnimation(forKey: "play")
        eyeLayer.removeAnimation(forKey: "play")
    }

    /// The animation that shows pictures once, while it runs.
    var playAnimation: CAAnimation? { body.animation(forKey: "play") }
}
