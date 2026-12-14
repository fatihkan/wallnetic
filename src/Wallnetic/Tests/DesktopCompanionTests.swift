import XCTest
@testable import Wallnetic

/// #370: the desktop companion's rules, placement, gaze, settings, drawing
/// and hosting, and that it follows the pointer and runs a timer only while
/// some display's companion is active.
final class DesktopCompanionTests: XCTestCase {
    private var suite: String!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        suite = "DesktopCompanionTests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDown() {
        if let defaults, let suite { defaults.removePersistentDomain(forName: suite) }
        super.tearDown()
    }

    // MARK: - Policy

    func testThePolicyHidesRestsOrWakesForEveryPauseReason() {
        typealias Policy = DesktopCompanionPolicy
        XCTAssertEqual(Policy.state(enabled: true, hasPresentedFrame: true, reasons: []), .active)
        XCTAssertEqual(Policy.state(enabled: false, hasPresentedFrame: true, reasons: []), .hidden)
        XCTAssertEqual(Policy.state(enabled: true, hasPresentedFrame: false, reasons: []), .hidden)
        for reason in PlaybackPauseReason.allCases {
            let unseen = DesktopClockPolicy.sessionHidingReasons.contains(reason)
            XCTAssertEqual(Policy.state(enabled: true, hasPresentedFrame: true, reasons: [reason]),
                           unseen ? .hidden : .resting, "\(reason)")
            XCTAssertEqual(Policy.state(enabled: true, hasPresentedFrame: true, reasons: [.manual, reason]),
                           unseen ? .hidden : .resting, "manual and \(reason)")
        }
    }

    // MARK: - Placement

    func testWidthIsAShareOfTheVisibleHeightUpToAShareOfTheWidth() {
        let wide = CGRect(x: 0, y: 80, width: 1920, height: 970)
        XCTAssertEqual(DesktopCompanionLayout.width(.small, in: wide), 136)
        XCTAssertEqual(DesktopCompanionLayout.width(.medium, in: wide), 194)
        XCTAssertEqual(DesktopCompanionLayout.width(.large, in: wide), 272)
        // A portrait display: 28 % of the height would be wider than 45 % of the width.
        let narrow = CGRect(x: 0, y: 0, width: 600, height: 1900)
        XCTAssertEqual(DesktopCompanionLayout.width(.large, in: narrow), 270)
    }

    func testCornersStandOnTheDisplaysEdgeAndTheMiddleOnTheDock() {
        // A bottom Dock 80 points high.
        let visible = CGRect(x: 0, y: 80, width: 1920, height: 970)
        XCTAssertEqual(DesktopCompanionLayout.base(width: 194, position: .bottomLeading, visible: visible),
                       CGPoint(x: 212, y: 0))
        XCTAssertEqual(DesktopCompanionLayout.base(width: 194, position: .bottomTrailing, visible: visible),
                       CGPoint(x: 1708, y: 0))
        XCTAssertEqual(DesktopCompanionLayout.base(width: 194, position: .bottomCenter, visible: visible),
                       CGPoint(x: 960, y: 80))
        // A Dock on the left: the middle stands on the display's edge, and
        // the corners keep clear of the Dock.
        let side = CGRect(x: 90, y: 0, width: 1830, height: 1050)
        XCTAssertEqual(DesktopCompanionLayout.base(width: 200, position: .bottomCenter, visible: side),
                       CGPoint(x: 1005, y: 0))
        XCTAssertEqual(DesktopCompanionLayout.base(width: 200, position: .bottomLeading, visible: side).x, 300)
    }

    func testTheCompanionStaysInsideADisplayNarrowerThanItsMargins() {
        let visible = CGRect(x: 0, y: 0, width: 220, height: 2000)
        for position in DesktopCompanionSettings.Position.allCases {
            let base = DesktopCompanionLayout.base(width: 200, position: position, visible: visible)
            XCTAssertGreaterThanOrEqual(base.x - 100, visible.minX, "\(position)")
            XCTAssertLessThanOrEqual(base.x + 100, visible.maxX, "\(position)")
        }
    }

    // MARK: - Gaze

    func testAPupilMovesTowardThePointAndNeverPastItsReach() {
        let reach = CGSize(width: 10, height: 6)
        func offset(_ x: CGFloat, _ y: CGFloat) -> CGSize {
            CompanionGaze.offset(toward: CGPoint(x: x, y: y), from: .zero, reach: reach, falloff: 50)
        }
        XCTAssertEqual(offset(0, 0), .zero)
        XCTAssertEqual(offset(100, 0).width, 10, accuracy: 0.001)
        XCTAssertEqual(offset(100, 0).height, 0, accuracy: 0.001)
        XCTAssertEqual(offset(0, -5000).height, -6, accuracy: 0.001)
        XCTAssertEqual(offset(-50, 0).width, -10, accuracy: 0.001)
        for angle in stride(from: 0.0, to: 2 * Double.pi, by: 0.3) {
            let found = offset(CGFloat(cos(angle)) * 400, CGFloat(sin(angle)) * 400)
            let radius = pow(found.width / reach.width, 2) + pow(found.height / reach.height, 2)
            XCTAssertEqual(radius, 1, accuracy: 0.001, "angle \(angle)")
        }
    }

    func testTheEyesSettleAsThePointComesClose() {
        let reach = CGSize(width: 10, height: 6)
        let widths = [5, 15, 25, 40, 50].map {
            CompanionGaze.offset(toward: CGPoint(x: $0, y: 0), from: .zero, reach: reach, falloff: 50).width
        }
        XCTAssertEqual(widths, widths.sorted(), "Nearer is never farther out")
        XCTAssertEqual(widths[2], 10 * CGFloat(sin(Double.pi / 4)), accuracy: 0.001, "Half-way is eased")
        XCTAssertLessThan(widths[0], 2)
        XCTAssertEqual(CompanionGaze.offset(toward: CGPoint(x: 9, y: 9), from: .zero, reach: reach, falloff: 0), .zero)
    }

    // MARK: - Settings

    func testSettingsStartOffInTheBottomRightCornerMediumAndCharcoal() {
        let preferences = DesktopCompanionSettings(defaults: defaults).preferences
        XCTAssertFalse(preferences.isEnabled)
        XCTAssertEqual(preferences.position, .bottomTrailing)
        XCTAssertEqual(preferences.size, .medium)
        XCTAssertEqual(preferences.coat, .charcoal)
    }

    func testSettingsPersistAcrossInstances() {
        DesktopCompanionSettings(defaults: defaults).update {
            $0.isEnabled = true
            $0.position = .bottomCenter
            $0.size = .large
            $0.coat = .ginger
        }
        var expected = DesktopCompanionSettings.Preferences()
        expected.isEnabled = true
        expected.position = .bottomCenter
        expected.size = .large
        expected.coat = .ginger
        XCTAssertEqual(DesktopCompanionSettings(defaults: defaults).preferences, expected)
    }

    func testAMissingOrUnknownValueTakesItsDefaultAndTheRestIsKept() {
        // As a later version with another coat and another setting would store it.
        let stored = #"{"isEnabled": true, "coat": "tuxedo", "position": "bottomCenter", "sound": "purr"}"#
        defaults.set(Data(stored.utf8), forKey: DesktopCompanionSettings.storageKey)
        let preferences = DesktopCompanionSettings(defaults: defaults).preferences
        XCTAssertTrue(preferences.isEnabled)
        XCTAssertEqual(preferences.position, .bottomCenter)
        XCTAssertEqual(preferences.coat, .charcoal)
        XCTAssertEqual(preferences.size, .medium)

        defaults.set(Data("not json".utf8), forKey: DesktopCompanionSettings.storageKey)
        XCTAssertEqual(DesktopCompanionSettings(defaults: defaults).preferences, .init())
    }

    func testSettingsPublishOnlyRealChanges() {
        let settings = DesktopCompanionSettings(defaults: defaults)
        var published = 0
        let observer = settings.$preferences.dropFirst().sink { _ in published += 1 }
        settings.update { $0.isEnabled = false }
        XCTAssertEqual(published, 0)
        settings.update { $0.coat = .gray }
        XCTAssertEqual(published, 1)
        observer.cancel()
    }

    func testEveryChoiceHasATitle() {
        let titles = DesktopCompanionSettings.Position.allCases.map(\.title)
            + DesktopCompanionSettings.Size.allCases.map(\.title) + DesktopCompanionSettings.Coat.allCases.map(\.title)
        XCTAssertFalse(titles.contains(""))
        XCTAssertEqual(Set(DesktopCompanionSettings.Coat.allCases.map(\.title)).count, 4)
    }

    // MARK: - Showing, resting and hiding

    func testOffNothingShowsAndNothingRuns() {
        let companion = makeCompanion(enabled: false)
        companion.coordinator.update(playing([1, 2]))
        XCTAssertFalse(companion.isShowing(1))
        XCTAssertFalse(companion.isShowing(2))
        XCTAssertTrue(companion.isIdle)
        XCTAssertEqual(companion.pointer.starts, 0)
    }

    func testOnACatShowsOnEveryDisplayWithAFrameAndFollowsThePointer() throws {
        let companion = makeCompanion()
        XCTAssertFalse(companion.isShowing(1), "Nothing is known about the displays yet")
        companion.coordinator.update([.init(id: 1, hasPresentedFrame: true, reasons: []),
                                      .init(id: 2, hasPresentedFrame: false, reasons: [])])
        XCTAssertTrue(companion.isShowing(1))
        XCTAssertFalse(companion.isShowing(2), "No frame to stand on")
        XCTAssertTrue(companion.coordinator.isFollowingPointer)
        XCTAssertTrue(companion.coordinator.hasPendingBlink)
        let cat = try XCTUnwrap(companion.coordinator.view(for: 1)).cat
        XCTAssertTrue(cat.eyesAreOpen)
        XCTAssertFalse(cat.isAsleep)
    }

    func testTheCatStandsWhereTheSettingsSay() throws {
        let companion = makeCompanion()
        companion.coordinator.update(playing([1, 2]))
        let first = try XCTUnwrap(companion.coordinator.view(for: 1))
        XCTAssertEqual(first.content, .init(width: 194, base: CGPoint(x: 1708, y: 0), scale: 1, coat: .charcoal))
        XCTAssertEqual(first.cat.position, CGPoint(x: 1708, y: 0))
        XCTAssertEqual(first.cat.width, 194)
        // The second display has no Dock and is a Retina display.
        let second = try XCTUnwrap(companion.coordinator.view(for: 2))
        XCTAssertEqual(second.content?.scale, 2)
        XCTAssertEqual(second.content?.width, 282)

        companion.settings.update {
            $0.position = .bottomCenter
            $0.size = .small
            $0.coat = .cream
        }
        XCTAssertEqual(first.content, .init(width: 136, base: CGPoint(x: 960, y: 80), scale: 1, coat: .cream),
                       "Applied at once, on top of the Dock")
        XCTAssertEqual(first.cat.coat, .cream)
        XCTAssertEqual(second.content?.base, CGPoint(x: 1280, y: 0), "No Dock here: on the display's edge")
    }

    func testTheEyesFollowThePointerInEachDisplaysOwnCoordinates() throws {
        let companion = makeCompanion()
        companion.pointer.location = CGPoint(x: 100, y: 900)
        companion.coordinator.update(playing([1, 2]))
        let first = try XCTUnwrap(companion.coordinator.view(for: 1)).cat
        let second = try XCTUnwrap(companion.coordinator.view(for: 2)).cat
        // Shown looking at the pointer, before it moves: up and to the left of both cats.
        for offset in first.pupilOffsets + second.pupilOffsets {
            XCTAssertLessThan(offset.width, -3)
            XCTAssertGreaterThan(offset.height, 1)
        }

        // On the second display, to the right of its cat and level with its
        // eyes: the first display's cat looks right too, across the displays.
        let eyeHeight = PeekingCatLayer.eyeHeight * second.width
        companion.pointer.move(to: CGPoint(x: 1920 + 2500, y: eyeHeight))
        for offset in first.pupilOffsets + second.pupilOffsets {
            XCTAssertGreaterThan(offset.width, 3)
        }
        for offset in second.pupilOffsets {
            XCTAssertEqual(offset.height, 0, accuracy: 0.01)
        }
        // Straight above the first cat.
        companion.pointer.move(to: CGPoint(x: 1708, y: 1000))
        XCTAssertEqual(first.pupilOffsets[0].width, -first.pupilOffsets[1].width, accuracy: 0.001)
        XCTAssertGreaterThan(first.pupilOffsets[0].height, 4)
    }

    func testAPausedDisplayRestsWithClosedEyesAndDoesNotTrack() throws {
        let companion = makeCompanion()
        companion.pointer.location = CGPoint(x: 100, y: 900)
        companion.coordinator.update([.init(id: 1, hasPresentedFrame: true, reasons: [.manual]),
                                      .init(id: 2, hasPresentedFrame: true, reasons: [])])
        let resting = try XCTUnwrap(companion.coordinator.view(for: 1)).cat
        let awake = try XCTUnwrap(companion.coordinator.view(for: 2)).cat
        XCTAssertTrue(companion.isShowing(1), "A paused wallpaper keeps its frame, and its cat")
        XCTAssertTrue(resting.isAsleep)
        XCTAssertFalse(resting.eyesAreOpen)
        XCTAssertEqual(resting.pupilOffsets, [.zero, .zero])
        XCTAssertFalse(awake.isAsleep)
        XCTAssertTrue(companion.coordinator.isFollowingPointer, "The other display's cat is awake")

        companion.pointer.move(to: CGPoint(x: 1700, y: 60))
        XCTAssertEqual(resting.pupilOffsets, [.zero, .zero])
        XCTAssertFalse(resting.isDucked, "A sleeping cat does not duck")
        XCTAssertNotEqual(awake.pupilOffsets, [.zero, .zero])

        // Playback resumes: the cat wakes looking at the pointer.
        companion.coordinator.update(playing([1, 2]))
        XCTAssertFalse(resting.isAsleep)
        XCTAssertTrue(resting.eyesAreOpen)
        XCTAssertNotEqual(resting.pupilOffsets, [.zero, .zero])
    }

    func testWithEveryCompanionRestingOrHiddenNothingRuns() {
        let companion = makeCompanion()
        companion.coordinator.update(playing([1, 2]))
        XCTAssertFalse(companion.isIdle)
        XCTAssertEqual(companion.timers.pendingCount, 1)

        companion.coordinator.update([.init(id: 1, hasPresentedFrame: true, reasons: [.fullscreen]),
                                      .init(id: 2, hasPresentedFrame: true, reasons: [.calm, .timer])])
        XCTAssertTrue(companion.isShowing(1))
        XCTAssertTrue(companion.isIdle, "Resting: no pointer source, no timer")
        XCTAssertEqual(companion.timers.pendingCount, 0)
        XCTAssertNil(companion.pointer.onMove)
        XCTAssertTrue(companion.coordinator.isObservingChanges, "A resting cat is still drawn for its display")

        companion.coordinator.update(playing([1, 2]))
        XCTAssertFalse(companion.isIdle)
        companion.settings.update { $0.isEnabled = false }
        XCTAssertFalse(companion.isShowing(1))
        XCTAssertTrue(companion.isIdle)
        XCTAssertFalse(companion.coordinator.isObservingChanges)
        XCTAssertEqual(companion.pointer.starts, 2)
        XCTAssertEqual(companion.pointer.stops, 2)
    }

    func testSleepLockAndTheScreenSaverHideEveryCompanion() {
        for reason in DesktopClockPolicy.sessionHidingReasons {
            let companion = makeCompanion()
            companion.coordinator.update(playing([1, 2]))
            companion.coordinator.update([.init(id: 1, hasPresentedFrame: true, reasons: [reason]),
                                          .init(id: 2, hasPresentedFrame: true, reasons: [.manual, reason])])
            XCTAssertFalse(companion.isShowing(1), "\(reason)")
            XCTAssertFalse(companion.isShowing(2), "\(reason)")
            XCTAssertTrue(companion.isIdle, "\(reason)")
            XCTAssertFalse(companion.coordinator.isObservingChanges, "\(reason)")
        }
    }

    // MARK: - Ducking and blinking

    func testTheCatDucksNearThePointerAndComesBackUpWithAGap() throws {
        let companion = makeCompanion()
        companion.pointer.location = CGPoint(x: 100, y: 900)
        companion.coordinator.update(playing([1]))
        let view = try XCTUnwrap(companion.coordinator.view(for: 1))
        let head = CGPoint(x: 1708, y: PeekingCatLayer.eyeHeight * 194)
        func move(_ distance: CGFloat) {
            companion.pointer.move(to: CGPoint(x: head.x, y: head.y + distance))
        }
        XCTAssertFalse(view.cat.isDucked)
        move(0.8 * 194)
        XCTAssertFalse(view.cat.isDucked, "Between the two distances it stays as it is")
        move(0.5 * 194)
        XCTAssertTrue(view.cat.isDucked)
        XCTAssertTrue(view.cat.isAnimating, "It ducks with a movement")
        XCTAssertTrue(view.cat.eyesAreOpen)
        move(0.8 * 194)
        XCTAssertTrue(view.cat.isDucked, "Between the two distances it stays as it is")
        move(1.0 * 194)
        XCTAssertFalse(view.cat.isDucked)

        // Ducked when playback pauses: it sleeps at full height.
        move(0.5 * 194)
        companion.coordinator.update([.init(id: 1, hasPresentedFrame: true, reasons: [.idle])])
        XCTAssertTrue(view.cat.isAsleep)
        XCTAssertFalse(view.cat.isDucked)
    }

    func testTheCatBlinksEveryFewSecondsWhileItIsAwake() throws {
        let companion = makeCompanion()
        companion.coordinator.update(playing([1]))
        let cat = try XCTUnwrap(companion.coordinator.view(for: 1)).cat
        XCTAssertEqual(companion.timers.intervals, [3], "The shortest interval, as the test's randomness says")
        XCTAssertFalse(cat.isAnimating)

        companion.timers.fire()
        XCTAssertTrue(cat.isAnimating)
        XCTAssertEqual(companion.timers.pendingCount, 1, "Armed again")
        XCTAssertEqual(companion.timers.intervals.count, 2)

        // Updates between blinks do not arm a second timer.
        companion.coordinator.update(playing([1]))
        companion.pointer.move(to: CGPoint(x: 5, y: 5))
        XCTAssertEqual(companion.timers.pendingCount, 1)

        companion.coordinator.update([.init(id: 1, hasPresentedFrame: true, reasons: [.battery])])
        XCTAssertEqual(companion.timers.pendingCount, 0)
        XCTAssertFalse(companion.coordinator.hasPendingBlink)
    }

    func testReduceMotionKeepsTheEyesFollowingWithoutBlinkOrDuck() throws {
        let companion = makeCompanion()
        companion.screens.reducesMotion = true
        companion.pointer.location = CGPoint(x: 100, y: 900)
        companion.coordinator.update(playing([1]))
        let cat = try XCTUnwrap(companion.coordinator.view(for: 1)).cat
        XCTAssertTrue(companion.coordinator.isFollowingPointer)
        XCTAssertFalse(companion.coordinator.hasPendingBlink)
        XCTAssertEqual(companion.timers.pendingCount, 0)

        companion.pointer.move(to: CGPoint(x: 1708, y: 80))
        XCTAssertFalse(cat.isDucked)
        XCTAssertFalse(cat.isAnimating)
        XCTAssertGreaterThan(cat.pupilOffsets[0].height, 0, "The eyes still follow")

        // Turned off again: the cat blinks and ducks as before.
        companion.screens.reducesMotion = false
        companion.coordinator.update(playing([1]))
        XCTAssertTrue(companion.coordinator.hasPendingBlink)
        XCTAssertTrue(cat.isDucked)

        // Turned on while the cat is ducked: it comes up and stays.
        companion.screens.reducesMotion = true
        companion.coordinator.update(playing([1]))
        XCTAssertFalse(cat.isDucked)
        XCTAssertFalse(companion.coordinator.hasPendingBlink)
        XCTAssertEqual(companion.timers.pendingCount, 0)
    }

    func testABlinkIsAlsoWhenAMovedDockIsNoticed() throws {
        let companion = makeCompanion()
        companion.settings.update { $0.position = .bottomCenter }
        companion.coordinator.update(playing([1]))
        let view = try XCTUnwrap(companion.coordinator.view(for: 1))
        XCTAssertEqual(view.content?.base, CGPoint(x: 960, y: 80))

        // The Dock is hidden; nothing announces it.
        companion.screens.geometry[1] = .init(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                                              visibleFrame: CGRect(x: 0, y: 0, width: 1920, height: 1050), scale: 1)
        companion.timers.fire()
        XCTAssertEqual(view.content?.base, CGPoint(x: 960, y: 0))
        XCTAssertEqual(view.cat.position, CGPoint(x: 960, y: 0))
        XCTAssertEqual(companion.timers.pendingCount, 1)
    }

    // MARK: - Displays and cleanup

    func testRemovingADisplayRemovesOnlyItsCompanion() throws {
        let companion = makeCompanion()
        companion.coordinator.update(playing([1, 2]))
        let removed = try XCTUnwrap(companion.coordinator.view(for: 2))
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        host.addSubview(removed)

        companion.coordinator.removeView(for: 2)
        XCTAssertNil(companion.coordinator.view(for: 2))
        XCTAssertNil(removed.superview)
        XCTAssertTrue(companion.isShowing(1))
        XCTAssertTrue(companion.coordinator.isFollowingPointer)

        companion.coordinator.removeView(for: 1)
        XCTAssertTrue(companion.isIdle, "No display left")
    }

    func testCleanupLeavesNoPointerSourceTimerObserverOrView() {
        let companion = makeCompanion()
        companion.coordinator.update(playing([1, 2]))
        companion.coordinator.cleanup()
        XCTAssertTrue(companion.isIdle)
        XCTAssertFalse(companion.coordinator.isObservingChanges)
        XCTAssertNil(companion.coordinator.view(for: 1))
        XCTAssertNil(companion.pointer.onMove)

        // Settings changed afterwards reach nothing.
        companion.settings.update { $0.coat = .gray }
        companion.coordinator.update(playing([1, 2]))
        XCTAssertTrue(companion.isIdle)
    }

    // MARK: - Drawing

    func testTheCatIsDrawnOnceForASizeAScaleAndACoat() throws {
        let frames = CatFrameSpy()
        let cat = PeekingCatLayer(frames: frames)
        cat.build(width: 200, scale: 2, coat: .ginger)
        // Two pictures: the head with the body, and the paws that stay on
        // the edge while the head ducks behind them.
        let unit = 200 / PeekingCatLayer.unitsPerWidth * 2
        XCTAssertEqual(frames.drawn, [CatFrame(pose: .peek, part: .figure, coat: .ginger, pixelsPerUnit: unit),
                                      CatFrame(pose: .peek, part: .paws, coat: .ginger, pixelsPerUnit: unit)])
        let figure = try XCTUnwrap(cat.sublayers?.first as? CatFigureLayer)
        XCTAssertEqual(figure.shownPose, .peek)
        XCTAssertEqual(figure.contentsScale, 1, "The pictures carry the display's scale, not the layer")

        cat.build(width: 200, scale: 2, coat: .ginger)
        cat.look(at: nil)
        cat.setDucked(true, animated: false)
        XCTAssertEqual(frames.drawn.count, 2, "The same request draws nothing again, and neither does a move")
        cat.build(width: 300, scale: 2, coat: .ginger)
        XCTAssertEqual(frames.drawn.count, 4)
        XCTAssertEqual(cat.width, 300)
        cat.build(width: 300, scale: 1, coat: .ginger)
        XCTAssertEqual(frames.drawn.count, 6, "Another display scale has other pixels")
        cat.build(width: 300, scale: 1, coat: .cream)
        XCTAssertEqual(frames.drawn.count, 8)
        XCTAssertEqual(frames.drawn.last?.coat, .cream)

        // Cleared, the cat has no picture and asks again when it is shown.
        cat.clear()
        XCTAssertEqual(cat.width, 0)
        XCTAssertNil(figure.shownPose)
        cat.build(width: 300, scale: 1, coat: .cream)
        XCTAssertEqual(figure.shownPose, .peek)
        XCTAssertEqual(frames.drawn.count, 8, "The pictures were kept by the one who draws them")
    }

    func testTheEyesLookAtAPointAndAheadWithoutOne() throws {
        let frames = CatFrameSpy()
        let cat = PeekingCatLayer(frames: frames)
        cat.build(width: 200, scale: 1, coat: .charcoal)
        XCTAssertEqual(cat.pupilOffsets, [.zero, .zero])
        XCTAssertEqual(cat.reach.width, 6.45, accuracy: 0.01, "At 200 points wide")
        XCTAssertEqual(cat.reach.height, 5.82, accuracy: 0.01)
        let figure = try XCTUnwrap(cat.sublayers?.first as? CatFigureLayer)
        XCTAssertNil(figure.shownEyes, "Looking ahead, the picture's own eyes show")

        cat.look(at: CGPoint(x: 5000, y: 40))
        for offset in cat.pupilOffsets {
            XCTAssertEqual(offset.width, cat.reach.width, accuracy: 0.01, "The whole reach")
            XCTAssertEqual(offset.height, 0, accuracy: 0.05)
        }
        // The eyes are a picture of their own over the head's.
        XCTAssertEqual(figure.shownEyes?.eyes?.left, SIMD2(12, 0))
        XCTAssertEqual(figure.shownEyes?.eyes?.right, SIMD2(12, 0))
        XCTAssertEqual(frames.drawn.last?.part, .figure)
        let drawn = frames.drawn.count
        cat.look(at: CGPoint(x: 5010, y: 41))
        XCTAssertEqual(frames.drawn.count, drawn, "A pointer that moved a little far away draws nothing")
        // Between the eyes and just above them: they turn toward each other.
        cat.look(at: CGPoint(x: 0, y: 60))
        XCTAssertGreaterThan(cat.pupilOffsets[0].width, 0)
        XCTAssertLessThan(cat.pupilOffsets[1].width, 0)

        cat.look(at: nil)
        XCTAssertEqual(cat.pupilOffsets, [.zero, .zero])

        // Twice as wide, twice the reach.
        cat.build(width: 400, scale: 1, coat: .charcoal)
        cat.look(at: CGPoint(x: -9000, y: 80))
        XCTAssertEqual(cat.pupilOffsets[0].width, -12.91, accuracy: 0.01)
    }

    func testASleepingCatHasClosedEyesAndDoesNotBlink() throws {
        let cat = PeekingCatLayer(frames: CatFrameSpy())
        cat.build(width: 200, scale: 1, coat: .gray)
        XCTAssertTrue(cat.eyesAreOpen)
        cat.blink()
        XCTAssertTrue(cat.isAnimating)

        cat.setDucked(true, animated: false)
        cat.setAsleep(true)
        XCTAssertFalse(cat.eyesAreOpen)
        XCTAssertFalse(cat.isDucked)
        XCTAssertFalse(cat.isAnimating, "Falling asleep ends the blink")
        cat.blink()
        XCTAssertFalse(cat.isAnimating)

        // A new size keeps it asleep.
        cat.build(width: 260, scale: 2, coat: .gray)
        XCTAssertFalse(cat.eyesAreOpen)
        let figure = try XCTUnwrap(cat.sublayers?.first as? CatFigureLayer)
        XCTAssertEqual(figure.shownEyes?.eyes?.lid, 10, "The picture of closed eyes lies over the open ones")
        cat.setAsleep(false)
        XCTAssertTrue(cat.eyesAreOpen)
        XCTAssertNil(figure.shownEyes)
    }

    func testDuckingLowersTheHeadAndLeavesThePawsOnTheEdge() throws {
        let cat = PeekingCatLayer(frames: CatFrameSpy())
        cat.build(width: 200, scale: 1, coat: .charcoal)
        let figure = try XCTUnwrap(cat.sublayers?.first)
        let paws = try XCTUnwrap(cat.sublayers?.last)
        XCTAssertFalse(figure === paws)
        XCTAssertEqual(figure.position, .zero)

        cat.setDucked(true, animated: false)
        XCTAssertEqual(figure.position, CGPoint(x: 0, y: -20))
        XCTAssertEqual(paws.position, .zero)
        XCTAssertFalse(cat.isAnimating)

        // The eyes are lower now, so a point level with them is too.
        cat.look(at: CGPoint(x: 5000, y: 20))
        XCTAssertEqual(cat.pupilOffsets[0].height, 0, accuracy: 0.05)
    }

    // MARK: - Hosting

    func testTheCompanionViewIsDecorativeAndClickThrough() {
        let view = DesktopCompanionView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), frames: CatFrameSpy())
        XCTAssertTrue(view.isHidden)
        XCTAssertNil(view.hitTest(NSPoint(x: 400, y: 10)))
        XCTAssertFalse(view.isAccessibilityElement())
        XCTAssertEqual(view.accessibilityChildren()?.count, 0)

        let content = DesktopCompanionView.Content(width: 200, base: CGPoint(x: 400, y: 0), scale: 2, coat: .ginger)
        view.show(content)
        XCTAssertFalse(view.isHidden)
        XCTAssertNil(view.hitTest(NSPoint(x: 400, y: 10)), "Also over the cat")
        XCTAssertTrue(view.cat.superlayer === view.layer)
        XCTAssertEqual(view.distanceFromHead(to: CGPoint(x: 400, y: 140)), 100, accuracy: 0.001)
        view.hide()
        XCTAssertTrue(view.isHidden)
        XCTAssertEqual(view.content, content, "Hidden, it keeps what it drew")
    }

    func testTheCompanionSitsBetweenTheRendererViewAndTheClock() {
        let renderer = NSView(), companion = DesktopCompanionView(frame: .zero, frames: nil)
        let clock = DesktopClockView(frame: .zero)
        let size = NSSize(width: 1440, height: 900)
        let content = DesktopWindowController.wallpaperContent(rendererView: renderer, size: size,
                                                               companionView: companion, clockView: clock)
        XCTAssertEqual(content.subviews.map { ObjectIdentifier($0) },
                       [ObjectIdentifier(renderer), ObjectIdentifier(companion), ObjectIdentifier(clock)])
        XCTAssertEqual(companion.frame, content.bounds)
        XCTAssertEqual(companion.autoresizingMask, [.width, .height])
        XCTAssertFalse(companion.isDescendant(of: renderer), "Outside the renderer's filtered layer")

        // Without a companion the content is as it was.
        let plain = DesktopWindowController.wallpaperContent(rendererView: NSView(), size: size, clockView: clock)
        XCTAssertEqual(plain.subviews.count, 2)
    }

    func testCompanionViewsResizeWithTheirWindow() throws {
        let companion = makeCompanion()
        let view = try XCTUnwrap(companion.coordinator.view(for: 1))
        XCTAssertEqual(view.autoresizingMask, [.width, .height])
        XCTAssertEqual(view.frame, NSRect(x: 0, y: 0, width: 1920, height: 1080))
        XCTAssertTrue(view.isHidden)
    }

    // MARK: - The pointer monitor

    func testThePointerMonitorReadsThePositionOnlyWhileWallneticIsInFront() {
        let center = NotificationCenter()
        var active = false
        var location = CGPoint(x: 10, y: 20)
        let monitor = CompanionPointerMonitor(readLocation: { location }, isActive: { active }, center: center)
        XCTAssertFalse(monitor.isRunning)
        XCTAssertEqual(monitor.location, CGPoint(x: 10, y: 20))

        monitor.start()
        monitor.start()
        XCTAssertTrue(monitor.isRunning)
        XCTAssertFalse(monitor.isPolling, "Another app is in front: movement arrives as events")

        active = true
        center.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        XCTAssertTrue(monitor.isPolling)
        var reported: [CGPoint] = []
        monitor.onMove = { reported.append($0) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        XCTAssertEqual(reported, [CGPoint(x: 10, y: 20)], "A pointer at rest is reported once")
        location = CGPoint(x: 30, y: 40)
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        XCTAssertEqual(reported, [CGPoint(x: 10, y: 20), CGPoint(x: 30, y: 40)])

        active = false
        center.post(name: NSApplication.didResignActiveNotification, object: nil)
        XCTAssertFalse(monitor.isPolling)

        active = true
        center.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        monitor.stop()
        XCTAssertFalse(monitor.isRunning)
        XCTAssertFalse(monitor.isPolling)
        center.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        XCTAssertFalse(monitor.isPolling, "Stopped, it observes nothing")
    }

    // MARK: - Helpers

    private struct Companion {
        let settings: DesktopCompanionSettings
        let pointer: CompanionPointerSpy
        let timers: CompanionTimers
        let screens: CompanionScreens
        let coordinator: DesktopCompanionCoordinator

        func isShowing(_ id: CGDirectDisplayID) -> Bool {
            coordinator.view(for: id).map { !$0.isHidden } ?? false
        }

        /// Nothing of the feature runs.
        var isIdle: Bool {
            !pointer.isRunning && !coordinator.isFollowingPointer && !coordinator.hasPendingBlink
                && timers.pendingCount == 0
        }
    }

    /// Display 1: 1920 × 1080 with the menu bar and a bottom Dock 80 points
    /// high. Display 2: a 2560 × 1440 Retina display to its right, without a
    /// Dock. Blinks come after the shortest interval.
    private func makeCompanion(enabled: Bool = true, displays: [CGDirectDisplayID] = [1, 2]) -> Companion {
        let settings = DesktopCompanionSettings(defaults: defaults)
        settings.update { $0.isEnabled = enabled }
        let pointer = CompanionPointerSpy(), timers = CompanionTimers(), screens = CompanionScreens()
        screens.geometry = [
            1: .init(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                     visibleFrame: CGRect(x: 0, y: 80, width: 1920, height: 970), scale: 1),
            2: .init(frame: CGRect(x: 1920, y: 0, width: 2560, height: 1440),
                     visibleFrame: CGRect(x: 1920, y: 0, width: 2560, height: 1410), scale: 2),
        ]
        let coordinator = DesktopCompanionCoordinator(settings: settings, pointer: pointer, schedule: timers.schedule,
                                                      geometry: { screens.geometry[$0] },
                                                      reducesMotion: { screens.reducesMotion },
                                                      random: { $0.lowerBound }, frames: CatFrameSpy())
        for id in displays {
            let size = screens.geometry[id]?.frame.size ?? NSSize(width: 800, height: 600)
            _ = coordinator.makeView(for: id, frame: NSRect(origin: .zero, size: size))
        }
        return Companion(settings: settings, pointer: pointer, timers: timers, screens: screens, coordinator: coordinator)
    }

    private func playing(_ ids: [CGDirectDisplayID]) -> [DesktopCompanionCoordinator.Display] {
        ids.map { .init(id: $0, hasPresentedFrame: true, reasons: []) }
    }
}

