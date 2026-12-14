import CoreGraphics
import Foundation
import simd

/// The cat the companions show (#370, #371): a figure of rounded shapes that
/// melt into each other, drawn by one fragment shader (`CatShader`). This
/// file says where its body, head, legs and tail are in a pose, how the
/// camera frames it and what colours a coat has. Original artwork, described
/// with plain numbers.
///
/// World: +x is the cat's forward, +y up, +z the cat's right side. A paw
/// that stands has its middle at y = `ground`, so its sole is at y = 0.
enum CatModel {
    typealias Point = SIMD3<Float>

    static let ground: Float = 0.043
    /// How far the cat goes in one cycle of its walk, in the model's units.
    static let stride: Float = 0.3
    /// The pictures of one cycle of the walk. With a cycle of 0.8 seconds a
    /// picture shows for a thirtieth of a second: two frames of a 60 Hz
    /// display, four of a 120 Hz one, and never one and a half.
    static let walkSteps = 24
    /// The pictures of half a turn to the other side: from the first after
    /// the standing cat to the one with its front to the viewer.
    static let turnSteps = 6

    // The eye is painted on the face. These are the shader's numbers: where
    // the eye's middle is in the head's space (for the right eye; the left
    // one is its mirror), the two directions across it, and its half size.
    static let eyeMiddle = Point(0.2, -0.012, 0.112)
    static let eyeAcross = Point(0.412, 0, -0.911)
    static let eyeUp = Point(0.063, 0.997, 0.028)
    static let eyeSize = SIMD2<Float>(0.056, 0.066)
    /// How far a pupil goes from the middle of its eye, as a share of the
    /// eye's half size.
    static let gazeReach = SIMD2<Float>(0.34, 0.26)

    // MARK: - Framing

    /// How a pose is framed: the camera's turn about the cat, from its right
    /// side towards its front, and the part of the camera's plane a picture
    /// shows. `bounds` is in the model's units with y up; its origin is the
    /// companion's own origin, which lies `anchor` to the right of the
    /// world's origin as the camera sees it.
    struct View: Equatable {
        var yaw: Float
        var bounds: CGRect
        var anchor: CGFloat = 0
        /// How far to the viewer's left the light stands: 1 as in every
        /// pose, 0 straight in front of the cat.
        var light: Float = 1
    }

    static func view(of pose: CatPose, part: CatFrame.Part = .whole) -> View {
        switch pose {
        case .walk, .stand, .watch:
            return View(yaw: 24, bounds: CGRect(x: -0.64, y: -0.01, width: 1.275, height: 1.08), anchor: 0.06)
        case .sit:
            return View(yaw: 40, bounds: CGRect(x: -0.52, y: -0.01, width: 0.97, height: 1.16), anchor: 0.06)
        case .sleep:
            return View(yaw: 40, bounds: CGRect(x: -0.555, y: -0.01, width: 1.115, height: 0.77), anchor: 0.06)
        case .turn(let step):
            // The camera goes round the point of the ground that a standing
            // cat has under the companion's origin, in the standing cat's
            // room. The light comes round with it, so that the picture in
            // the middle of the turn is its own mirror image.
            var framing = view(of: .stand)
            let time = turnTime(step), side = cos(framing.yaw * .pi / 180)
            framing.yaw = turnYaw(time)
            framing.anchor *= CGFloat(cos(framing.yaw * .pi / 180) / side)
            framing.light = 1 - time
            return framing
        case .peek:
            // The paws lie on the edge; the rest reaches far under it, for
            // a display whose Dock does not hide what is there.
            return part == .paws
                ? View(yaw: 90, bounds: CGRect(x: -0.36, y: -0.04, width: 0.72, height: 0.14))
                : View(yaw: 90, bounds: CGRect(x: -0.36, y: -0.6, width: 0.72, height: 1.12))
        }
    }

    /// A rectangle of whole pixels around the companion's origin, with y up.
    struct Pixels: Equatable {
        var minX: Int
        var minY: Int
        var width: Int
        var height: Int

        var maxX: Int { minX + width }
        var maxY: Int { minY + height }

        /// The same rectangle in points, for a display of `scale`.
        func rect(scale: CGFloat) -> CGRect {
            CGRect(x: CGFloat(minX) / scale, y: CGFloat(minY) / scale,
                   width: CGFloat(width) / scale, height: CGFloat(height) / scale)
        }
    }

