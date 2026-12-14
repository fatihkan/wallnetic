import Metal
import XCTest
@testable import Wallnetic

/// #370, #371: the cat's model, the pictures the GPU draws of it, and the
/// layer that shows them.
final class CatModelTests: XCTestCase {
    private typealias Look = CatFigureLayer.Look

    // MARK: - The model

    func testAFootOnTheGroundGoesBackAsFarAsTheCatWalks() {
        let steps = CatPose.walkCycle
        XCTAssertEqual(steps.count, 24)
        let head = CatModel.figure(of: .stand).headPos
        for (index, step) in steps.enumerated() {
            let now = CatModel.figure(of: step), next = CatModel.figure(of: steps[(index + 1) % steps.count])
            XCTAssertEqual(now.headPos, head, "The head is held still, so the standing cat's eyes fit every step")
            var standing = 0
            for leg in 0..<4 {
                XCTAssertGreaterThanOrEqual(now.legF[leg].y, CatModel.ground, "No foot goes into the ground")
                guard now.legF[leg].y == CatModel.ground, next.legF[leg].y == CatModel.ground,
                      next.legF[leg].x < now.legF[leg].x else { continue }
                standing += 1
                XCTAssertEqual(now.legF[leg].x - next.legF[leg].x, CatModel.stride / Float(steps.count),
                               accuracy: 0.0005, "Step \(index), leg \(leg)")
            }
            XCTAssertGreaterThanOrEqual(standing, 2, "Step \(index): it stands on two feet at least")
        }

        // The cat moves as far in a cycle as its feet go back, seen from
        // the side it is drawn from: a foot on the ground stays in place.
        let walked = WalkingCatLayer.speed * CGFloat(WalkingCatLayer.cycle) * WalkingCatLayer.unitsPerLength
        XCTAssertEqual(walked, CGFloat(CatModel.stride * cos(24 * Float.pi / 180)), accuracy: 0.0001)
        XCTAssertEqual(WalkingCatLayer.speed, 0.306, accuracy: 0.001)
    }

    func testATurnComesRoundToAPictureThatIsItsOwnMirrorImage() {
        let turning = CatPose.turning
        XCTAssertEqual(turning.count, 6)
        let stand = CatModel.view(of: .stand)
        // The point of the ground it turns about, ahead of the model's origin.
        let pivot = stand.anchor / CGFloat(cos(stand.yaw * .pi / 180))
        var yaw = stand.yaw, light: Float = 1, facing = stand.yaw + CatModel.figure(of: .stand).headYaw
        for pose in turning {
            let view = CatModel.view(of: pose), figure = CatModel.figure(of: pose)
            XCTAssertGreaterThan(view.yaw, yaw, "\(pose): always the same way round")
            XCTAssertLessThan(view.light, light, "\(pose): the light comes round with it")
            XCTAssertEqual(view.bounds, stand.bounds, "\(pose): in the standing cat's room")
            XCTAssertEqual(view.anchor, pivot * CGFloat(cos(view.yaw * .pi / 180)), accuracy: 0.0001,
                           "\(pose): about the point under the companion's origin")
            XCTAssertEqual(CatModel.pixels(of: pose, part: .whole, pixelsPerUnit: 300),
                           CatModel.pixels(of: .stand, part: .whole, pixelsPerUnit: 300))
            XCTAssertNil(CatModel.eyePose(of: pose), "A picture of a turn has its own eyes")
            // The head goes first, and never past the viewer.
            XCTAssertGreaterThanOrEqual(figure.headYaw, 0, "\(pose)")
            XCTAssertGreaterThan(view.yaw + figure.headYaw, facing, "\(pose)")
            XCTAssertLessThanOrEqual(view.yaw + figure.headYaw, 90.001, "\(pose)")
            // It stands on two feet at least.
            XCTAssertEqual(figure.legF[1].y, CatModel.ground, "\(pose)")
            XCTAssertEqual(figure.legF[2].y, CatModel.ground, "\(pose)")
            XCTAssertGreaterThanOrEqual(figure.legF[0].y, CatModel.ground, "\(pose)")
            yaw = view.yaw
            light = view.light
            facing = view.yaw + figure.headYaw
        }
        XCTAssertLessThan(CatModel.view(of: .turn(1)).yaw - stand.yaw, 4, "It starts slowly")
        XCTAssertGreaterThan(CatModel.figure(of: .turn(3)).legF[0].y, CatModel.ground + 0.03, "A front paw steps")

        // The last picture has the cat's front to the viewer and its two
        // sides alike: from there on the turn is the same pictures mirrored.
        let front = CatModel.view(of: .turn(6)), figure = CatModel.figure(of: .turn(6))
        XCTAssertEqual(front.yaw, 90, accuracy: 0.001)
        XCTAssertEqual(front.anchor, 0, accuracy: 0.0001)
        XCTAssertEqual(front.light, 0)
        XCTAssertEqual(figure.headYaw, 0, accuracy: 0.001)
        XCTAssertEqual(figure.headRoll, 0)
        XCTAssertEqual(figure.headPos.z, 0)
        for right in [0, 2] {
            for (one, other) in [(figure.legF[right], figure.legF[right + 1]),
                                 (figure.legK[right], figure.legK[right + 1]),
                                 (figure.legJ[right], figure.legJ[right + 1])] {
                XCTAssertEqual(one.x, other.x, accuracy: 0.00001)
                XCTAssertEqual(one.y, other.y, accuracy: 0.00001)
                XCTAssertEqual(one.z, -other.z, accuracy: 0.00001)
            }
        }
        for point in figure.tail + [figure.hip, figure.chest, figure.belly] {
            XCTAssertEqual(point.z, 0, accuracy: 0.00001)
        }
        // Every other pose is lit as it always was.
        for pose in [CatPose.stand, .walk(3), .watch, .sit, .sleep, .peek] {
            XCTAssertEqual(CatModel.view(of: pose).light, 1)
            XCTAssertEqual(CatModel.scene(for: CatFrame(pose: pose, coat: .gray, pixelsPerUnit: 100)).light, 1)
        }
        XCTAssertEqual(CatModel.scene(for: CatFrame(pose: .turn(3), coat: .gray, pixelsPerUnit: 100)).light, 0.5)
    }