/// A pointer a test moves. Shared with `WalkingCatTests`.
final class CompanionPointerSpy: CompanionPointerSource {
    var onMove: ((CGPoint) -> Void)?
    var location = CGPoint.zero
    private(set) var isRunning = false
    private(set) var starts = 0
    private(set) var stops = 0

    func start() {
        guard !isRunning else { return }
        isRunning = true
        starts += 1
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        stops += 1
    }

    func move(to point: CGPoint) {
        location = point
        onMove?(point)
    }
}

/// Timers that fire only when a test says so. Shared with `WalkingCatTests`.
final class CompanionTimers {
    /// Every interval a timer was armed with, in order.
    private(set) var intervals: [TimeInterval] = []
    private var pending: [Int: (interval: TimeInterval, action: () -> Void)] = [:]
    private var nextID = 0

    var pendingCount: Int { pending.count }
    /// The intervals of the timers that are armed now, in the order they were armed.
    var pendingIntervals: [TimeInterval] { pending.sorted { $0.key < $1.key }.map(\.value.interval) }

    var schedule: DesktopCompanionCoordinator.Schedule {
        { interval, action in
            let id = self.nextID
            self.nextID += 1
            self.intervals.append(interval)
            self.pending[id] = (interval, action)
            return { self.pending[id] = nil }
        }
    }

    /// Fires the timer that was armed first.
    func fire(file: StaticString = #filePath, line: UInt = #line) {
        guard let entry = pending.min(by: { $0.key < $1.key }) else {
            return XCTFail("No timer is armed", file: file, line: line)
        }
        pending[entry.key] = nil
        entry.value.action()
    }

    /// Fires the timers armed with one of `intervals`, in the order they were armed.
    func fire(armedWith intervals: ClosedRange<TimeInterval>, file: StaticString = #filePath, line: UInt = #line) {
        let entries = pending.filter { intervals.contains($0.value.interval) }.sorted { $0.key < $1.key }
        if entries.isEmpty { XCTFail("No timer is armed with \(intervals)", file: file, line: line) }
        for entry in entries where pending[entry.key] != nil {
            pending[entry.key] = nil
            entry.value.action()
        }
    }
}

/// Display geometry and the Reduce Motion setting, which a test can change.
/// Shared with `WalkingCatTests`.
final class CompanionScreens {
    var geometry: [CGDirectDisplayID: DesktopCompanionCoordinator.Geometry] = [:]
    var reducesMotion = false
}