    private static func pixels(around bounds: CGRect, pixelsPerUnit: CGFloat) -> Pixels {
        let minX = Int((bounds.minX * pixelsPerUnit).rounded(.down))
        let minY = Int((bounds.minY * pixelsPerUnit).rounded(.down))
        let maxX = Int((bounds.maxX * pixelsPerUnit).rounded(.up))
        let maxY = Int((bounds.maxY * pixelsPerUnit).rounded(.up))
        return Pixels(minX: minX, minY: minY, width: max(1, maxX - minX), height: max(1, maxY - minY))
    }

    /// The pixels of a pose's whole picture. The companion's origin is on a
    /// pixel's corner, so a picture never has to be drawn between pixels.
    static func pixels(of pose: CatPose, part: CatFrame.Part, pixelsPerUnit: CGFloat) -> Pixels {
        pixels(around: view(of: pose, part: part).bounds, pixelsPerUnit: pixelsPerUnit)
    }

    /// The pose whose eyes a pose has: every step of the walk carries the
    /// head as standing does. Nil for a pose with closed eyes, and for the
    /// pictures of a turn, which pass too fast to look anywhere.
    static func eyePose(of pose: CatPose) -> CatPose? {
        switch pose {
        case .walk: return .stand
        case .sleep, .turn: return nil
        default: return pose
        }
    }

    /// How far a picture of the turn is through its half: 0 as the cat
    /// stands, 1 with its front to the viewer.
    private static func turnTime(_ step: Int) -> Float {
        Float(min(max(step, 0), turnSteps)) / Float(turnSteps)
    }

    /// The camera's turn about the cat at `time` of half a turn. A whole
    /// turn starts and ends slowly and is fastest in its middle.
    private static func turnYaw(_ time: Float) -> Float {
        let start = view(of: .stand).yaw, part = time / 2
        return start + (180 - 2 * start) * part * part * (3 - 2 * part)
    }

    /// Where the middles of the eyes are in a pose's picture, in the model's
    /// units from the companion's origin: the viewer's left eye, then the
    /// right. The viewer's left eye is the cat's right one.
    static func eyeMiddles(of pose: CatPose) -> [CGPoint] {
        let cat = figure(of: pose), framing = view(of: pose)
        return ([1, -1] as [Float]).map { side in
            project(cat.headPos + cat.fromHead(eyeMiddle, side: side), framing)
        }
    }