    func testAPictureLiesOnWholePixelsAroundTheCompanionsOrigin() {
        let pictures: [(CatPose, CatFrame.Part)] = [(.stand, .whole), (.sit, .whole), (.sleep, .whole),
                                                    (.peek, .figure), (.peek, .paws)]
        for unit in [97.3, 178.6, 321.4, 720] as [CGFloat] {
            for (pose, part) in pictures {
                let bounds = CatModel.view(of: pose, part: part).bounds
                let pixels = CatModel.pixels(of: pose, part: part, pixelsPerUnit: unit)
                // All of the view, and less than a pixel more on any side.
                XCTAssertLessThanOrEqual(CGFloat(pixels.minX), bounds.minX * unit)
                XCTAssertGreaterThan(CGFloat(pixels.minX), bounds.minX * unit - 1)
                XCTAssertGreaterThanOrEqual(CGFloat(pixels.maxX), bounds.maxX * unit)
                XCTAssertLessThan(CGFloat(pixels.maxX), bounds.maxX * unit + 1)
                XCTAssertLessThanOrEqual(CGFloat(pixels.minY), bounds.minY * unit)
                XCTAssertGreaterThanOrEqual(CGFloat(pixels.maxY), bounds.maxY * unit)
                // On a Retina display a pixel is half a point.
                XCTAssertEqual(pixels.rect(scale: 2), CGRect(x: CGFloat(pixels.minX) / 2, y: CGFloat(pixels.minY) / 2,
                                                             width: CGFloat(pixels.width) / 2,
                                                             height: CGFloat(pixels.height) / 2))
            }
        }
        let standing = CatModel.pixels(of: .stand, part: .whole, pixelsPerUnit: 300)
        for step in CatPose.walkCycle {
            XCTAssertEqual(CatModel.pixels(of: step, part: .whole, pixelsPerUnit: 300), standing,
                           "Every step of the walk lies where the standing cat does")
        }
    }

    func testTheEyesOfAPoseAreASmallPieceInsideItsPicture() {
        XCTAssertNil(CatModel.eyePose(of: .sleep), "Closed eyes look nowhere")
        XCTAssertEqual(CatModel.eyePose(of: .walk(5)), .stand)
        let pictures: [(CatPose, CatFrame.Part)] = [(.stand, .whole), (.watch, .whole), (.sit, .whole),
                                                    (.peek, .figure)]
        for (pose, part) in pictures {
            let whole = CatModel.pixels(of: pose, part: part, pixelsPerUnit: 300)
            let eyes = CatModel.eyePixels(of: pose, part: part, pixelsPerUnit: 300)
            XCTAssertGreaterThanOrEqual(eyes.minX, whole.minX, "\(pose)")
            XCTAssertGreaterThanOrEqual(eyes.minY, whole.minY, "\(pose)")
            XCTAssertLessThanOrEqual(eyes.maxX, whole.maxX, "\(pose)")
            XCTAssertLessThanOrEqual(eyes.maxY, whole.maxY, "\(pose)")
            XCTAssertLessThan(eyes.width * eyes.height, whole.width * whole.height / 4, "\(pose)")
            for middle in CatModel.eyeMiddles(of: pose) {
                XCTAssertTrue(eyes.rect(scale: 1).contains(CGPoint(x: middle.x * 300, y: middle.y * 300)), "\(pose)")
            }
        }

        // The peeking cat's eyes are level, a fifth of its width over the edge.
        let peek = CatModel.eyeMiddles(of: .peek)
        XCTAssertLessThan(peek[0].x, 0, "The viewer's left eye first")
        XCTAssertEqual(peek[0].x, -peek[1].x, accuracy: 0.0001)
        XCTAssertEqual(peek[0].y / PeekingCatLayer.unitsPerWidth, PeekingCatLayer.eyeHeight, accuracy: 0.0001)
        XCTAssertEqual(peek[1].y, peek[0].y, accuracy: 0.0001)
    }

