import XCTest
@testable import Wallnetic

/// #371: the walking cat's rules, drawing and walker, with injected time and
/// randomness, and its place in the companion coordinator.
final class WalkingCatTests: XCTestCase {
    /// A cat 155 points long: Medium on a 1920 × 1080 display.
    private let length: CGFloat = 155
    /// Where its middle can be on that display.
    private let range: ClosedRange<CGFloat> = 87...1833
    /// Points it walks in a second.
    private let pace: CGFloat = 155 * WalkingCatLayer.speed
    private let far = CGPoint(x: 960, y: 900)
    private var suite: String!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        suite = "WalkingCatTests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDown() {
        if let defaults, let suite { defaults.removePersistentDomain(forName: suite) }
        super.tearDown()
    }

    // MARK: - Rules

    func testTheWalkRangeStaysInsideTheVisibleWidth() {
        typealias Rules = CompanionWalkRules
        XCTAssertEqual(Rules.range(length: 155, visible: CGRect(x: 0, y: 80, width: 1920, height: 970)), 87...1833)
        // A Dock on the left: the cat turns beside it.
        XCTAssertEqual(Rules.range(length: 155, visible: CGRect(x: 90, y: 0, width: 1830, height: 1050)), 177...1833)
        // No room to stand anywhere but in the middle.
        XCTAssertEqual(Rules.range(length: 155, visible: CGRect(x: 0, y: 0, width: 150, height: 900)), 75...75)
    }

    func testTheNextWalkEndsAtThePickOrAtTheFartherEnd() {
        typealias Rules = CompanionWalkRules
        XCTAssertEqual(Rules.target(from: 500, in: range, length: length, pick: 1200), 1200)
        XCTAssertEqual(Rules.target(from: 500, in: range, length: length, pick: 560), 1833, "Too near to be a walk")
        XCTAssertEqual(Rules.target(from: 1700, in: range, length: length, pick: 1650), 87)
        XCTAssertEqual(Rules.target(from: 87, in: range, length: length, pick: 87), 1833)
        XCTAssertEqual(Rules.target(from: 500, in: range, length: length, pick: 5000), 1833, "Never past the range")
        XCTAssertNil(Rules.target(from: 100, in: 100...200, length: length, pick: 200), "No room for a walk")
    }

    func testAWalkTakesItsDistanceAtTheCatsPace() {
        typealias Rules = CompanionWalkRules
        let speed = WalkingCatLayer.speed
        XCTAssertEqual(Rules.duration(from: 100, to: 100 + pace * 10, length: length, speed: speed), 10, accuracy: 0.001)
        XCTAssertEqual(Rules.duration(from: 800, to: 800 - pace * 3, length: length, speed: speed), 3, accuracy: 0.001)
        XCTAssertEqual(Rules.duration(from: 100, to: 500, length: 0, speed: speed), 0)
        XCTAssertEqual(Rules.position(from: 100, to: 500, duration: 8, elapsed: 2), 200)
        XCTAssertEqual(Rules.position(from: 500, to: 100, duration: 8, elapsed: 6), 200)
        XCTAssertEqual(Rules.position(from: 100, to: 500, duration: 8, elapsed: 20), 500, "It stops at its end")
        XCTAssertEqual(Rules.position(from: 100, to: 500, duration: 8, elapsed: -1), 100)
        XCTAssertEqual(Rules.position(from: 100, to: 500, duration: 0, elapsed: 0), 500)
    }

    func testTheDrawnPlaceCountsOnlyOnThePartOfTheWalkAlreadyCovered() {
        // Walking right from 100; the time puts the cat at 180.
        XCTAssertEqual(CompanionWalkRules.position(drawn: nil, from: 100, expected: 180), 180)
        XCTAssertEqual(CompanionWalkRules.position(drawn: 172, from: 100, expected: 180), 172)
        XCTAssertEqual(CompanionWalkRules.position(drawn: 100, from: 100, expected: 180), 100)
        XCTAssertEqual(CompanionWalkRules.position(drawn: 181.5, from: 100, expected: 180), 181.5,
                       "A rounding ahead of the time is let through")
        XCTAssertEqual(CompanionWalkRules.position(drawn: 500, from: 100, expected: 180), 180,
                       "The walk's end, where the cat is not yet")
        XCTAssertEqual(CompanionWalkRules.position(drawn: 500, from: 100, expected: 100), 100,
                       "Also at the very start")
        // Walking left from 900; the time puts the cat at 820.
        XCTAssertEqual(CompanionWalkRules.position(drawn: 830, from: 900, expected: 820), 830)
        XCTAssertEqual(CompanionWalkRules.position(drawn: 300, from: 900, expected: 820), 820)
        // At the end of the walk the two agree.
        XCTAssertEqual(CompanionWalkRules.position(drawn: 500, from: 100, expected: 500), 500)
    }

    func testAWalkStopsForAPointerInItsWay() throws {
        typealias Rules = CompanionWalkRules
        func stop(_ pointer: CGPoint, from: CGFloat, to: CGFloat) -> CGFloat? {
            Rules.stop(for: pointer, from: from, to: to, ground: 0, height: 46.5, length: length)
        }
        // Level with the cat's middle: near is 0.9 lengths, and it stops a little inside that.
        let reach = 0.9 * length * 0.85
        XCTAssertEqual(try XCTUnwrap(stop(CGPoint(x: 1000, y: 46.5), from: 200, to: 1800)), 1000 - reach, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(stop(CGPoint(x: 1000, y: 46.5), from: 1800, to: 200)), 1000 + reach, accuracy: 0.001)
        // Higher up it has to come closer.
        let higher = try XCTUnwrap(stop(CGPoint(x: 1000, y: 140), from: 200, to: 1800))
        XCTAssertGreaterThan(higher, 1000 - reach)
        XCTAssertLessThan(higher, 1000)
        let distance = Rules.distance(from: CGPoint(x: 1000, y: 140), toCatAt: higher, ground: 0, height: 46.5)
        XCTAssertLessThan(distance, Rules.pointerDistance.near * length, "Arrived, the pointer is near")

        XCTAssertNil(stop(CGPoint(x: 1000, y: 600), from: 200, to: 1800), "It walks under a pointer high above")
        XCTAssertNil(stop(CGPoint(x: 100, y: 46.5), from: 200, to: 1800), "The pointer is behind it")
        XCTAssertNil(stop(CGPoint(x: 1900, y: 46.5), from: 200, to: 1700), "The walk ends before the pointer")
        XCTAssertNil(stop(CGPoint(x: 1000, y: 46.5), from: 950, to: 1800), "It is near already")
    }

    // MARK: - Drawing

    func testTheWalkingCatIsDrawnOnceForASizeAScaleAndACoat() throws {
        let frames = CatFrameSpy()
        let cat = WalkingCatLayer(frames: frames)
        XCTAssertEqual(cat.pose, .sitting)
        cat.build(width: 200, scale: 2, coat: .ginger)
        let unit = 200 / WalkingCatLayer.unitsPerLength * 2
        XCTAssertEqual(frames.drawn.first, CatFrame(pose: .sit, coat: .ginger, pixelsPerUnit: unit),
                       "First the picture it shows")
        XCTAssertEqual(frames.urgent, [true, false, false], "The others wait behind it")
        // Then the steps of its walk and its turn, and the other poses it
        // can take.
        XCTAssertEqual(Array(frames.drawn[1...31].map(\.pose)), [.stand] + CatPose.walkCycle + CatPose.turning)
        XCTAssertEqual(Set(frames.drawn.map(\.pose)),
                       Set([.sit, .stand, .watch, .sleep] + CatPose.walkCycle + CatPose.turning))
        XCTAssertEqual(frames.drawn.count, 34)
        XCTAssertTrue(frames.drawn.allSatisfy { $0.coat == .ginger && $0.pixelsPerUnit == unit && $0.eyes == nil })
        let figure = try XCTUnwrap(cat.sublayers?.first?.sublayers?.first as? CatFigureLayer)
        XCTAssertEqual(figure.shownPose, .sit)

        cat.build(width: 200, scale: 2, coat: .ginger)
        XCTAssertEqual(frames.drawn.count, 34, "The same request draws nothing again")
        cat.setPose(.standing)
        XCTAssertEqual(figure.shownPose, .stand)
        cat.setPose(.watching)
        XCTAssertEqual(figure.shownPose, .watch)
        cat.walk(from: 100, to: 400, duration: 3)
        cat.setAsleep(true)
        XCTAssertEqual(figure.shownPose, .sleep, "It lies down to sleep")
        XCTAssertEqual(frames.drawn.count, 34, "Every pose and every step is a picture that is there")

        cat.build(width: 260, scale: 2, coat: .ginger)
        XCTAssertEqual(frames.drawn.count, 68)
        XCTAssertEqual(frames.drawn[34].pose, .sleep, "First the picture it shows")
        XCTAssertEqual(cat.width, 260)
        cat.build(width: 260, scale: 2, coat: .cream)
        XCTAssertEqual(frames.drawn.count, 102)
        XCTAssertEqual(cat.coat, .cream)

        // Cleared, it has no picture; it keeps its place and its pose.
        cat.halt(at: 300)
        cat.clear()
        XCTAssertEqual(cat.width, 0)
        XCTAssertNil(figure.shownPose)
        XCTAssertEqual(cat.position.x, 300)
        XCTAssertTrue(cat.isAsleep)
    }

    func testAStillCatLiesOnWholePixelsAndAWalkingOneMovesFreely() throws {
        let cat = WalkingCatLayer(frames: CatFrameSpy())
        cat.build(width: 200, scale: 2, coat: .gray)
        let flip = try XCTUnwrap(cat.sublayers?.first)
        // Half a point is a pixel here: 100.3 is drawn at 100.5.
        cat.halt(at: 100.3)
        XCTAssertEqual(cat.position.x, 100.3, "Its place is what the walker said")
        XCTAssertEqual(cat.position.x + flip.position.x, 100.5, accuracy: 0.0001)
        cat.walk(from: 100.3, to: 417.2, duration: 4)
        XCTAssertEqual(flip.position.x, 0, "On a walk the move decides where it is")
        cat.halt(at: 233.9)
        XCTAssertEqual(cat.position.x + flip.position.x, 234, accuracy: 0.0001)
        cat.build(width: 200, scale: 1, coat: .gray)
        cat.halt(at: 233.4)
        XCTAssertEqual(cat.position.x + flip.position.x, 233, accuracy: 0.0001)
    }

    func testAWalkMovesTheCatWithAnimationsThatEndByThemselves() throws {
        let frames = CatFrameSpy()
        let cat = WalkingCatLayer(frames: frames)
        cat.build(width: 200, scale: 1, coat: .charcoal)
        let drawn = frames.drawn.count
        cat.halt(at: 100)
        XCTAssertFalse(cat.isWalking)

        cat.walk(from: 100, to: 500, duration: 4)
        XCTAssertEqual(cat.pose, .standing)
        XCTAssertEqual(cat.facing, 1)
        XCTAssertEqual(cat.position.x, 500, "Where the walk ends")
        XCTAssertEqual(cat.stride, .init(from: 100, to: 500, duration: 4))
        XCTAssertTrue(cat.isWalking)
        // The move, and the pictures of the walk's steps in turn.
        let animations = cat.walkAnimations
        XCTAssertEqual(animations.count, 2)
        let steps = try XCTUnwrap(animations.last as? CAKeyframeAnimation)
        XCTAssertEqual(steps.keyPath, "contents")
        XCTAssertEqual(steps.values?.count, 24)
        XCTAssertEqual(steps.calculationMode, .discrete)
        XCTAssertEqual(steps.duration, WalkingCatLayer.cycle, accuracy: 0.001)
        let move = try XCTUnwrap(cat.animation(forKey: "walk") as? CABasicAnimation)
        XCTAssertEqual(move.fromValue as? CGFloat, 100)
        XCTAssertEqual(move.toValue as? CGFloat, 500)
        for animation in animations {
            XCTAssertTrue(animation.isRemovedOnCompletion)
            XCTAssertEqual(animation.repeatCount, 0, "Nothing repeats without an end")
            let length = animation.repeatDuration > 0 ? animation.repeatDuration : animation.duration
            XCTAssertEqual(length, 4, accuracy: 0.001, "Every part ends with the walk")
        }
        XCTAssertEqual(frames.drawn.count, drawn, "Nothing is drawn for a walk: its pictures are there")

        // The other way: it turns round.
        cat.walk(from: 500, to: 200, duration: 3)
        XCTAssertEqual(cat.facing, -1)
        XCTAssertEqual(cat.stride, .init(from: 500, to: 200, duration: 3))
        XCTAssertEqual(cat.walkAnimations.count, 2, "The earlier walk's animations are gone")

        cat.halt(at: 320)
        XCTAssertFalse(cat.isWalking)
        XCTAssertTrue(cat.walkAnimations.isEmpty)
        XCTAssertNil(cat.stride)
        XCTAssertEqual(cat.position.x, 320)
        XCTAssertEqual(cat.pose, .standing, "Stopped, it stands")

        // A walk of no length attaches nothing.
        cat.walk(from: 320, to: 320, duration: 0)
        XCTAssertFalse(cat.isWalking)
        // Sitting down ends a walk.
        cat.walk(from: 320, to: 900, duration: 5)
        cat.setPose(.sitting)
        XCTAssertFalse(cat.isWalking)
        XCTAssertEqual(cat.pose, .sitting)
    }

    func testItTurnsRoundWithItsFrontPastTheViewerAndSetsOffWhenItHas() throws {
        let frames = CatFrameSpy()
        let cat = WalkingCatLayer(frames: frames)
        cat.build(width: 200, scale: 2, coat: .ginger)
        let flip = try XCTUnwrap(cat.sublayers?.first)
        let figure = try XCTUnwrap(flip.sublayers?.first as? CatFigureLayer)
        let eyeLayer = try XCTUnwrap(figure.sublayers?.last)
        let drawn = frames.drawn.count
        cat.halt(at: 500.3)

        // The way it faces: nothing to turn, and it sets off at once.
        XCTAssertEqual(cat.walk(from: 500.3, to: 800, duration: 3), 0)
        XCTAssertTrue(cat.turnAnimations.isEmpty)
        XCTAssertEqual(cat.animation(forKey: "walk")?.beginTime, 0)
        cat.halt(at: 500.3)

        // The other way: round to the front in six pictures, and on in the
        // same pictures mirrored, in the order back.
        let before = CACurrentMediaTime()
        let turn = cat.walk(from: 500.3, to: 200, duration: 3)
        XCTAssertEqual(turn, 11 * WalkingCatLayer.pictureTime, accuracy: 0.0001)
        XCTAssertEqual(turn, 0.367, accuracy: 0.001)
        XCTAssertEqual(cat.facing, -1)
        XCTAssertEqual(cat.turnAnimations.count, 2)
        let pictures = try XCTUnwrap(cat.turnAnimations.first as? CAKeyframeAnimation)
        XCTAssertEqual(pictures.keyPath, "contents")
        XCTAssertEqual(pictures.values?.count, 11)
        let side = try XCTUnwrap(cat.turnAnimations.last as? CAKeyframeAnimation)
        XCTAssertEqual(side.keyPath, "transform.scale.x")
        XCTAssertEqual(side.values as? [CGFloat], [1, -1], "As it faced, then as it faces")
        let times = try XCTUnwrap(side.keyTimes).map(\.doubleValue)
        XCTAssertEqual(times.count, 3)
        XCTAssertEqual(times[1], 6.0 / 11, accuracy: 0.0001, "After the picture with its front to the viewer")
        for animation in [pictures, side] {
            XCTAssertEqual(animation.calculationMode, .discrete)
            XCTAssertEqual(animation.duration, turn, accuracy: 0.0001)
            XCTAssertEqual(animation.repeatCount, 0)
            XCTAssertTrue(animation.isRemovedOnCompletion)
            XCTAssertGreaterThanOrEqual(animation.beginTime, before)
        }
        XCTAssertEqual(pictures.beginTime, side.beginTime, "Both change at the same moments")
        // The pictures of a turn have eyes of their own.
        let hidden = try XCTUnwrap(eyeLayer.animation(forKey: "play") as? CABasicAnimation)
        XCTAssertEqual(hidden.keyPath, "opacity")
        XCTAssertEqual(hidden.toValue as? Int, 0)
        XCTAssertEqual(hidden.duration, turn, accuracy: 0.0001)

        // The walk waits where the cat stands, on whole pixels, and begins
        // when the turn is over.
        let move = try XCTUnwrap(cat.animation(forKey: "walk") as? CABasicAnimation)
        XCTAssertEqual(move.beginTime, pictures.beginTime + turn, accuracy: 0.0001)
        XCTAssertEqual(move.fillMode, .backwards)
        XCTAssertEqual(move.duration, 3)
        let steps = try XCTUnwrap(cat.walkAnimations.last as? CAKeyframeAnimation)
        XCTAssertEqual(steps.beginTime, move.beginTime, accuracy: 0.0001)
        XCTAssertEqual(steps.repeatDuration, 3)
        let hold = try XCTUnwrap(flip.animation(forKey: "hold") as? CABasicAnimation)
        XCTAssertEqual(500.3 + (hold.fromValue as? CGFloat ?? 0), 500.5, accuracy: 0.0001)
        XCTAssertEqual(hold.toValue as? CGFloat, hold.fromValue as? CGFloat)
        XCTAssertEqual(hold.duration, turn, accuracy: 0.0001)
        XCTAssertEqual(frames.drawn.count, drawn, "Nothing is drawn for a turn: its pictures are there")

        // Stopped in its turn, it turns on where it stands.
        cat.halt(at: 500.3)
        XCTAssertFalse(cat.isWalking)
        XCTAssertEqual(cat.turnAnimations.count, 2)
        XCTAssertNil(flip.animation(forKey: "hold"))
        XCTAssertTrue(cat.isAnimating)
        // Sitting down ends it: the pictures of a turn are a standing cat's.
        cat.setPose(.sitting)
        XCTAssertTrue(cat.turnAnimations.isEmpty)
        XCTAssertNil(eyeLayer.animation(forKey: "play"))
        XCTAssertEqual(cat.setFacing(1, animated: true), 0, "A sitting cat faces the other way at once")
        XCTAssertEqual(cat.facing, 1)
        XCTAssertTrue(cat.turnAnimations.isEmpty)

        // A cat that turns to look at the viewer leaves out the last
        // picture, in which its head has turned away again.
        cat.setPose(.watching)
        XCTAssertEqual(cat.setFacing(-1, animated: true), 10 * WalkingCatLayer.pictureTime, accuracy: 0.0001)
        let looking = try XCTUnwrap(cat.turnAnimations.first as? CAKeyframeAnimation)
        XCTAssertEqual(looking.values?.count, 10)
        let change = try XCTUnwrap(cat.turnAnimations.last as? CAKeyframeAnimation)
        XCTAssertEqual(change.values as? [CGFloat], [1, -1])
        XCTAssertEqual(change.keyTimes?[1].doubleValue ?? 0, 0.6, accuracy: 0.0001)

        // Told to, or facing there already, it does not turn.
        XCTAssertEqual(cat.setFacing(-1, animated: true), 0)
        XCTAssertEqual(cat.turnAnimations.count, 2, "The turn goes on")
        XCTAssertEqual(cat.setFacing(1, animated: false), 0)
        XCTAssertTrue(cat.turnAnimations.isEmpty)
        cat.setPose(.standing)
        cat.setFacing(-1, animated: true)
        cat.setAsleep(true)
        XCTAssertTrue(cat.turnAnimations.isEmpty, "A cat that lies down has stopped turning")

        // Without the pictures of a turn it faces the other way at once.
        let waiting = CatFrameSpy()
        waiting.isHolding = true
        let early = WalkingCatLayer(frames: waiting)
        early.build(width: 200, scale: 2, coat: .ginger)
        early.setPose(.standing)
        XCTAssertFalse(early.isReadyToWalk)
        XCTAssertEqual(early.setFacing(-1, animated: true), 0)
        XCTAssertEqual(early.facing, -1)
        XCTAssertTrue(early.turnAnimations.isEmpty)
    }

    func testTheWalkingCatsEyesLookAtAPointOnEitherSide() throws {
        let cat = WalkingCatLayer(frames: CatFrameSpy())
        cat.build(width: 200, scale: 1, coat: .charcoal)
        cat.halt(at: 400)
        XCTAssertEqual(cat.pupilOffsets, [.zero, .zero])
        XCTAssertEqual(cat.reach.width, 3.4, accuracy: 0.01, "At 200 points long")
        XCTAssertEqual(cat.reach.height, 3.06, accuracy: 0.01)
        let figure = try XCTUnwrap(cat.sublayers?.first?.sublayers?.first as? CatFigureLayer)

        cat.look(at: CGPoint(x: 9000, y: 120), from: 400)
        for offset in cat.pupilOffsets {
            XCTAssertEqual(offset.width, cat.reach.width, accuracy: 0.01, "The whole reach")
        }
        XCTAssertEqual(figure.shownEyes?.pose, .sit, "The eyes of the pose it is in")
        XCTAssertEqual(figure.shownEyes?.eyes?.left.x, 12)
        cat.look(at: CGPoint(x: -9000, y: 120), from: 400)
        XCTAssertEqual(cat.pupilOffsets[0].width, -cat.reach.width, accuracy: 0.01)
        cat.look(at: CGPoint(x: 400, y: 5000), from: 400)
        XCTAssertGreaterThan(cat.pupilOffsets[0].height, 2)

        // Facing left the figure is mirrored, and so is what it is told.
        cat.setFacing(-1, animated: false)
        cat.look(at: CGPoint(x: -9000, y: 120), from: 400)
        XCTAssertEqual(cat.pupilOffsets[0].width, cat.reach.width, accuracy: 0.01,
                       "A point on the left is ahead of it now")

        // On a walk the head is held as a standing cat holds it: the eyes
        // go on looking, with the standing cat's pictures.
        cat.walk(from: 400, to: 900, duration: 5)
        cat.look(at: CGPoint(x: 9000, y: 120), from: 400)
        XCTAssertEqual(figure.shownEyes?.pose, .stand)
        XCTAssertEqual(figure.shownEyes?.eyes?.left.x, 12)

        cat.look(at: nil, from: 400)
        XCTAssertEqual(cat.pupilOffsets, [.zero, .zero])
    }

    func testAsleepTheWalkingCatSitsWithClosedEyes() {
        let cat = WalkingCatLayer(frames: CatFrameSpy())
        cat.build(width: 200, scale: 1, coat: .gray)
        cat.walk(from: 100, to: 700, duration: 6)
        cat.blink()
        XCTAssertTrue(cat.eyesAreOpen)

        cat.setAsleep(true)
        XCTAssertEqual(cat.pose, .sitting)
        XCTAssertFalse(cat.eyesAreOpen)
        XCTAssertFalse(cat.isAnimating, "It neither walks nor blinks")
        cat.blink()
        XCTAssertFalse(cat.isAnimating)

        // A new size keeps it asleep.
        cat.build(width: 240, scale: 2, coat: .gray)
        XCTAssertFalse(cat.eyesAreOpen)
        cat.setAsleep(false)
        XCTAssertTrue(cat.eyesAreOpen)
        XCTAssertEqual(cat.pose, .sitting, "It wakes sitting")
        cat.blink()
        XCTAssertTrue(cat.isAnimating)
    }

    // MARK: - The walker

    func testAWokenCatSitsForAMomentAndThenWalks() {
        let stage = makeWalker()
        XCTAssertEqual(stage.walker.activity, .stopped)
        stage.walker.wake(range: range, pointer: far, reducesMotion: false)
        XCTAssertEqual(stage.walker.activity, .sitting)
        XCTAssertEqual(stage.cat.pose, .sitting)
        XCTAssertTrue(stage.cat.eyesAreOpen)
        XCTAssertEqual(stage.cat.position.x, 87, "Placed where the test's randomness says")
        XCTAssertEqual(stage.timers.pendingIntervals, [0.6])
        XCTAssertGreaterThan(stage.cat.pupilOffsets[0].height, 0, "It looks at the pointer at once")

        // Awake and nothing changed: the next refresh leaves it alone.
        stage.walker.wake(range: range, pointer: far, reducesMotion: false)
        XCTAssertEqual(stage.timers.intervals, [0.6])

        stage.timers.fire()
        XCTAssertEqual(stage.walker.activity, .walking)
        XCTAssertEqual(stage.cat.pose, .standing)
        XCTAssertEqual(stage.cat.facing, 1)
        XCTAssertTrue(stage.cat.isWalking)
        let duration = TimeInterval((1833 - 87) / pace)
        XCTAssertEqual(stage.cat.stride?.from, 87)
        XCTAssertEqual(stage.cat.stride?.to, 1833, "A pick too near to be a walk sends it to the far end")
        XCTAssertEqual(stage.cat.stride?.duration ?? 0, duration, accuracy: 0.001)
        XCTAssertEqual(stage.timers.pendingIntervals.count, 1, "One timer, for the end of the walk")
        XCTAssertEqual(stage.timers.pendingIntervals[0], duration, accuracy: 0.001)

        // In between the app does nothing; where the cat is follows from the time.
        stage.time.now += 10
        XCTAssertEqual(stage.walker.currentX, 87 + pace * 10, accuracy: 0.001)
        XCTAssertEqual(stage.timers.intervals.count, 2)
    }

    func testItWaitsForThePicturesOfItsWalk() {
        let frames = CatFrameSpy()
        frames.isHolding = true
        let stage = makeWalker(frames: frames)
        XCTAssertFalse(stage.cat.isReadyToWalk)
        stage.walker.wake(range: range, pointer: far, reducesMotion: false)
        stage.timers.fire()
        XCTAssertEqual(stage.walker.activity, .sitting, "A cat that set off now would glide along standing")
        XCTAssertFalse(stage.cat.isWalking)
        XCTAssertEqual(stage.timers.pendingIntervals, [CompanionWalker.pictureWait])
        stage.timers.fire()
        XCTAssertEqual(stage.timers.pendingIntervals, [CompanionWalker.pictureWait], "It asks again")

        frames.isHolding = false
        frames.release()
        XCTAssertTrue(stage.cat.isReadyToWalk)
        stage.timers.fire()
        XCTAssertEqual(stage.walker.activity, .walking)
        XCTAssertEqual(stage.cat.walkAnimations.count, 2)

        // A cat that is hidden or asleep does not go on asking.
        let hidden = makeWalker(frames: frames)
        frames.isHolding = true
        hidden.cat.build(width: length, scale: 2, coat: .gray)
        hidden.walker.wake(range: range, pointer: far, reducesMotion: false)
        hidden.timers.fire()
        XCTAssertEqual(hidden.timers.pendingCount, 1)
        hidden.walker.rest(range: range)
        XCTAssertEqual(hidden.timers.pendingCount, 0)
    }

    func testAWalkThatBeginsWithATurnEndsThatMuchLater() {
        let stage = makeWalker()
        stage.dice.chance = 1
        stage.walker.wake(range: range, pointer: far, reducesMotion: false)
        stage.timers.fire()
        // The first walk goes the way the cat faces.
        let first = stage.cat.stride?.duration ?? 0
        XCTAssertTrue(stage.cat.turnAnimations.isEmpty)
        XCTAssertEqual(stage.timers.pendingIntervals[0], first, accuracy: 0.001)
        stage.time.now += first
        stage.timers.fire()
        XCTAssertEqual(stage.walker.activity, .pausing)
        XCTAssertTrue(stage.cat.turnAnimations.isEmpty, "It turns when it walks on, not before")

        // The walk back: it turns round where it stands, then sets off.
        stage.timers.fire()
        let turn = 11 * WalkingCatLayer.pictureTime
        let back = stage.cat.stride?.duration ?? 0
        XCTAssertEqual(stage.walker.activity, .walking)
        XCTAssertEqual(stage.cat.facing, -1)
        XCTAssertEqual(stage.cat.turnAnimations.count, 2)
        XCTAssertEqual(stage.timers.pendingIntervals.count, 1, "One timer, for the end of the walk")
        XCTAssertEqual(stage.timers.pendingIntervals[0], turn + back, accuracy: 0.001)
        stage.time.now += turn / 2
        XCTAssertEqual(stage.walker.currentX, 1833, accuracy: 0.001, "In its turn it is where it stood")
        stage.time.now += turn / 2 + 4
        XCTAssertEqual(stage.walker.currentX, 1833 - pace * 4, accuracy: 0.001)
        stage.time.now += back - 4
        stage.timers.fire()
        XCTAssertEqual(stage.cat.position.x, 87)
        XCTAssertEqual(stage.walker.activity, .pausing)

        // A cat stands longer between two walks than a turn takes: no walk
        // begins in the middle of one.
        XCTAssertGreaterThan(CompanionWalkRules.pauseTime.lowerBound, turn)
        XCTAssertGreaterThan(CompanionWalkRules.watchTime.lowerBound, turn)
    }

    func testItTurnsAtTheEndsAndNeverLeavesItsRange() {
        let stage = makeWalker()
        stage.dice.chance = 1
        stage.walker.wake(range: range, pointer: far, reducesMotion: false)
        stage.timers.fire()
        var ends: [CGFloat] = []
        var facings: [CGFloat] = []
        for _ in 0..<6 {
            let stride = stage.cat.stride
            XCTAssertNotNil(stride)
            ends.append(stride?.to ?? -1)
            facings.append(stage.cat.facing)
            stage.time.now += stride?.duration ?? 0
            stage.timers.fire()
            XCTAssertEqual(stage.walker.activity, .pausing, "It stands for a moment where the walk ended")
            XCTAssertFalse(stage.cat.isWalking)
            XCTAssertEqual(stage.cat.pose, .standing)
            XCTAssertEqual(stage.cat.position.x, stride?.to)
            XCTAssertEqual(stage.cat.facing, facings.last, "It turns when it walks on, not before")
            XCTAssertEqual(stage.timers.pendingIntervals, [0.6], "One timer, for walking on")
            stage.timers.fire()
            XCTAssertEqual(stage.walker.activity, .walking, "Then it walks on without sitting")
        }
        XCTAssertEqual(ends, [1833, 87, 1833, 87, 1833, 87])
        XCTAssertEqual(facings, [1, -1, 1, -1, 1, -1])
        XCTAssertTrue(ends.allSatisfy(range.contains))

        // Picks in the middle are walked to as they are.
        stage.dice.pick = 0.5
        stage.time.now += stage.cat.stride?.duration ?? 0
        stage.timers.fire()
        stage.timers.fire()
        XCTAssertEqual(stage.cat.stride?.to, 960)
    }

    func testNowAndThenItSitsDown() {
        let stage = makeWalker()
        stage.dice.chance = 0.2
        stage.walker.wake(range: range, pointer: far, reducesMotion: false)
        stage.timers.fire()
        stage.time.now += stage.cat.stride?.duration ?? 0
        stage.timers.fire()
        XCTAssertEqual(stage.walker.activity, .sitting)
        XCTAssertEqual(stage.cat.pose, .sitting)
        XCTAssertFalse(stage.cat.isWalking)
        XCTAssertEqual(stage.cat.position.x, 1833)
        XCTAssertEqual(stage.timers.pendingIntervals, [4], "The shortest sit")

        stage.timers.fire()
        XCTAssertEqual(stage.walker.activity, .walking)
        XCTAssertEqual(stage.cat.stride?.to, 87)

        // Above the chance it stands for a moment and walks on.
        stage.dice.chance = 0.35
        stage.time.now += stage.cat.stride?.duration ?? 0
        stage.timers.fire()
        XCTAssertEqual(stage.walker.activity, .pausing)
        XCTAssertEqual(stage.cat.pose, .standing)
        XCTAssertEqual(stage.timers.pendingIntervals, [0.6])
        stage.timers.fire()
        XCTAssertEqual(stage.walker.activity, .walking)
        XCTAssertEqual(stage.cat.stride?.to, 1833)
    }

    func testItStopsToLookAtAPointerThatComesNear() {
        let stage = walking()
        stage.time.now += 7
        let here = 87 + pace * 7
        // Far away: it walks on, and only its eyes move.
        stage.walker.pointerMoved(to: CGPoint(x: here, y: 700))
        XCTAssertEqual(stage.walker.activity, .walking)
        XCTAssertGreaterThan(stage.cat.pupilOffsets[0].height, 0)

        stage.walker.pointerMoved(to: CGPoint(x: here + 25, y: 50))
        XCTAssertEqual(stage.walker.activity, .watching)
        XCTAssertFalse(stage.cat.isWalking)
        XCTAssertEqual(stage.cat.position.x, here, accuracy: 0.001, "It stops where it was")
        XCTAssertEqual(stage.cat.pose, .watching, "It turns its head to the viewer")
        XCTAssertEqual(stage.cat.facing, 1)
        XCTAssertEqual(stage.timers.pendingIntervals, [5], "The walk's timer is replaced")
        XCTAssertLessThan(stage.cat.pupilOffsets[0].height, 0, "It looks down at the pointer")

        // Between the two distances it stays as it is.
        stage.walker.pointerMoved(to: CGPoint(x: here + 1.1 * length, y: 46.5))
        XCTAssertEqual(stage.walker.activity, .watching)
        // A pointer on its other side turns its eyes, not the timer.
        stage.walker.pointerMoved(to: CGPoint(x: here - 40, y: 50))
        XCTAssertEqual(stage.timers.pendingIntervals, [5])

        // The pointer leaves: a moment later it walks on.
        stage.walker.pointerMoved(to: far)
        XCTAssertEqual(stage.walker.activity, .pausing)
        XCTAssertEqual(stage.cat.pose, .standing, "It looks where it goes again")
        XCTAssertEqual(stage.timers.pendingIntervals, [0.6])
        let armed = stage.timers.intervals.count
        stage.walker.pointerMoved(to: CGPoint(x: 1700, y: 950))
        XCTAssertEqual(stage.timers.intervals.count, armed, "Moving on does not start the moment again")
        stage.timers.fire()
        XCTAssertEqual(stage.walker.activity, .walking)
        XCTAssertEqual(stage.cat.stride?.from ?? 0, here, accuracy: 0.001)
    }

    func testItLosesInterestInAPointerThatStaysNear() {
        let stage = walking()
        stage.dice.chance = 1
        stage.time.now += 7
        let here = 87 + pace * 7
        stage.walker.pointerMoved(to: CGPoint(x: here + 25, y: 50))
        XCTAssertEqual(stage.walker.activity, .watching)
        XCTAssertFalse(stage.walker.isBored)

        stage.timers.fire()
        XCTAssertTrue(stage.walker.isBored)
        XCTAssertEqual(stage.walker.activity, .walking, "It walks off with the pointer still near")
        XCTAssertEqual(stage.cat.stride?.to, 87)
        stage.walker.pointerMoved(to: CGPoint(x: here + 10, y: 40))
        XCTAssertEqual(stage.walker.activity, .walking, "And does not stop for it again")

        // Once the pointer has been away, it is interesting again.
        stage.walker.pointerMoved(to: far)
        XCTAssertFalse(stage.walker.isBored)
        stage.time.now += 2
        stage.walker.pointerMoved(to: CGPoint(x: here - pace * 2 - 20, y: 40))
        XCTAssertEqual(stage.walker.activity, .watching)
        XCTAssertEqual(stage.cat.facing, -1, "It faces the pointer")
    }

    func testAWalkEndsBeforeAPointerThatRestsInItsWay() {
        let stage = makeWalker()
        // The pointer rests on the ground and never moves: no event will come.
        stage.walker.wake(range: range, pointer: CGPoint(x: 1000, y: 46.5), reducesMotion: false)
        stage.timers.fire()
        let stop = 1000 - 0.9 * length * 0.85
        XCTAssertEqual(stage.cat.stride?.to ?? 0, stop, accuracy: 0.001)

        stage.time.now += stage.cat.stride?.duration ?? 0
        stage.timers.fire()
        XCTAssertEqual(stage.walker.activity, .watching)
        XCTAssertEqual(stage.cat.position.x, stop, accuracy: 0.001)
        XCTAssertEqual(stage.cat.facing, 1)

        // A sitting cat beside the pointer stands up to look when it would walk on.
        let beside = makeWalker()
        beside.walker.wake(range: range, pointer: CGPoint(x: 120, y: 60), reducesMotion: false)
        XCTAssertEqual(beside.walker.activity, .sitting)
        beside.timers.fire()
        XCTAssertEqual(beside.walker.activity, .watching)
        XCTAssertEqual(beside.cat.pose, .watching)
        XCTAssertFalse(beside.cat.isWalking)
    }

    func testAPointerEventJustAfterAWalkBeginsDoesNotMoveTheCat() {
        let screen = DrawnPlace()
        let stage = makeWalker(drawn: screen)
        // The pointer rests in the cat's way, so the walk ends near it.
        stage.walker.wake(range: range, pointer: CGPoint(x: 1000, y: 46.5), reducesMotion: false)
        stage.timers.fire()
        let stop = 1000 - 0.9 * length * 0.85
        XCTAssertEqual(stage.cat.stride?.to ?? 0, stop, accuracy: 0.001)

        // Asked before the walk's first frame, the layer answers with its
        // model value, and that is the walk's end.
        screen.x = stage.cat.position.x
        XCTAssertEqual(screen.x ?? 0, stop, accuracy: 0.001)
        stage.walker.pointerMoved(to: CGPoint(x: 1004, y: 50))
        XCTAssertEqual(stage.walker.activity, .walking, "It goes on walking")
        XCTAssertTrue(stage.cat.isWalking)
        XCTAssertEqual(stage.cat.stride?.from, 87, "From where it was")
        XCTAssertEqual(stage.walker.currentX, 87, accuracy: 0.001)

        // On the part of the walk the time has covered, the drawn place counts.
        stage.time.now += 2
        screen.x = 87 + pace * 2 - 3
        XCTAssertEqual(stage.walker.currentX, 87 + pace * 2 - 3, accuracy: 0.001)
        // Off screen there is no drawn place, and the time says where it is.
        screen.x = nil
        XCTAssertEqual(stage.walker.currentX, 87 + pace * 2, accuracy: 0.001)

        // A cat that is stopped stays where the screen showed it.
        screen.x = 87 + pace * 2 - 3
        stage.walker.stop()
        XCTAssertEqual(stage.cat.position.x, 87 + pace * 2 - 3, accuracy: 0.001)
    }

    func testAPausedCatSitsStillAsleepWithNoTimer() {
        let stage = walking()
        stage.time.now += 10
        let here = 87 + pace * 10
        stage.walker.rest(range: range)
        XCTAssertEqual(stage.walker.activity, .resting)
        XCTAssertEqual(stage.timers.pendingCount, 0)
        XCTAssertFalse(stage.walker.hasPendingTimer)
        XCTAssertFalse(stage.cat.isWalking)
        XCTAssertEqual(stage.cat.position.x, here, accuracy: 0.001, "Where it was when playback paused")
        XCTAssertEqual(stage.cat.pose, .sitting)
        XCTAssertTrue(stage.cat.isAsleep)
        XCTAssertFalse(stage.cat.eyesAreOpen)
        XCTAssertEqual(stage.cat.pupilOffsets, [.zero, .zero])

        stage.walker.pointerMoved(to: CGPoint(x: here + 10, y: 40))
        XCTAssertEqual(stage.walker.activity, .resting, "A sleeping cat does not notice the pointer")
        XCTAssertEqual(stage.cat.pupilOffsets, [.zero, .zero])
        XCTAssertEqual(stage.timers.pendingCount, 0)

        // Playback resumes: it wakes where it sat, and walks on after a moment.
        stage.walker.wake(range: range, pointer: far, reducesMotion: false)
        XCTAssertEqual(stage.walker.activity, .sitting)
        XCTAssertTrue(stage.cat.eyesAreOpen)
        XCTAssertEqual(stage.cat.position.x, here, accuracy: 0.001)
        XCTAssertEqual(stage.timers.pendingIntervals, [0.6])

        // Paused before it was ever awake: asleep somewhere in its range.
        let fresh = makeWalker()
        fresh.walker.rest(range: range)
        XCTAssertEqual(fresh.walker.activity, .resting)
        XCTAssertTrue(range.contains(fresh.cat.position.x))
        XCTAssertFalse(fresh.cat.eyesAreOpen)
        XCTAssertEqual(fresh.timers.pendingCount, 0)
    }

    func testAHiddenCatKeepsItsPlaceWithNoTimer() {
        let stage = walking()
        stage.time.now += 10
        stage.walker.stop()
        XCTAssertEqual(stage.walker.activity, .stopped)
        XCTAssertEqual(stage.timers.pendingCount, 0)
        XCTAssertFalse(stage.cat.isWalking)
        XCTAssertEqual(stage.cat.position.x, 87 + pace * 10, accuracy: 0.001)
        stage.walker.pointerMoved(to: CGPoint(x: 800, y: 40))
        XCTAssertEqual(stage.timers.pendingCount, 0)

        stage.walker.wake(range: range, pointer: far, reducesMotion: false)
        XCTAssertEqual(stage.walker.activity, .sitting)
        XCTAssertEqual(stage.cat.position.x, 87 + pace * 10, accuracy: 0.001)
    }

    func testReduceMotionSitsInPlaceAndOnlyTheEyesFollow() {
        let stage = makeWalker()
        stage.walker.wake(range: range, pointer: far, reducesMotion: true)
        XCTAssertEqual(stage.walker.activity, .sitting)
        XCTAssertEqual(stage.timers.pendingCount, 0, "It will not walk: no timer")
        stage.walker.pointerMoved(to: CGPoint(x: 100, y: 50))
        XCTAssertEqual(stage.walker.activity, .sitting)
        XCTAssertFalse(stage.cat.isAnimating)
        XCTAssertLessThan(stage.cat.pupilOffsets[0].height, 0, "The eyes still follow")
        stage.walker.pointerMoved(to: far)
        XCTAssertGreaterThan(stage.cat.pupilOffsets[0].height, 0)
        XCTAssertEqual(stage.timers.intervals, [])

        // Turned off: it walks as usual.
        stage.walker.wake(range: range, pointer: far, reducesMotion: false)
        XCTAssertEqual(stage.timers.pendingIntervals, [0.6])
        stage.timers.fire()
        XCTAssertEqual(stage.walker.activity, .walking)

        // Turned on in the middle of a walk: it sits down where it is.
        stage.time.now += 5
        stage.walker.wake(range: range, pointer: far, reducesMotion: true)
        XCTAssertEqual(stage.walker.activity, .sitting)
        XCTAssertFalse(stage.cat.isWalking)
        XCTAssertEqual(stage.cat.position.x, 87 + pace * 5, accuracy: 0.001)
        XCTAssertEqual(stage.timers.pendingCount, 0)
    }

    func testAChangedDisplayKeepsTheCatInside() {
        let stage = walking()
        stage.time.now += 22
        XCTAssertGreaterThan(stage.walker.currentX, 1000)
        // The display got narrower: the walk's end is outside it now.
        stage.walker.wake(range: 87...1000, pointer: far, reducesMotion: false)
        XCTAssertFalse(stage.cat.isWalking)
        XCTAssertEqual(stage.cat.position.x, 1000, "Brought to the nearest place inside")
        XCTAssertEqual(stage.walker.activity, .sitting)
        stage.timers.fire()
        XCTAssertEqual(stage.cat.stride?.to, 87)
        XCTAssertEqual(stage.cat.stride?.from, 1000)

        // The range moved while it slept.
        stage.walker.rest(range: 300...700)
        XCTAssertEqual(stage.cat.position.x, 700)
        XCTAssertEqual(stage.timers.pendingCount, 0)

        // A display with no room for a walk: it sits in the middle and stays.
        stage.walker.wake(range: 75...75, pointer: far, reducesMotion: false)
        XCTAssertEqual(stage.cat.position.x, 75)
        XCTAssertEqual(stage.walker.activity, .sitting)
        XCTAssertEqual(stage.timers.pendingCount, 0)
    }

    func testARedrawnCatGoesOnFromWhereItWas() {
        let stage = walking()
        stage.time.now += 10
        // Another display scale: the drawing is made again and the walk's animations end.
        stage.cat.build(width: length, scale: 2, coat: .charcoal)
        XCTAssertFalse(stage.cat.isWalking)
        stage.walker.wake(range: range, pointer: far, reducesMotion: false)
        XCTAssertEqual(stage.walker.activity, .sitting)
        XCTAssertEqual(stage.cat.position.x, 87 + pace * 10, accuracy: 0.001, "Not at the walk's end")
        XCTAssertEqual(stage.timers.pendingIntervals, [0.6])
        stage.timers.fire()
        XCTAssertEqual(stage.walker.activity, .walking)
    }

    // MARK: - In the coordinator

    func testTheCompanionStartsAsThePeekingCatAndAnUnknownOneFallsBack() {
        XCTAssertEqual(DesktopCompanionSettings(defaults: defaults).preferences.character, .peekingCat)
        DesktopCompanionSettings(defaults: defaults).update { $0.character = .walkingCat }
        XCTAssertEqual(DesktopCompanionSettings(defaults: defaults).preferences.character, .walkingCat)

        let stored = #"{"isEnabled": true, "character": "dragon", "coat": "ginger"}"#
        defaults.set(Data(stored.utf8), forKey: DesktopCompanionSettings.storageKey)
        let preferences = DesktopCompanionSettings(defaults: defaults).preferences
        XCTAssertEqual(preferences.character, .peekingCat)
        XCTAssertEqual(preferences.coat, .ginger)
        XCTAssertTrue(preferences.isEnabled)
        XCTAssertEqual(Set(DesktopCompanionSettings.Character.allCases.map(\.title)).count, 2)
    }

    func testOneCompanionAtATimeOnEveryDisplay() throws {
        let companion = makeCompanion()
        companion.coordinator.update(playing([1, 2]))
        let first = try XCTUnwrap(companion.coordinator.view(for: 1))
        let second = try XCTUnwrap(companion.coordinator.view(for: 2))
        XCTAssertEqual(first.content, .init(character: .walkingCat, width: 155, base: CGPoint(x: 960, y: 0), scale: 1,
                                            coat: .charcoal))
        XCTAssertFalse(first.walker.isHidden)
        XCTAssertTrue(first.cat.isHidden, "The peeking cat is not drawn")
        XCTAssertEqual(first.cat.width, 0)
        XCTAssertEqual(first.walker.width, 155)
        XCTAssertEqual(first.walker.position.y, 0, "On the display's bottom edge, behind a Dock that is there")
        XCTAssertTrue((87...1833).contains(first.walker.position.x))
        // The second display is larger, and so is its cat.
        XCTAssertEqual(second.content?.width, 226)
        XCTAssertEqual(second.content?.scale, 2)
        XCTAssertEqual(companion.coordinator.walker(for: 1)?.activity, .sitting)
        XCTAssertEqual(companion.coordinator.walker(for: 2)?.activity, .sitting)

        // Size and coat apply at once, and the cat goes on from where it is.
        let place = first.walker.position.x
        companion.settings.update {
            $0.size = .small
            $0.coat = .cream
        }
        XCTAssertEqual(first.walker.width, 109)
        XCTAssertEqual(first.walker.coat, .cream)
        XCTAssertEqual(first.walker.position.x, place)

        companion.settings.update { $0.character = .peekingCat }
        XCTAssertNil(companion.coordinator.walker(for: 1))
        XCTAssertTrue(first.walker.isHidden)
        XCTAssertFalse(first.walker.isWalking)
        XCTAssertFalse(first.cat.isHidden)
        XCTAssertEqual(first.content?.character, .peekingCat)
        XCTAssertEqual(companion.timers.pendingIntervals, [3], "Only the blink is left")

        companion.settings.update { $0.character = .walkingCat }
        XCTAssertTrue(first.cat.isHidden)
        XCTAssertFalse(first.walker.isHidden)
        XCTAssertNotNil(companion.coordinator.walker(for: 1))
    }

    func testEveryDisplaysCatWalksOnItsOwn() throws {
        let companion = makeCompanion()
        companion.coordinator.update(playing([1, 2]))
        XCTAssertTrue(companion.pointer.isRunning)
        // One moment for each cat, and the blink.
        XCTAssertEqual(companion.timers.pendingIntervals, [0.6, 0.6, 3])

        companion.timers.fire(armedWith: 0.6...0.6)
        let first = try XCTUnwrap(companion.coordinator.walker(for: 1))
        let second = try XCTUnwrap(companion.coordinator.walker(for: 2))
        XCTAssertEqual(first.activity, .walking)
        XCTAssertEqual(second.activity, .walking)
        XCTAssertEqual(first.cat.stride?.to, 1833)
        XCTAssertEqual(second.cat.stride?.to, 2433, "The end of its own display")
        XCTAssertEqual(companion.timers.pendingCount, 3, "A timer for the end of each walk, and the blink")

        // Status refreshes in the middle of a walk change nothing.
        let armed = companion.timers.intervals.count
        companion.time.now += 3
        companion.coordinator.update(playing([1, 2]))
        XCTAssertEqual(companion.timers.intervals.count, armed)
        XCTAssertTrue(first.cat.isWalking)

        // The blink is armed again after it fires, beside the walks' timers.
        companion.timers.fire(armedWith: 3...8)
        XCTAssertEqual(companion.timers.pendingIntervals.last, 3)
        XCTAssertEqual(companion.timers.pendingCount, 3)
    }

    func testThePointerReachesEachWalkerInItsWindowsCoordinates() throws {
        let companion = makeCompanion()
        companion.dice.pick = 0.5
        companion.coordinator.update(playing([1, 2]))
        let first = try XCTUnwrap(companion.coordinator.view(for: 1)).walker
        let second = try XCTUnwrap(companion.coordinator.view(for: 2)).walker
        XCTAssertEqual(first.position.x, 960)
        XCTAssertEqual(second.position.x, 1280)

        // On the second display, to the right of its cat: right of the first display's cat too.
        companion.pointer.move(to: CGPoint(x: 1920 + 1780, y: 900))
        XCTAssertGreaterThan(first.pupilOffsets[0].width, 0)
        XCTAssertGreaterThan(second.pupilOffsets[0].width, 0)
        // To the left of the second display's cat, and still right of the first's.
        companion.pointer.move(to: CGPoint(x: 1920 + 700, y: 900))
        XCTAssertGreaterThan(first.pupilOffsets[0].width, 0)
        XCTAssertLessThan(second.pupilOffsets[0].width, 0)

        // Near the second display's cat while it walks: only that one stops.
        companion.timers.fire(armedWith: 0.6...0.6)
        companion.time.now += 2
        let walker = try XCTUnwrap(companion.coordinator.walker(for: 2))
        companion.pointer.move(to: CGPoint(x: 1920 + walker.currentX + 30, y: 60))
        XCTAssertEqual(walker.activity, .watching)
        XCTAssertEqual(companion.coordinator.walker(for: 1)?.activity, .walking)
    }

    func testWithEveryWalkingCatRestingOrHiddenNothingRuns() throws {
        let companion = makeCompanion()
        companion.coordinator.update(playing([1, 2]))
        companion.timers.fire(armedWith: 0.6...0.6)
        companion.time.now += 4
        let view = try XCTUnwrap(companion.coordinator.view(for: 1))
        XCTAssertTrue(view.walker.isWalking)

        // Paused: both sit asleep where they were.
        companion.coordinator.update([.init(id: 1, hasPresentedFrame: true, reasons: [.manual]),
                                      .init(id: 2, hasPresentedFrame: true, reasons: [.calm])])
        XCTAssertTrue(companion.isIdle, "No pointer source and no timer")
        XCTAssertFalse(view.isHidden)
        XCTAssertFalse(view.walker.isWalking)
        XCTAssertTrue(view.walker.isAsleep)
        XCTAssertEqual(view.walker.pose, .sitting)
        XCTAssertEqual(view.walker.position.x, 87 + pace * 4, accuracy: 0.001)
        XCTAssertEqual(companion.coordinator.walker(for: 1)?.activity, .resting)

        // One display plays again: its cat wakes, the other sleeps on.
        companion.coordinator.update([.init(id: 1, hasPresentedFrame: true, reasons: []),
                                      .init(id: 2, hasPresentedFrame: true, reasons: [.calm])])
        XCTAssertEqual(companion.timers.pendingIntervals, [0.6, 3])
        XCTAssertEqual(companion.coordinator.walker(for: 2)?.activity, .resting)

        // Sleep, lock and the screen saver hide them.
        for reason in DesktopClockPolicy.sessionHidingReasons {
            companion.coordinator.update(playing([1, 2]))
            companion.coordinator.update([.init(id: 1, hasPresentedFrame: true, reasons: [reason]),
                                          .init(id: 2, hasPresentedFrame: true, reasons: [reason])])
            XCTAssertTrue(view.isHidden, "\(reason)")
            XCTAssertTrue(companion.isIdle, "\(reason)")
            XCTAssertEqual(companion.coordinator.walker(for: 1)?.activity, .stopped, "\(reason)")
        }

        companion.coordinator.update(playing([1, 2]))
        XCTAssertFalse(companion.isIdle)
        companion.settings.update { $0.isEnabled = false }
        XCTAssertTrue(companion.isIdle)
        XCTAssertTrue(view.isHidden)

        // Removing a display and cleanup leave nothing behind.
        companion.settings.update { $0.isEnabled = true }
        companion.coordinator.removeView(for: 2)
        XCTAssertNil(companion.coordinator.walker(for: 2))
        XCTAssertEqual(companion.timers.pendingIntervals, [0.6, 3])
        companion.coordinator.cleanup()
        XCTAssertTrue(companion.isIdle)
        XCTAssertNil(companion.coordinator.walker(for: 1))
    }

    func testANewWindowForADisplayGetsAWalkerOfItsOwn() throws {
        let companion = makeCompanion()
        companion.coordinator.update(playing([1, 2]))
        companion.timers.fire(armedWith: 0.6...0.6)
        let old = try XCTUnwrap(companion.coordinator.view(for: 1))
        XCTAssertTrue(old.walker.isWalking)

        // The display's wallpaper window is made again, with a new view.
        _ = companion.coordinator.makeView(for: 1, frame: NSRect(x: 0, y: 0, width: 1920, height: 1080))
        XCTAssertFalse(old.walker.isWalking, "The old view's cat is left standing")
        XCTAssertNil(companion.coordinator.walker(for: 1))
        XCTAssertEqual(companion.timers.pendingCount, 2, "The other display's walk, and the blink")

        companion.coordinator.update(playing([1, 2]))
        let view = try XCTUnwrap(companion.coordinator.view(for: 1))
        XCTAssertFalse(view === old)
        let walker = try XCTUnwrap(companion.coordinator.walker(for: 1))
        XCTAssertTrue(walker.cat === view.walker, "The walker moves the cat that is on screen")
        XCTAssertEqual(walker.activity, .sitting)
        XCTAssertEqual(view.walker.width, 155)
        XCTAssertTrue((87...1833).contains(view.walker.position.x))
        XCTAssertEqual(companion.coordinator.walker(for: 2)?.activity, .walking, "The other display's cat walks on")
    }

    func testReduceMotionInTheCoordinatorLeavesOnlyThePointer() throws {
        let companion = makeCompanion()
        companion.screens.reducesMotion = true
        companion.coordinator.update(playing([1]))
        let walker = try XCTUnwrap(companion.coordinator.walker(for: 1))
        XCTAssertEqual(walker.activity, .sitting)
        XCTAssertEqual(companion.timers.pendingCount, 0, "No walk and no blink")
        XCTAssertTrue(companion.pointer.isRunning)
        companion.pointer.move(to: CGPoint(x: 1900, y: 900))
        XCTAssertNotEqual(walker.cat.pupilOffsets, [.zero, .zero])
        XCTAssertFalse(walker.cat.isAnimating)

        companion.screens.reducesMotion = false
        companion.coordinator.update(playing([1]))
        XCTAssertEqual(companion.timers.pendingIntervals, [0.6, 3])
        // The blink reaches the cat that is shown.
        companion.timers.fire(armedWith: 3...8)
        XCTAssertTrue(walker.cat.isAnimating)
        XCTAssertFalse(walker.cat.isWalking)
    }

    func testAChangedDisplayReachesTheWalker() throws {
        let companion = makeCompanion()
        companion.coordinator.update(playing([1]))
        companion.timers.fire(armedWith: 0.6...0.6)
        let walker = try XCTUnwrap(companion.coordinator.walker(for: 1))
        companion.time.now += 26
        XCTAssertGreaterThan(walker.currentX, 1280)

        // A lower resolution: the display is 1280 points wide now.
        companion.screens.geometry[1] = .init(frame: CGRect(x: 0, y: 0, width: 1280, height: 720),
                                              visibleFrame: CGRect(x: 0, y: 60, width: 1280, height: 635), scale: 1)
        companion.coordinator.update(playing([1]))
        let length = try XCTUnwrap(companion.coordinator.view(for: 1)?.content?.width)
        XCTAssertEqual(length, 102)
        let range = CompanionWalkRules.range(length: length, visible: CGRect(x: 0, y: 60, width: 1280, height: 635))
        XCTAssertEqual(walker.cat.position.x, range.upperBound, "Inside the display again")
        XCTAssertFalse(walker.cat.isWalking)
        XCTAssertEqual(walker.activity, .sitting)
    }

    // MARK: - Helpers

    private struct Stage {
        let cat: WalkingCatLayer
        let walker: CompanionWalker
        let timers: CompanionTimers
        let time: WalkTime
        let dice: Dice
    }

    /// A cat of `length` with a walker whose timers, time and randomness
    /// the test holds. The cat starts at the low end of its range. With
    /// `drawn`, the test also says where the screen shows a walking cat.
    private func makeWalker(drawn: DrawnPlace? = nil, frames: CatFrameSpy = CatFrameSpy()) -> Stage {
        let cat = WalkingCatLayer(frames: frames)
        cat.build(width: length, scale: 1, coat: .charcoal)
        let timers = CompanionTimers(), time = WalkTime(), dice = Dice()
        let walker = CompanionWalker(cat: cat, schedule: timers.schedule, now: { time.now }, random: dice.roll,
                                     drawnX: drawn.map { place in { place.x } })
        return Stage(cat: cat, walker: walker, timers: timers, time: time, dice: dice)
    }

    /// A cat on its first walk, from 87 to 1833, with the pointer far away.
    private func walking() -> Stage {
        let stage = makeWalker()
        stage.walker.wake(range: range, pointer: far, reducesMotion: false)
        stage.timers.fire()
        XCTAssertEqual(stage.walker.activity, .walking)
        return stage
    }

    private struct Companion {
        let settings: DesktopCompanionSettings
        let pointer: CompanionPointerSpy
        let timers: CompanionTimers
        let screens: CompanionScreens
        let time: WalkTime
        let dice: Dice
        let coordinator: DesktopCompanionCoordinator

        /// Nothing of the feature runs.
        var isIdle: Bool {
            !pointer.isRunning && !coordinator.isFollowingPointer && !coordinator.hasPendingBlink
                && timers.pendingCount == 0
        }
    }

    /// The walking cat on display 1 (1920 × 1080, bottom Dock 80 points
    /// high) and display 2 (2560 × 1440 Retina, to its right, no Dock), with
    /// the pointer far from both cats.
    private func makeCompanion() -> Companion {
        let settings = DesktopCompanionSettings(defaults: defaults)
        settings.update {
            $0.isEnabled = true
            $0.character = .walkingCat
        }
        let pointer = CompanionPointerSpy(), timers = CompanionTimers(), screens = CompanionScreens()
        let time = WalkTime(), dice = Dice()
        pointer.location = CGPoint(x: 960, y: 1000)
        screens.geometry = [
            1: .init(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                     visibleFrame: CGRect(x: 0, y: 80, width: 1920, height: 970), scale: 1),
            2: .init(frame: CGRect(x: 1920, y: 0, width: 2560, height: 1440),
                     visibleFrame: CGRect(x: 1920, y: 0, width: 2560, height: 1410), scale: 2),
        ]
        let coordinator = DesktopCompanionCoordinator(settings: settings, pointer: pointer, schedule: timers.schedule,
                                                      geometry: { screens.geometry[$0] },
                                                      reducesMotion: { screens.reducesMotion },
                                                      random: dice.roll, now: { time.now }, frames: CatFrameSpy())
        for id in [1, 2] as [CGDirectDisplayID] {
            let size = screens.geometry[id]?.frame.size ?? NSSize(width: 800, height: 600)
            _ = coordinator.makeView(for: id, frame: NSRect(origin: .zero, size: size))
        }
        return Companion(settings: settings, pointer: pointer, timers: timers, screens: screens, time: time, dice: dice,
                         coordinator: coordinator)
    }

    private func playing(_ ids: [CGDirectDisplayID]) -> [DesktopCompanionCoordinator.Display] {
        ids.map { .init(id: $0, hasPresentedFrame: true, reasons: []) }
    }
}

/// The time a test sets.
private final class WalkTime {
    var now: TimeInterval = 1000
}

/// Randomness a test sets: times are the shortest of their range.
/// Where the screen shows a walking cat, as a test says it.
private final class DrawnPlace {
    var x: CGFloat?
}

private final class Dice {
    /// What a draw between 0 and 1 gives; under 0.35 the cat sits down.
    var chance = 1.0
    /// Where a pick in a range of places falls, as a share of the range.
    var pick = 0.0

    func roll(_ range: ClosedRange<Double>) -> Double {
        if range == 0...1 { return chance }
        // Places are in points; times are a few seconds.
        if range.upperBound > 20 { return range.lowerBound + (range.upperBound - range.lowerBound) * pick }
        return range.lowerBound
    }
}