    /// The part of a pose's picture that its eyes are in, in whole pixels.
    static func eyePixels(of pose: CatPose, part: CatFrame.Part, pixelsPerUnit: CGFloat) -> Pixels {
        let cat = figure(of: pose), framing = view(of: pose, part: part)
        var low = CGPoint(x: CGFloat.infinity, y: .infinity), high = CGPoint(x: -CGFloat.infinity, y: -.infinity)
        for side in [1, -1] as [Float] {
            for corner in [(-1, -1), (1, -1), (-1, 1), (1, 1)] as [(Float, Float)] {
                let offset = eyeAcross * (corner.0 * eyeSize.x * 1.1) + eyeUp * (corner.1 * eyeSize.y * 1.1)
                let point = project(cat.headPos + cat.fromHead(eyeMiddle + offset, side: side), framing)
                low = CGPoint(x: min(low.x, point.x), y: min(low.y, point.y))
                high = CGPoint(x: max(high.x, point.x), y: max(high.y, point.y))
            }
        }
        // The face is round: the paint lies a little off the eye's plane.
        let box = CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y)
            .insetBy(dx: -0.03, dy: -0.03)
        let whole = pixels(of: pose, part: part, pixelsPerUnit: pixelsPerUnit)
        let eyes = pixels(around: box, pixelsPerUnit: pixelsPerUnit)
        let minX = max(eyes.minX, whole.minX), minY = max(eyes.minY, whole.minY)
        let maxX = min(eyes.maxX, whole.maxX), maxY = min(eyes.maxY, whole.maxY)
        return Pixels(minX: minX, minY: minY, width: max(1, maxX - minX), height: max(1, maxY - minY))
    }

    /// A point of the world in a view's picture, from the companion's origin.
    private static func project(_ point: Point, _ view: View) -> CGPoint {
        let turn = view.yaw * .pi / 180
        let right = Point(cos(turn), 0, -sin(turn))
        return CGPoint(x: CGFloat(simd_dot(point, right)) - view.anchor, y: CGFloat(point.y))
    }

    // MARK: - Poses

    /// Where everything of the cat is, in the world.
    struct Figure: Equatable {
        var hip = Point()
        var chest = Point()
        /// The body's radius at the hip and at the chest.
        var torsoR = SIMD2<Float>(0.175, 0.168)
        var belly = Point()
        var bellyR = Point(0.22, 0.15, 0.165)
        var haunch: Float = 0.115
        /// How softly the head joins the body.
        var neck: Float = 0.07
        /// Front right, front left, hind right, hind left: joint, knee, foot.
        var legJ = [Point](repeating: Point(), count: 4)
        var legK = [Point](repeating: Point(), count: 4)
        var legF = [Point](repeating: Point(), count: 4)
        var legR = Point(0.056, 0.046, 0.04)
        var tail = [Point](repeating: Point(), count: 8)
        var tailR = Point(0.046, 0.037, 0.012)
        var headPos = Point()
        /// The head's turn in degrees: to the cat's right, down, and a tilt.
        var headYaw: Float = 16
        var headPitch: Float = 3
        var headRoll: Float = 0
        /// How far the lids are closed, 0 to 1.
        var lid: Float = 0
        /// How wide the pupils are, 0 to 1.
        var pupil: Float = 0.8
        /// The paws that hold an edge: the right one's middle, and 1 when
        /// the cat has them.
        var peekPaw = SIMD4<Float>()

        /// The head's axes in the world: out of the face, up, and to the
        /// cat's right.
        var headAxes: (x: Point, y: Point, z: Point) {
            let yaw = headYaw * .pi / 180, pitch = headPitch * .pi / 180, roll = headRoll * .pi / 180
            let forward = Point(cos(yaw) * cos(pitch), -sin(pitch), sin(yaw) * cos(pitch))
            let right = Point(-sin(yaw), 0, cos(yaw))
            let up = simd_cross(right, forward)
            return (forward, up * cos(roll) + right * sin(roll), right * cos(roll) - up * sin(roll))
        }

        /// A direction of the head's space in the world. `side` -1 mirrors
        /// it to the cat's left.
        func fromHead(_ direction: Point, side: Float) -> Point {
            let axes = headAxes
            return axes.x * direction.x + axes.y * direction.y + axes.z * (direction.z * side)
        }
    }

    static func figure(of pose: CatPose) -> Figure {
        switch pose {
        case .walk(let step): return walk(Float(step) / Float(walkSteps))
        case .stand: return stand()
        case .turn(let step): return turn(turnTime(step))
        case .watch: return watch()
        case .sit: return sit()
        case .sleep: return sleep()
        case .peek: return peek()
        }
    }

    // The knee of a leg of two bones, from its joint to its foot, in the
    // plane of the walk. `bend` is 1 for a knee that points forward, -1 back.
    private static func knee(_ joint: Point, _ foot: Point, _ upper: Float, _ lower: Float, _ bend: Float) -> Point {
        let dx = foot.x - joint.x, dy = foot.y - joint.y
        let reach = max(min(hypot(dx, dy), upper + lower - 1e-4), abs(upper - lower) + 1e-4)
        let inner = acos((upper * upper + reach * reach - lower * lower) / (2 * upper * reach))
        let angle = atan2(dy, dx) + bend * inner
        return Point(joint.x + upper * cos(angle), joint.y + upper * sin(angle), (joint.z + foot.z) / 2)
    }

    private static func setLegs(_ figure: inout Figure, joints: [Point], feet: [Point]) {
        let lengths: [(Float, Float)] = [(0.155, 0.15), (0.155, 0.15), (0.16, 0.15), (0.16, 0.15)]
        let bends: [Float] = [-1, -1, 1, 1]
        figure.legJ = joints
        figure.legF = feet
        figure.legK = (0..<4).map { knee(joints[$0], feet[$0], lengths[$0].0, lengths[$0].1, bends[$0]) }
    }

    // A tail that stands up from `base` and curls forward at its end.
    private static func tailUp(from base: Point, sway: Float, curl: Float = 0) -> [Point] {
        var points = [base]
        let step: Float = 0.62 / 7
        var point = base
        for index in 1...7 {
            let along = (Float(index) - 0.5) / 7
            let angle = (152 - (118 + curl) * pow(along, 1.25)) * .pi / 180
            point += Point(step * cos(angle), step * sin(angle), step * sway * sin(along * 2.6))
            points.append(point)
        }
        return points
    }

    // A body that stands, and where its legs join it and rest on the ground.
    private static func standing(lift: Float) -> (figure: Figure, joints: [Point], feet: [Point]) {
        var figure = Figure()
        figure.hip = Point(-0.17, 0.41 + lift, 0)
        figure.chest = Point(0.15, 0.415 + lift, 0)
        figure.belly = Point(-0.01, 0.375 + lift, 0)
        let joints = [figure.chest + Point(0.04, -0.08, 0.085), figure.chest + Point(0.04, -0.08, -0.085),
                      figure.hip + Point(-0.03, -0.07, 0.095), figure.hip + Point(-0.03, -0.07, -0.095)]
        let feet = [Point(0.205, ground, 0.085), Point(0.205, ground, -0.085),
                    Point(-0.195, ground, 0.095), Point(-0.195, ground, -0.095)]
        return (figure, joints, feet)
    }

    /// The walk at `time`, 0 to 1 through its cycle. A foot is on the ground
    /// for two thirds of the cycle and goes back under the body by `stride`
    /// in a whole one, so a cat that moves by `stride` a cycle does not slide.
    private static func walk(_ time: Float) -> Figure {
        let duty: Float = 0.66, lift: Float = 0.075
        let bob = 0.006 * cos(4 * .pi * time)
        let body = standing(lift: bob - 0.006), rest = body.feet
        var figure = body.figure
        // Hind left, front left, hind right, front right: the order a cat
        // puts its feet down.
        let offsets: [Float] = [0.25, 0.75, 0.5, 0]
        let feet = (0..<4).map { index -> Point in
            let phase = (time + offsets[index]).truncatingRemainder(dividingBy: 1)
            if phase < duty {
                return Point(rest[index].x + stride * (duty / 2 - phase), ground, rest[index].z)
            }
            let swing = (phase - duty) / (1 - duty)
            let eased = swing * swing * (3 - 2 * swing)
            return Point(rest[index].x - stride * duty / 2 + stride * duty * eased,
                         ground + lift * sin(.pi * swing), rest[index].z)
        }
        setLegs(&figure, joints: body.joints, feet: feet)
        // The head stays where a standing cat holds it, as a cat's does:
        // the eyes of every step are then the standing cat's eyes.
        figure.headPos = Point(0.355, 0.675, 0)
        figure.tail = tailUp(from: figure.hip + Point(-0.14, 0.085, 0), sway: 0.5 * sin(2 * .pi * time))
        return figure
    }

    private static func stand() -> Figure {
        let body = standing(lift: 0)
        var figure = body.figure
        setLegs(&figure, joints: body.joints, feet: body.feet)
        figure.headPos = Point(0.355, 0.675, 0)
        figure.tail = tailUp(from: figure.hip + Point(-0.14, 0.085, 0), sway: 0, curl: 10)
        return figure
    }

    /// Half a turn to the other side at `time`: 0 is the standing cat, 1
    /// has its front to the viewer and its two sides alike. The other half
    /// is these pictures mirrored, in the order back. The head goes first
    /// and looks at the viewer, a front paw and the hind paw across from it
    /// step, and the tail comes after.
    private static func turn(_ time: Float) -> Figure {
        let step = sin(.pi * time)
        let body = standing(lift: -0.006 * step)
        var figure = body.figure, feet = body.feet
        // The front comes round to the cat's right: that front paw steps.
        for leg in [0, 3] { feet[leg].y += 0.04 * step }
        setLegs(&figure, joints: body.joints, feet: feet)
        figure.headPos = Point(0.355, 0.675, 0)
        // The head's turn to the viewer, from where a standing cat holds
        // it to straight at the viewer, early in the turn.
        let held = view(of: .stand).yaw + figure.headYaw
        let ahead = 1 - pow(1 - time, 2.5)
        figure.headYaw = held + (90 - held) * ahead - turnYaw(time)
        figure.headPitch *= 1 - ahead
        figure.tail = tailUp(from: figure.hip + Point(-0.14, 0.085, 0), sway: 0.6 * step, curl: 10)
        return figure
    }

    // It stands and has turned its head to the viewer.
    private static func watch() -> Figure {
        var figure = stand()
        figure.headYaw = 52
        figure.headPitch = -4
        figure.headRoll = -6
        figure.pupil = 1
        return figure
    }

    private static func sit() -> Figure {
        var figure = Figure()
        figure.hip = Point(-0.15, 0.2, 0)
        figure.chest = Point(0.06, 0.45, 0)
        figure.torsoR = SIMD2(0.195, 0.16)
        figure.belly = Point(-0.05, 0.27, 0)
        figure.bellyR = Point(0.19, 0.2, 0.19)
        figure.haunch = 0.145
        setLegs(&figure,
                joints: [figure.chest + Point(0.055, -0.08, 0.08), figure.chest + Point(0.055, -0.08, -0.08),
                         figure.hip + Point(0.05, -0.01, 0.12), figure.hip + Point(0.05, -0.01, -0.12)],
                feet: [Point(0.17, ground, 0.07), Point(0.17, ground, -0.07),
                       Point(0.09, ground, 0.155), Point(0.09, ground, -0.155)])
        figure.headPos = Point(0.15, 0.77, 0)
        figure.headYaw = 30
        figure.headPitch = 2
        // The tail lies on the ground and comes round the cat's right side.
        figure.tail = [Point(-0.31, 0.08, 0), Point(-0.385, 0.05, 0.06), Point(-0.39, 0.046, 0.15),
                       Point(-0.33, 0.046, 0.225), Point(-0.25, 0.046, 0.262), Point(-0.18, 0.046, 0.275),
                       Point(-0.115, 0.046, 0.275), Point(-0.06, 0.046, 0.262)]
        return figure
    }

    // Asleep with its legs tucked under it.
    private static func sleep() -> Figure {
        var figure = Figure()
        figure.hip = Point(-0.17, 0.19, 0)
        figure.chest = Point(0.12, 0.205, 0)
        figure.torsoR = SIMD2(0.19, 0.18)
        figure.belly = Point(-0.02, 0.17, 0)
        figure.bellyR = Point(0.28, 0.165, 0.22)
        figure.haunch = 0.12
        figure.legJ = [figure.chest + Point(0.08, -0.09, 0.075), figure.chest + Point(0.08, -0.09, -0.075),
                       figure.hip, figure.hip]
        figure.legF = [Point(0.25, 0.04, 0.07), Point(0.25, 0.04, -0.07),
                       figure.hip + Point(0.02, -0.08, 0.09), figure.hip + Point(0.02, -0.08, -0.09)]
        figure.legK = (0..<4).map { (figure.legJ[$0] + figure.legF[$0]) / 2 }
        figure.headPos = Point(0.3, 0.37, 0)
        figure.headYaw = 26
        figure.headPitch = 10
        figure.headRoll = 3
        figure.lid = 1
        figure.tail = [Point(-0.33, 0.08, 0), Point(-0.41, 0.05, 0.08), Point(-0.4, 0.046, 0.19),
                       Point(-0.29, 0.046, 0.265), Point(-0.15, 0.046, 0.3), Point(-0.01, 0.046, 0.3),
                       Point(0.11, 0.046, 0.28), Point(0.2, 0.046, 0.235)]
        return figure
    }

    // Its head and two paws over an edge at y = 0, seen from the front. The
    // body hangs straight down under the edge, with its legs and tail inside.
    private static func peek() -> Figure {
        var figure = Figure()
        figure.chest = Point(-0.03, -0.16, 0)
        figure.hip = Point(-0.05, -2, 0)
        figure.torsoR = SIMD2(0.205, 0.205)
        figure.belly = Point(-0.03, -0.45, 0)
        figure.bellyR = Point(0.2, 0.3, 0.215)
        let inside = Point(-0.05, -1, 0)
        figure.legJ = [Point](repeating: inside, count: 4)
        figure.legK = figure.legJ
        figure.legF = figure.legJ
        figure.tail = [Point](repeating: inside, count: 8)
        figure.neck = 0.05
        figure.headPos = Point(0, 0.13, 0)
        figure.headYaw = 0
        figure.headPitch = 0
        figure.pupil = 0.9
        figure.peekPaw = SIMD4(0.18, 0.03, 0.2, 1)
        return figure
    }

    // MARK: - Scenes

    /// Everything the shader needs for one picture, or for a piece of one.
    struct Scene {
        var figure: Figure
        var coat: CatCoat
        /// The camera's right, up and forward.
        var right: Point
        var up: Point
        var forward: Point
        /// The world point in the middle of the whole picture, and half of
        /// the picture's size in the model's units.
        var center: Point
        var extent: SIMD2<Float>
        /// The whole picture's size in pixels.
        var width: Int
        var height: Int
        /// The piece that is drawn, from the picture's top left corner.
        var piece: (x: Int, y: Int, width: Int, height: Int)
        var part = CatFrame.Part.whole
        /// Draws nothing but the paint of the eyes.
        var eyesOnly = false
        /// Where the eyes look, in the eye's own measure: the cat's right
        /// eye, then its left.
        var gaze = SIMD4<Float>()
        /// How far to the viewer's left the light stands, 1 to 0.
        var light: Float = 1
    }

    static func scene(for frame: CatFrame) -> Scene {
        let framing = view(of: frame.pose, part: frame.part)
        let whole = pixels(of: frame.pose, part: frame.part, pixelsPerUnit: frame.pixelsPerUnit)
        let turn = framing.yaw * .pi / 180
        let right = Point(cos(turn), 0, -sin(turn)), up = Point(0, 1, 0)
        let unit = Float(frame.pixelsPerUnit)
        let middleX = Float(whole.minX + whole.maxX) / 2 / unit + Float(framing.anchor)
        let middleY = Float(whole.minY + whole.maxY) / 2 / unit
        var scene = Scene(figure: figure(of: frame.pose), coat: frame.coat.colours, right: right, up: up,
                          forward: Point(-sin(turn), 0, -cos(turn)), center: right * middleX + up * middleY,
                          extent: SIMD2(Float(whole.width) / 2 / unit, Float(whole.height) / 2 / unit),
                          width: whole.width, height: whole.height,
                          piece: (0, 0, whole.width, whole.height), part: frame.part)
        scene.light = framing.light
        if let eyes = frame.eyes {
            let pixels = eyePixels(of: frame.pose, part: frame.part, pixelsPerUnit: frame.pixelsPerUnit)
            scene.piece = (pixels.minX - whole.minX, whole.maxY - pixels.maxY, pixels.width, pixels.height)
            scene.eyesOnly = true
            scene.figure.lid = Float(eyes.lid) / Float(CatEyes.closed)
            scene.gaze = eyes.gaze
        }
        return scene
    }
}