    func testALookIsOneOfAFewStepsSoThatItsPictureCanBeKept() {
        let reach = CGSize(width: 6, height: 5)
        XCTAssertEqual(CatEyes(offsets: [.zero, .zero], reach: reach), .ahead)
        let far = CatEyes(offsets: [CGSize(width: 6, height: -5), CGSize(width: 3, height: 2.5)], reach: reach)
        XCTAssertEqual(far.left, SIMD2(12, -12))
        XCTAssertEqual(far.right, SIMD2(6, 6))
        // A pupil that moved by less than half a step looks where it looked.
        let near = CatEyes(offsets: [CGSize(width: 6.2, height: -4.9), CGSize(width: 3.1, height: 2.4)], reach: reach)
        XCTAssertEqual(near, far)
        XCTAssertEqual(CatEyes(offsets: [CGSize(width: 60, height: -50), .zero], reach: reach).left, SIMD2(12, -12),
                       "Never past the reach")
        XCTAssertEqual(CatEyes(offsets: [CGSize(width: 6, height: 5), .zero], reach: .zero), .ahead)

        // The shader takes the cat's own right eye first, and its right is
        // the viewer's left.
        XCTAssertEqual(far.gaze.x, -0.34, accuracy: 0.0001)
        XCTAssertEqual(far.gaze.y, -0.26, accuracy: 0.0001)
        XCTAssertEqual(far.gaze.z, -0.17, accuracy: 0.0001)
        XCTAssertEqual(far.gaze.w, 0.13, accuracy: 0.0001)

        var half = far
        half.lid = 5
        XCTAssertEqual(half.settled, half)
        var closed = far
        closed.lid = 10
        XCTAssertEqual(closed.settled, CatEyes(offsets: [.zero, .zero], reach: reach, lid: 10),
                       "Closed eyes are one picture, wherever they looked")
        XCTAssertEqual(CatEyes(offsets: [.zero, .zero], reach: reach, lid: 40).lid, 10)
    }

    func testEveryCoatIsItsOwnAndTheShaderGetsAllOfAScene() throws {
        let coats = DesktopCompanionSettings.Coat.allCases.map(\.colours)
        for (index, coat) in coats.enumerated() {
            XCTAssertFalse(coats[(index + 1)...].contains(coat), "Every coat is its own")
        }
        XCTAssertEqual(DesktopCompanionSettings.Coat.charcoal.colours.stripes, 0, "A plain coat")

        // As many values as the shader's own structure has, in its order.
        let source = CatShader.source
        let start = try XCTUnwrap(source.range(of: "struct Cat {")).upperBound
        let end = try XCTUnwrap(source.range(of: "};", range: start..<source.endIndex)).lowerBound
        var fields = 0
        for statement in source[start..<end].split(separator: ";") {
            guard let field = statement.split(separator: "\n").last?.trimmingCharacters(in: .whitespaces),
                  field.hasPrefix("float4 ") else { continue }
            let count = field.split(separator: "[").dropFirst().first.flatMap { Int($0.dropLast()) }
            fields += count ?? 1
        }
        XCTAssertEqual(fields, CatShader.valueCount)
        let frame = CatFrame(pose: .peek, part: .figure, coat: .gray, pixelsPerUnit: 200, eyes: CatEyes())
        let scene = CatModel.scene(for: frame)
        let values = CatShader.values(for: scene, samples: 3, pieceX: scene.piece.x, pieceY: scene.piece.y)
        XCTAssertEqual(values.count, CatShader.valueCount)
        XCTAssertEqual(values[0], SIMD4(Float(scene.width * 3), Float(scene.height * 3), Float(scene.piece.x * 3),
                                        Float(scene.piece.y * 3)))
        XCTAssertTrue(scene.eyesOnly)
        XCTAssertFalse(CatModel.scene(for: CatFrame(pose: .stand, coat: .gray, pixelsPerUnit: 200)).eyesOnly)
    }

    // MARK: - The pictures