/// What the cat does in a picture.
enum CatPose: Hashable {
    /// One step of the walk, of `CatModel.walkSteps`.
    case walk(Int)
    /// On its four legs, looking where it goes.
    case stand
    /// On its four legs, with its head turned to the viewer.
    case watch
    /// Turning round to the other side: 1 is the first picture after the
    /// standing cat, `CatModel.turnSteps` has its front to the viewer.
    case turn(Int)
    case sit
    /// Lying asleep, with its legs under it.
    case sleep
    /// Looking over an edge, with its paws on it.
    case peek

    /// Every step of the walk, in order.
    static let walkCycle: [CatPose] = (0..<CatModel.walkSteps).map { .walk($0) }
    /// The pictures of half a turn, from the walk's view to the front.
    static let turning: [CatPose] = (1...CatModel.turnSteps).map { .turn($0) }
}

/// Where the eyes look and how far they are closed, in whole steps: two
/// looks that differ by less than a step are the same picture.
struct CatEyes: Hashable {
    /// The steps from straight ahead to the whole reach.
    static let steps = 12
    /// The lid's steps from open to closed.
    static let closed = 10
    static let ahead = CatEyes()

    /// The viewer's left eye, then the right: steps to the viewer's right
    /// and up.
    var left = SIMD2<Int8>()
    var right = SIMD2<Int8>()
    var lid: Int8 = 0

    init() {}

    /// The eyes for pupils that are `offsets` from the middle of their
    /// eyes, where `reach` is as far as a pupil goes.
    init(offsets: [CGSize], reach: CGSize, lid: Int8 = 0) {
        func steps(_ offset: CGSize) -> SIMD2<Int8> {
            guard reach.width > 0, reach.height > 0 else { return SIMD2() }
            let limit = CGFloat(Self.steps)
            let x = (offset.width / reach.width * limit).rounded(), y = (offset.height / reach.height * limit).rounded()
            return SIMD2(Int8(max(-limit, min(limit, x))), Int8(max(-limit, min(limit, y))))
        }
        if offsets.count == 2 {
            left = steps(offsets[0])
            right = steps(offsets[1])
        }
        self.lid = max(0, min(Int8(Self.closed), lid))
    }

    /// Closed eyes look nowhere: one picture for all of them.
    var settled: CatEyes {
        guard lid >= Int8(Self.closed) else { return self }
        var eyes = CatEyes()
        eyes.lid = Int8(Self.closed)
        return eyes
    }

    /// The look as the shader takes it: the cat's right eye, then its left,
    /// each to the cat's right and up.
    var gaze: SIMD4<Float> {
        let reach = CatModel.gazeReach, limit = Float(Self.steps)
        return SIMD4(-Float(left.x) / limit * reach.x, Float(left.y) / limit * reach.y,
                     -Float(right.x) / limit * reach.x, Float(right.y) / limit * reach.y)
    }
}