    func testTheGPUDrawsTheCatInsideItsRoomStandingOnTheGround() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("This Mac has no Metal device") }
        let renderer = CatRenderer(device: device)
        XCTAssertTrue(renderer.isUsable, "The shader compiles")
        let unit: CGFloat = 100
        let frame = CatFrame(pose: .stand, coat: .ginger, pixelsPerUnit: unit)
        XCTAssertNil(renderer.picture(frame))
        let image = try XCTUnwrap(renderer.render(frame))
        let size = CatModel.pixels(of: .stand, part: .whole, pixelsPerUnit: unit)
        XCTAssertEqual(image.width, size.width)
        XCTAssertEqual(image.height, size.height)
        XCTAssertTrue(renderer.picture(frame) === image, "Kept for the next time")

        let picture = try XCTUnwrap(Picture(image))
        let box = try XCTUnwrap(picture.opaqueBox)
        XCTAssertGreaterThan(box.minX, 0, "Nothing is cut off")
        XCTAssertLessThan(box.maxX, image.width - 1)
        XCTAssertGreaterThan(box.minY, 0)
        // The companion's origin is on the ground, `-size.minY` pixels
        // above the picture's bottom.
        let ground = image.height + size.minY
        XCTAssertLessThanOrEqual(abs(box.maxY + 1 - ground), 2, "The paws are on the ground")
        let top = CGFloat(ground - box.minY) / unit
        XCTAssertGreaterThan(top, 0.95)
        XCTAssertLessThan(top, 1.07)
        // Its tail and its nose stay inside the room the walker leaves it.
        let room = CompanionWalkRules.halfRoom * WalkingCatLayer.unitsPerLength
        XCTAssertGreaterThanOrEqual(CGFloat(box.minX + size.minX) / unit, -room - 0.01)
        XCTAssertLessThanOrEqual(CGFloat(box.maxX + 1 + size.minX) / unit, room + 0.01)
        XCTAssertGreaterThan(box.maxX - box.minX, Int(0.9 * unit), "A whole cat, from tail to nose")
        // The middle of its body is ginger fur.
        let fur = picture.colour(x: -size.minX, y: ground - 45)
        XCTAssertEqual(fur.alpha, 255)
        XCTAssertGreaterThan(fur.red, fur.green)
        XCTAssertGreaterThan(fur.green, fur.blue)
        XCTAssertEqual(picture.colour(x: 0, y: 0).alpha, 0, "Clear around the cat")

        // The eyes alone, looking to the side and closed: a small picture
        // with nothing but their paint.
        var look = CatEyes()
        look.left = SIMD2(12, 0)
        look.right = SIMD2(12, 0)
        var closed = CatEyes()
        closed.lid = 10
        let eyeSize = CatModel.eyePixels(of: .stand, part: .whole, pixelsPerUnit: unit)
        for eyes in [look, closed] {
            let piece = try XCTUnwrap(renderer.render(CatFrame(pose: .stand, coat: .ginger, pixelsPerUnit: unit,
                                                               eyes: eyes)))
            XCTAssertEqual(piece.width, eyeSize.width)
            XCTAssertEqual(piece.height, eyeSize.height)
            let painted = try XCTUnwrap(Picture(piece)).opaqueCount
            XCTAssertGreaterThan(painted, 0)
            XCTAssertLessThan(painted, piece.width * piece.height / 2)
        }

        // The peeking cat is two pictures: the paws stay on the edge.
        let figure = try XCTUnwrap(renderer.render(CatFrame(pose: .peek, part: .figure, coat: .cream,
                                                            pixelsPerUnit: unit)))
        let paws = try XCTUnwrap(renderer.render(CatFrame(pose: .peek, part: .paws, coat: .cream, pixelsPerUnit: unit)))
        let pawCount = try XCTUnwrap(Picture(paws)).opaqueCount
        XCTAssertGreaterThan(pawCount, 0)
        XCTAssertLessThan(pawCount, try XCTUnwrap(Picture(figure)).opaqueCount / 4)
    }

    func testTheGPUDrawsATurnInTheStandingCatsRoomAndItsMiddleAlikeOnBothSides() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("This Mac has no Metal device") }
        let renderer = CatRenderer(device: device)
        let unit: CGFloat = 100
        let size = CatModel.pixels(of: .stand, part: .whole, pixelsPerUnit: unit)
        var front: Picture?
        for pose in CatPose.turning {
            let image = try XCTUnwrap(renderer.render(CatFrame(pose: pose, coat: .gray, pixelsPerUnit: unit)))
            XCTAssertEqual(image.width, size.width)
            XCTAssertEqual(image.height, size.height)
            let picture = try XCTUnwrap(Picture(image))
            let box = try XCTUnwrap(picture.opaqueBox)
            XCTAssertGreaterThan(box.minX, 0, "\(pose): nothing is cut off")
            XCTAssertLessThan(box.maxX, image.width - 1, "\(pose)")
            XCTAssertGreaterThan(box.minY, 0, "\(pose)")
            XCTAssertLessThanOrEqual(abs(box.maxY + 1 - (image.height + size.minY)), 2, "\(pose): on the ground")
            front = picture
        }

        // The picture with the cat's front to the viewer is its own mirror
        // image about the companion's origin: nothing jumps where the
        // pictures of a turn change to their mirror images.
        let picture = try XCTUnwrap(front)
        let origin = -size.minX
        var drawn = 0, different = 0
        for y in 0..<picture.height {
            for x in 0..<origin {
                let mirrored = 2 * origin - 1 - x
                guard mirrored < picture.width else { continue }
                let one = picture.colour(x: x, y: y), other = picture.colour(x: mirrored, y: y)
                guard one.alpha > 0 || other.alpha > 0 else { continue }
                drawn += 1
                let apart = [(one.red, other.red), (one.green, other.green), (one.blue, other.blue),
                             (one.alpha, other.alpha)].map { abs(Int($0.0) - Int($0.1)) }.max() ?? 0
                if apart > 24 { different += 1 }
            }
        }
        XCTAssertGreaterThan(drawn, 1500, "Half a cat seen from the front")
        XCTAssertLessThan(different, drawn / 200, "Alike but for a few pixels on its creases")
    }

    func testPicturesAreDrawnInTheBackgroundAndHandedOverOnTheMainThread() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("This Mac has no Metal device") }
        let renderer = CatRenderer(device: device)
        let stand = CatFrame(pose: .stand, coat: .gray, pixelsPerUnit: 60)
        let sit = CatFrame(pose: .sit, coat: .gray, pixelsPerUnit: 60)
        let done = expectation(description: "The pictures are drawn")
        var found: [CatFrame: CGImage] = [:]
        var returned = false
        renderer.draw([stand, sit, stand], urgent: true) { pictures in
            XCTAssertTrue(Thread.isMainThread)
            XCTAssertTrue(returned, "Not before the request returns")
            found = pictures
            done.fulfill()
        }
        returned = true
        wait(for: [done], timeout: 60)
        XCTAssertEqual(Set(found.keys), [stand, sit])
        XCTAssertTrue(renderer.picture(sit) === found[sit])

        // Kept pictures are handed over before the request returns.
        var again = 0
        renderer.draw([sit, stand], urgent: false) { again = $0.count }
        XCTAssertEqual(again, 2)

        // A request that was cancelled never answers.
        let drawing = renderer.draw([CatFrame(pose: .watch, coat: .gray, pixelsPerUnit: 60)], urgent: false) { _ in
            XCTFail("Cancelled")
        }
        drawing.cancel()
        XCTAssertTrue(drawing.isCancelled)
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
    }

    // MARK: - The layer that shows them

    func testAFigureShowsAPictureWhenItArrivesAndKeepsItUntilTheNext() throws {
        let frames = CatFrameSpy()
        frames.isHolding = true
        let figure = CatFigureLayer(source: frames)
        let body = try XCTUnwrap(figure.sublayers?.first)
        figure.show(.sit)
        figure.prepare(Look(coat: .ginger, pixelsPerUnit: 300, scale: 2), poses: [[.sit], [.stand]])
        XCTAssertNil(figure.shownPose, "Nothing to show yet")
        XCTAssertNil(body.contents)
        XCTAssertEqual(frames.heldCount, 2, "The picture it shows, and the other one after it")
        XCTAssertEqual(frames.urgent, [true, false])

        frames.release()
        XCTAssertEqual(figure.shownPose, .sit)
        XCTAssertNotNil(body.contents)
        let rect = CatModel.pixels(of: .sit, part: .whole, pixelsPerUnit: 300).rect(scale: 2)
        XCTAssertEqual(body.position, rect.origin)
        XCTAssertEqual(body.bounds.size, rect.size)
        XCTAssertEqual(body.contentsScale, 2)
        XCTAssertEqual(frames.drawn, [CatFrame(pose: .sit, coat: .ginger, pixelsPerUnit: 300),
                                      CatFrame(pose: .stand, coat: .ginger, pixelsPerUnit: 300)])

        // A pose without a picture: the one before stays until it is there.
        figure.show(.watch)
        XCTAssertEqual(figure.pose, .watch)
        XCTAssertEqual(figure.shownPose, .sit)
        frames.release()
        XCTAssertEqual(figure.shownPose, .watch)
        // A pose with one shows at once, and draws nothing.
        figure.show(.stand)
        XCTAssertEqual(figure.shownPose, .stand)
        XCTAssertEqual(frames.drawn.count, 3)

        // Another coat: the old picture stays up until the new one is there.
        figure.prepare(Look(coat: .gray, pixelsPerUnit: 300, scale: 2), poses: [[.stand]])
        XCTAssertFalse(figure.has(.stand))
        XCTAssertNotNil(body.contents)
        frames.release()
        XCTAssertTrue(figure.has(.stand))
        XCTAssertEqual(frames.drawn.last?.coat, .gray)

        // Cleared, it is empty, and pictures that were under way are not used.
        figure.prepare(Look(coat: .cream, pixelsPerUnit: 300, scale: 2), poses: [[.stand]])
        figure.clear()
        frames.release()
        XCTAssertNil(body.contents)
        XCTAssertNil(figure.shownPose)
        XCTAssertFalse(figure.has(.stand))
        XCTAssertFalse(frames.drawn.contains { $0.coat == .cream })
    }

    func testTheEyesAreASmallPictureOverTheBodyAndTheLatestLookWins() throws {
        let frames = CatFrameSpy()
        let figure = CatFigureLayer(source: frames)
        let eyeLayer = try XCTUnwrap(figure.sublayers?.last)
        figure.show(.stand)
        figure.prepare(Look(coat: .ginger, pixelsPerUnit: 300, scale: 1), poses: [[.stand]])
        XCTAssertNil(eyeLayer.contents, "Looking ahead, the body's own eyes show")
        XCTAssertEqual(frames.drawn.count, 1)
        let rect = CatModel.eyePixels(of: .stand, part: .whole, pixelsPerUnit: 300).rect(scale: 1)
        XCTAssertEqual(eyeLayer.position, rect.origin)
        XCTAssertEqual(eyeLayer.bounds.size, rect.size)

        var left = CatEyes()
        left.left = SIMD2(-12, 0)
        left.right = SIMD2(-12, 0)
        figure.eyes = left
        XCTAssertNotNil(eyeLayer.contents)
        XCTAssertEqual(figure.shownEyes?.eyes, left)
        XCTAssertEqual(frames.drawn.last, CatFrame(pose: .stand, coat: .ginger, pixelsPerUnit: 300, eyes: left))
        figure.eyes = .ahead
        XCTAssertNil(eyeLayer.contents)
        figure.eyes = left
        XCTAssertNotNil(eyeLayer.contents)
        XCTAssertEqual(frames.drawn.count, 2, "A look that was drawn is kept")

        // While one look is being drawn, the looks in between are skipped.
        frames.isHolding = true
        var first = left, between = left, last = left
        first.left.x = -6
        between.left.x = -2
        last.left.x = 4
        figure.eyes = first
        figure.eyes = between
        figure.eyes = last
        XCTAssertEqual(frames.heldCount, 1)
        XCTAssertEqual(figure.shownEyes?.eyes, left, "Until then the eyes stay as they were")
        frames.release()
        XCTAssertEqual(figure.shownEyes?.eyes, first)
        XCTAssertEqual(frames.heldCount, 1, "Then the look the eyes have by now")
        frames.release()
        XCTAssertEqual(figure.shownEyes?.eyes, last)
        XCTAssertFalse(frames.drawn.contains { $0.eyes == between })
        frames.isHolding = false

        // Closed, they are one picture wherever they looked.
        var closed = last
        closed.lid = 10
        figure.eyes = closed
        XCTAssertEqual(figure.shownEyes?.eyes, CatEyes(offsets: [], reach: .zero, lid: 10))

        // Another pose has eyes of its own, somewhere else. It shows when
        // they are there too: eyes that looked ahead for a frame would twitch.
        figure.eyes = left
        frames.isHolding = true
        figure.show(.sit)
        frames.release()
        XCTAssertEqual(figure.shownPose, .stand, "The picture of the pose is there, that of its eyes is not")
        XCTAssertEqual(frames.heldCount, 1)
        frames.release()
        frames.isHolding = false
        XCTAssertEqual(figure.shownPose, .sit)
        XCTAssertEqual(figure.shownEyes, CatFrame(pose: .sit, coat: .ginger, pixelsPerUnit: 300, eyes: left))
        XCTAssertNotNil(eyeLayer.contents)
        XCTAssertEqual(eyeLayer.position, CatModel.eyePixels(of: .sit, part: .whole, pixelsPerUnit: 300)
            .rect(scale: 1).origin)
        // A sleeping cat has none.
        figure.show(.sleep)
        XCTAssertNil(figure.shownEyes)
        XCTAssertNil(eyeLayer.contents)
    }

    func testABlinkPlaysTheLidsOverTheLookAndEndsByItself() throws {
        let frames = CatFrameSpy()
        let figure = CatFigureLayer(source: frames)
        let eyeLayer = try XCTUnwrap(figure.sublayers?.last)
        figure.blink()
        XCTAssertFalse(figure.isBlinking, "Nothing to blink with yet")
        figure.show(.stand)
        figure.prepare(Look(coat: .ginger, pixelsPerUnit: 300, scale: 1), poses: [[.stand]])

        figure.blink()
        XCTAssertTrue(figure.isBlinking)
        let blink = try XCTUnwrap(eyeLayer.animation(forKey: "blink") as? CAKeyframeAnimation)
        XCTAssertEqual(blink.keyPath, "contents")
        XCTAssertEqual(blink.values?.count, 5, "Closing, closed and opening")
        XCTAssertEqual(blink.calculationMode, .discrete)
        XCTAssertEqual(blink.duration, 0.2, accuracy: 0.001)
        XCTAssertEqual(blink.repeatCount, 0)
        XCTAssertTrue(blink.isRemovedOnCompletion)
        XCTAssertEqual(frames.drawn.compactMap { $0.eyes?.lid }.sorted(), [5, 9, 10])
        let drawn = frames.drawn.count
        figure.blink()
        XCTAssertEqual(frames.drawn.count, drawn, "One blink at a time")
        figure.endBlink()
        XCTAssertFalse(figure.isBlinking)
        figure.blink()
        XCTAssertEqual(frames.drawn.count, drawn, "The lids are kept for the next blink")
        figure.endBlink()

        // A blink that was ended before its pictures came does not start.
        frames.isHolding = true
        var look = CatEyes()
        look.left = SIMD2(7, 3)
        look.right = SIMD2(5, 3)
        figure.eyes = look
        figure.blink()
        XCTAssertTrue(figure.isBlinking, "Waiting for its pictures")
        figure.endBlink()
        frames.release()
        XCTAssertNil(eyeLayer.animation(forKey: "blink"))
        XCTAssertFalse(figure.isBlinking)
        // The lids close over the eyes as they look.
        XCTAssertTrue(frames.drawn.contains { $0.eyes?.left == SIMD2(7, 3) && $0.eyes?.lid == 5 })
    }

    func testTheStepsOfAWalkJoinInWhenTheirPicturesArrive() throws {
        let frames = CatFrameSpy()
        frames.isHolding = true
        let figure = CatFigureLayer(source: frames)
        figure.show(.stand)
        figure.prepare(Look(coat: .ginger, pixelsPerUnit: 300, scale: 1), poses: [[.stand], CatPose.walkCycle])
        XCTAssertFalse(figure.isReady(for: CatPose.walkCycle))
        figure.run(CatPose.walkCycle, period: 0.8, for: 6)
        XCTAssertNil(figure.runAnimation, "No pictures to show yet")
        frames.release(1)
        XCTAssertEqual(figure.shownPose, .stand)
        XCTAssertNil(figure.runAnimation, "It stands until every step is there")
        frames.release()
        XCTAssertTrue(figure.isReady(for: [.stand] + CatPose.walkCycle))
        let run = try XCTUnwrap(figure.runAnimation as? CAKeyframeAnimation)
        XCTAssertEqual(run.keyPath, "contents")
        XCTAssertEqual(run.values?.count, 24)
        XCTAssertEqual(run.calculationMode, .discrete)
        XCTAssertEqual(run.duration, 0.8, accuracy: 0.001)
        XCTAssertLessThanOrEqual(run.repeatDuration, 6, "It ends with the walk that began before")
        XCTAssertGreaterThan(run.repeatDuration, 4)

        figure.stopRunning()
        XCTAssertNil(figure.runAnimation)
        // With the pictures there, the steps start with the walk.
        figure.run(CatPose.walkCycle, period: 0.8, for: 3)
        XCTAssertEqual(figure.runAnimation?.repeatDuration, 3)
        figure.run(CatPose.walkCycle, period: 0.8, for: 0)
        XCTAssertNil(figure.runAnimation, "A walk of no length shows nothing, and ends the one before")

        // Steps that begin later, after a turn: for their whole time.
        let later = CACurrentMediaTime() + 0.4
        figure.run(CatPose.walkCycle, period: 0.8, for: 3, from: later)
        XCTAssertEqual(figure.runAnimation?.repeatDuration, 3)
        XCTAssertEqual(figure.runAnimation?.beginTime ?? 0, later, accuracy: 0.0001)
        figure.run(CatPose.walkCycle, period: 0.8, for: 0)
        XCTAssertNil(figure.runAnimation, "A walk of no length shows nothing, and ends the one before")

        // Without a source of pictures a figure stays empty and does nothing.
        let empty = CatFigureLayer(source: nil)
        empty.show(.stand)
        empty.prepare(Look(coat: .ginger, pixelsPerUnit: 300, scale: 1), poses: [[.stand]])
        empty.eyes = CatEyes(offsets: [], reach: .zero, lid: 10)
        empty.blink()
        empty.run(CatPose.walkCycle, period: 0.8, for: 3)
        XCTAssertFalse(empty.play(CatPose.turning, interval: 0.03, from: CACurrentMediaTime()))
        XCTAssertNil(empty.shownPose)
        XCTAssertTrue(empty.isReady(for: CatPose.walkCycle), "Nothing to wait for")
        XCTAssertFalse(empty.isBlinking)
        XCTAssertNil(empty.runAnimation)
        XCTAssertNil(empty.playAnimation)
    }

    func testPicturesArePlayedOnceOverThePoseWithTheirOwnEyes() throws {
        let frames = CatFrameSpy()
        let figure = CatFigureLayer(source: frames)
        let body = try XCTUnwrap(figure.sublayers?.first)
        let eyeLayer = try XCTUnwrap(figure.sublayers?.last)
        figure.show(.sit)
        figure.prepare(Look(coat: .ginger, pixelsPerUnit: 300, scale: 1), poses: [[.sit], [.stand] + CatPose.turning])
        let start = CACurrentMediaTime()
        XCTAssertFalse(figure.play(CatPose.turning, interval: 0.05, from: start),
                       "The pictures of a turn lie where a standing cat does, not a sitting one")
        XCTAssertNil(figure.playAnimation)

        // A pose that still waits for the picture of its eyes shows under
        // the played pictures at once: its eyes are hidden until they end.
        var look = CatEyes()
        look.left = SIMD2(9, 2)
        look.right = SIMD2(9, 2)
        figure.eyes = look
        frames.isHolding = true
        figure.show(.stand)
        XCTAssertEqual(figure.shownPose, .sit, "Waiting for the standing cat's eyes")
        XCTAssertTrue(figure.play(CatPose.turning, interval: 0.05, from: start))
        XCTAssertEqual(figure.shownPose, .stand)
        let play = try XCTUnwrap(figure.playAnimation as? CAKeyframeAnimation)
        XCTAssertEqual(play.keyPath, "contents")
        XCTAssertEqual(play.values?.count, 6)
        XCTAssertEqual(play.calculationMode, .discrete)
        XCTAssertEqual(play.duration, 0.3, accuracy: 0.0001)
        XCTAssertEqual(play.beginTime, start, accuracy: 0.0001)
        XCTAssertEqual(play.repeatCount, 0)
        XCTAssertTrue(play.isRemovedOnCompletion)
        let hidden = try XCTUnwrap(eyeLayer.animation(forKey: "play") as? CABasicAnimation)
        XCTAssertEqual(hidden.duration, 0.3, accuracy: 0.0001)
        XCTAssertTrue(body.animation(forKey: "play") === play)
        // The eyes arrive and lie under the hiding, for when it ends.
        frames.release()
        frames.isHolding = false
        XCTAssertEqual(figure.shownEyes, CatFrame(pose: .stand, coat: .ginger, pixelsPerUnit: 300, eyes: look))
        XCTAssertNotNil(figure.playAnimation)

        // A pose that lies elsewhere ends them; so does another look.
        figure.show(.sit)
        XCTAssertNil(figure.playAnimation)
        XCTAssertNil(eyeLayer.animation(forKey: "play"))
        figure.show(.stand)
        XCTAssertTrue(figure.play(CatPose.turning, interval: 0.05, from: start))
        figure.stopPlaying()
        XCTAssertNil(figure.playAnimation)
        XCTAssertTrue(figure.play(CatPose.turning, interval: 0.05, from: start))
        figure.prepare(Look(coat: .gray, pixelsPerUnit: 300, scale: 1), poses: [[.stand]])
        XCTAssertNil(figure.playAnimation)
    }
}