/// One picture of the cat: what is drawn, in which coat and how large.
struct CatFrame: Hashable {
    enum Part: Hashable {
        case whole
        /// The peeking cat without the paws that hold the edge: it moves
        /// behind them when the cat ducks.
        case figure
        /// Those paws alone.
        case paws
    }

    var pose: CatPose
    var part = Part.whole
    var coat: DesktopCompanionSettings.Coat
    /// The picture's pixels for one unit of the model.
    var pixelsPerUnit: CGFloat
    /// Nil for the pose's whole picture, with its eyes looking ahead.
    /// Otherwise only the paint of the eyes, as they look: a small picture
    /// that lies over the whole one.
    var eyes: CatEyes?
}

/// The colours of a coat in sRGB, and how strongly its stripes and its sheen
/// show.
struct CatCoat: Equatable {
    var fur: UInt32
    /// The chest, the paws, the muzzle and the tip of the tail.
    var light: UInt32
    var stripe: UInt32
    var ear: UInt32
    var nose: UInt32
    /// The iris at the pupil and at its rim.
    var iris: UInt32
    var irisRim: UInt32
    var pupil: UInt32
    /// The mouth, the lashes and the toes.
    var line: UInt32
    var whisker: UInt32
    var stripes: Float
    var sheen: Float