/// The pixels of a picture the renderer made: BGRA, with y down.
private struct Picture {
    let width: Int
    let height: Int
    private let bytesPerRow: Int
    private let bytes: Data

    init?(_ image: CGImage) {
        guard let data = image.dataProvider?.data as Data?, image.bitsPerPixel == 32 else { return nil }
        width = image.width
        height = image.height
        bytesPerRow = image.bytesPerRow
        bytes = data
    }

    func colour(x: Int, y: Int) -> (red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8) {
        let index = y * bytesPerRow + x * 4
        return (bytes[index + 2], bytes[index + 1], bytes[index], bytes[index + 3])
    }

    private func isOpaque(_ x: Int, _ y: Int) -> Bool { bytes[y * bytesPerRow + x * 4 + 3] > 127 }

    var opaqueCount: Int {
        var count = 0
        for y in 0..<height {
            for x in 0..<width where isOpaque(x, y) { count += 1 }
        }
        return count
    }

    /// The pixels that are more opaque than not: the cat without the thin
    /// ends of its whiskers.
    var opaqueBox: (minX: Int, minY: Int, maxX: Int, maxY: Int)? {
        var box: (minX: Int, minY: Int, maxX: Int, maxY: Int)?
        for y in 0..<height {
            for x in 0..<width where isOpaque(x, y) {
                box = box.map { (min($0.minX, x), min($0.minY, y), max($0.maxX, x), max($0.maxY, y)) } ?? (x, y, x, y)
            }
        }
        return box
    }
}

/// Pictures of the cat without a GPU: every frame is a dot, at once or when
/// a test says so. Shared with the companions' tests.
final class CatFrameSpy: CatFrameSource {
    /// Every frame that was drawn, in order. A frame is drawn once.
    private(set) var drawn: [CatFrame] = []
    /// Whether each request was urgent, in order.
    private(set) var urgent: [Bool] = []
    /// Holding, pictures that are not kept arrive when `release` is called.
    var isHolding = false
    private var kept: [CatFrame: CGImage] = [:]
    private var held: [() -> Void] = []

    var heldCount: Int { held.count }

    func picture(_ frame: CatFrame) -> CGImage? { kept[frame] }

    @discardableResult
    func draw(_ frames: [CatFrame], urgent: Bool, completion: @escaping ([CatFrame: CGImage]) -> Void) -> CatDrawing {
        let drawing = CatDrawing()
        self.urgent.append(urgent)
        let finish = { [self] in
            guard !drawing.isCancelled else { return }
            var found: [CatFrame: CGImage] = [:]
            for frame in frames {
                if kept[frame] == nil {
                    drawn.append(frame)
                    kept[frame] = Self.dot()
                }
                found[frame] = kept[frame]
            }
            completion(found)
        }
        if isHolding, frames.contains(where: { kept[$0] == nil }) {
            held.append(finish)
        } else {
            finish()
        }
        return drawing
    }

    /// Lets the pictures of the first `count` waiting requests arrive.
    func release(_ count: Int = .max) {
        let ready = Array(held.prefix(count))
        held.removeFirst(ready.count)
        ready.forEach { $0() }
    }

    private static func dot() -> CGImage {
        let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        guard let image = context?.makeImage() else { fatalError("A bitmap of one pixel cannot fail") }
        return image
    }
}