    static let ginger = CatCoat(fur: 0xea8a35, light: 0xfff0da, stripe: 0xbf5d18, ear: 0xf2aa9a, nose: 0xe2707c,
                                iris: 0xd2e36a, irisRim: 0x4f9440, pupil: 0x17100b, line: 0x5a2c10,
                                whisker: 0xfffaf2, stripes: 1, sheen: 1)
    static let gray = CatCoat(fur: 0x8f98a8, light: 0xf3f4f6, stripe: 0x5f6777, ear: 0xe6b0b9, nose: 0xd98c98,
                              iris: 0xffdd77, irisRim: 0xd88a26, pupil: 0x14151a, line: 0x30343d,
                              whisker: 0xffffff, stripes: 1, sheen: 1)
    /// A dark coat needs more sheen to keep its shape on a dark wallpaper.
    static let charcoal = CatCoat(fur: 0x2f3038, light: 0xf5f2ec, stripe: 0x1c1d22, ear: 0xc9848f, nose: 0xcf8591,
                                  iris: 0xf8e56e, irisRim: 0xc79a22, pupil: 0x0b0b0e, line: 0x0e0e12,
                                  whisker: 0xffffff, stripes: 0, sheen: 2.4)
    static let cream = CatCoat(fur: 0xf1dfc0, light: 0xfffaf0, stripe: 0xd9b98c, ear: 0xf0b4b0, nose: 0xe08a8a,
                               iris: 0x9bd8f7, irisRim: 0x2f7fc4, pupil: 0x1c1712, line: 0x7a6248,
                               whisker: 0xffffff, stripes: 0.55, sheen: 0.8)
}

extension DesktopCompanionSettings.Coat {
    var colours: CatCoat {
        switch self {
        case .charcoal: return .charcoal
        case .ginger: return .ginger
        case .gray: return .gray
        case .cream: return .cream
        }
    }
}
