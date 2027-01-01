import XCTest
@testable import Wallnetic

/// The framing sheet's draft: zoom, position, gestures and saving (#419).
@MainActor
final class WallpaperFramingModelTests: XCTestCase {
    private final class FakeStage: WallpaperPreviewStaging {
        let view: NSView
        let isPlaying = true
        var onFirstFrame: (() -> Void)?
        private(set) var framings: [WallpaperFraming]

        init(framing: WallpaperFraming, view: NSView) {
            framings = [framing]
            self.view = view
        }

        func layout(size: CGSize, visibleFraction: CGRect, scale: CGFloat) {}
        func setScaling(_ scaling: WallpaperScaling) {}
        func setFraming(_ framing: WallpaperFraming) { framings.append(framing) }
        func play() {}
        func pause() {}
        func stop() {}
    }

    private var suite: String!
    private var store: WallpaperFramingStore!
    private var video: URL!
    private var stage: FakeStage?
    private var inLibrary = true
    /// A 21:9 video on a 16:9 display: three quarters of its width show.
    private let wide = CGSize(width: 2100, height: 900)
    private let display = CGSize(width: 1575, height: 900)
    private let stageSize = CGSize(width: 700, height: 400)

    override func setUp() async throws {
        suite = "WallpaperFramingModelTests.\(UUID().uuidString)"
        store = WallpaperFramingStore(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        video = FileManager.default.temporaryDirectory.appendingPathComponent("framing-model-\(UUID().uuidString).mp4")
        try Data("video".utf8).write(to: video)
        stage = nil
        inLibrary = true
    }

    override func tearDown() async throws {
        UserDefaults().removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: video)
    }

    private func target(_ id: CGDirectDisplayID, _ size: CGSize) -> WallpaperStageModel.Target {
        .init(id: id, name: "Display \(id)", size: size,
              visibleFraction: CGRect(x: 0, y: 0, width: 1, height: 1), scale: 1)
    }

    private func makeModel(videoSize: CGSize? = nil, targets: [WallpaperStageModel.Target]? = nil,
                           shownOn shown: Set<CGDirectDisplayID> = []) -> WallpaperFramingModel {
        let size = videoSize ?? wide
        return WallpaperFramingModel(
            wallpaper: Wallpaper(url: video), targets: targets ?? [target(900_001, display)], usesMetal: false,
            store: store, shownOn: shown, isInLibrary: { [unowned self] _ in self.inLibrary },
            loadVideoSize: { _ in size },
            makeStage: { [unowned self] _, _, framing, _, _ in
                let stage = FakeStage(framing: framing, view: NSView())
                self.stage = stage
                return stage
            },
            cachedStill: { _ in nil }, loadStill: { _ in nil }, schedule: { _, _ in })
    }

    private func openModel(videoSize: CGSize? = nil,
                           targets: [WallpaperStageModel.Target]? = nil) async -> WallpaperFramingModel {
        let model = makeModel(videoSize: videoSize, targets: targets)
        model.start(autoplay: true)
        await model.load()
        XCTAssertEqual(model.state, .ready)
        return model
    }

    /// The part of the picture the draft shows on `display`.
    private func shown(_ model: WallpaperFramingModel, videoSize: CGSize? = nil) -> CGRect {
        WallpaperAspectFill.textureRect(videoSize: videoSize ?? wide, viewSize: display, framing: model.draft)
    }

    // MARK: - Draft, save, cancel, reset

    func testOnlySavingStoresTheDraft() async throws {
        let model = await openModel()
        model.setZoom(2)
        model.setPosition(0, .horizontal)
        XCTAssertEqual(stage?.framings.last, model.draft, "The stage shows the draft")
        XCTAssertEqual(store.framing(for: video), .standard, "The desktop follows the store, which has not changed")

        XCTAssertTrue(model.save())
        XCTAssertEqual(store.framing(for: video), model.draft)

        let reopened = await openModel()
        XCTAssertEqual(reopened.draft, model.draft)
        XCTAssertEqual(stage?.framings, [model.draft], "The stage opens with the saved framing")
    }

    func testClosingWithoutSavingKeepsTheSavedFraming() async {
        let saved = WallpaperFraming(zoom: 1.5, anchorX: 0.4)
        store.setFraming(saved, for: video)
        let model = await openModel()
        model.setZoom(3)
        let draft = model.draft
        model.close()
        model.setZoom(1)
        model.reset()
        XCTAssertEqual(model.draft, draft, "The picture stays while the sheet fades out")
        XCTAssertEqual(store.framing(for: video), saved)
    }

    func testResetIsADraftTooAndSavingItForgetsTheFraming() async {
        let saved = WallpaperFraming(zoom: 2, anchorX: 0.3, anchorY: 0.7)
        store.setFraming(saved, for: video)
        let model = await openModel()
        XCTAssertTrue(model.canReset)
        model.reset()
        XCTAssertEqual(model.draft, .standard)
        XCTAssertFalse(model.canReset)
        XCTAssertEqual(store.framing(for: video), saved)
        XCTAssertTrue(model.save())
        XCTAssertTrue(store.framings.isEmpty)
    }

    func testSavingWithoutAChangeKeepsAnAnchorBeyondTheEdge() async {
        // 0 cannot be centred on this display, but it says "the left edge"
        // on every display. Opening and saving must not pull it in.
        let saved = WallpaperFraming(zoom: 1.5, anchorX: 0, anchorY: 1)
        store.setFraming(saved, for: video)
        let model = await openModel()
        XCTAssertEqual(model.position(.horizontal), 0)
        XCTAssertEqual(model.position(.vertical), 1)
        // What a slider does when it only reports the value it was given.
        model.setPosition(model.position(.horizontal), .horizontal)
        model.setPosition(model.position(.vertical), .vertical)
        model.setZoom(model.draft.zoom)
        XCTAssertTrue(model.save())
        XCTAssertEqual(store.framing(for: video), saved)

        model.setPosition(0.5, .horizontal)
        XCTAssertEqual(model.draft.anchorY, 1, "Moving one axis leaves the other alone")
    }

    func testARemovedOrReplacedVideoStoresNothing() async throws {
        let model = await openModel()
        model.setZoom(2)

        inLibrary = false
        XCTAssertFalse(model.save())
        XCTAssertEqual(model.error, "This video is no longer in the Library, so nothing was saved.")

        inLibrary = true
        try Data("another, longer video".utf8).write(to: video)
        XCTAssertFalse(model.save())
        XCTAssertEqual(model.error, "This video's file changed while the editor was open, so nothing was saved.")

        try FileManager.default.removeItem(at: video)
        XCTAssertFalse(model.save())
        XCTAssertEqual(model.error, "This video is no longer in the Library, so nothing was saved.")
        XCTAssertTrue(store.framings.isEmpty)

        model.setZoom(2.5)
        XCTAssertNil(model.error, "An edit clears the message")
    }

    func testAMissingVideoFailsAndPlaysNothing() async throws {
        try FileManager.default.removeItem(at: video)
        let model = makeModel()
        model.start(autoplay: true)
        await model.load()
        XCTAssertEqual(model.state, .failed("The video file is missing or cannot be read."))
        XCTAssertNil(stage)
        model.setZoom(2)
        XCTAssertEqual(model.draft, .standard)
        XCTAssertFalse(model.save())
    }

    // MARK: - Position

    func testThePositionSlidersCoverExactlyTheReachableRange() async {
        let model = await openModel()
        model.setZoom(2)
        for (position, edge) in [(0.0, 0.0), (1.0, 1.0)] {
            model.setPosition(position, .horizontal)
            model.setPosition(position, .vertical)
            let rect = shown(model)
            XCTAssertEqual(position == 0 ? rect.minX : rect.maxX, edge, accuracy: 1e-9)
            XCTAssertEqual(position == 0 ? rect.minY : rect.maxY, edge, accuracy: 1e-9)
        }
        // No dead zone: a small step from the edge moves the picture.
        model.setPosition(0.99, .horizontal)
        XCTAssertLessThan(shown(model).maxX, 0.9999)
        for position in [0.1, 0.5, 0.73] {
            model.setPosition(position, .vertical)
            XCTAssertEqual(model.position(.vertical), position, accuracy: 1e-9)
        }
    }

    func testAnAxisWithoutRoomCannotMove() async {
        let model = await openModel()
        XCTAssertTrue(model.canMove(.horizontal))
        XCTAssertFalse(model.canMove(.vertical), "At 1x the whole height shows")
        XCTAssertEqual(model.position(.vertical), 0.5)
        model.setPosition(0, .vertical)
        model.drag(to: CGSize(width: 0, height: 80), stageSize: stageSize)
        XCTAssertEqual(model.draft, .standard)
        model.setZoom(1.2)
        XCTAssertTrue(model.canMove(.vertical))
    }

    func testTheReachableRangeFollowsTheChosenDisplay() async {
        let tall = target(900_002, CGSize(width: 900, height: 1600))
        let model = await openModel(videoSize: CGSize(width: 900, height: 900),
                                    targets: [target(900_001, display), tall])
        XCTAssertTrue(model.canMove(.vertical))
        XCTAssertFalse(model.canMove(.horizontal))
        model.targetID = tall.id
        XCTAssertFalse(model.canMove(.vertical))
        XCTAssertTrue(model.canMove(.horizontal))
        XCTAssertEqual(model.draft, .standard, "Looking at another display changes nothing")
    }

    // MARK: - Gestures

    func testADragMovesThePictureWithThePointer() async {
        let model = await openModel()
        model.setZoom(2)
        let before = shown(model)
        // A point of the picture stays under the pointer.
        func place(_ rect: CGRect, _ point: CGPoint) -> CGPoint {
            CGPoint(x: (point.x - rect.minX) / rect.width * stageSize.width,
                    y: (point.y - rect.minY) / rect.height * stageSize.height)
        }
        let point = CGPoint(x: 0.5, y: 0.5)
        model.drag(to: CGSize(width: 10, height: 5), stageSize: stageSize)
        model.drag(to: CGSize(width: 40, height: 30), stageSize: stageSize)
        let after = shown(model)
        XCTAssertEqual(place(after, point).x - place(before, point).x, 40, accuracy: 1e-6)
        XCTAssertEqual(place(after, point).y - place(before, point).y, 30, accuracy: 1e-6)
        XCTAssertLessThan(after.minY, before.minY, "Pulling down shows more of the top")
        XCTAssertLessThan(model.position(.vertical), 0.5)

        model.endDrag()
        model.drag(to: CGSize(width: -40, height: -30), stageSize: stageSize)
        XCTAssertEqual(shown(model).minX, before.minX, accuracy: 1e-9, "A new drag starts from zero")
        XCTAssertEqual(shown(model).minY, before.minY, accuracy: 1e-9)
    }

    func testPullingPastAnEdgeIsNotRemembered() async {
        let model = await openModel()
        model.setZoom(2)
        model.drag(to: CGSize(width: 5000, height: 0), stageSize: stageSize)
        XCTAssertEqual(shown(model).minX, 0, accuracy: 1e-9)
        model.drag(to: CGSize(width: 4990, height: 0), stageSize: stageSize)
        XCTAssertEqual(shown(model).minX, 10 / stageSize.width * shown(model).width, accuracy: 1e-9,
                       "The way back moves at once")
    }

    func testADragStartsFromWhatIsOnScreen() async {
        store.setFraming(WallpaperFraming(zoom: 2, anchorX: 0), for: video)
        let model = await openModel()
        model.drag(to: CGSize(width: -7, height: 0), stageSize: stageSize)
        XCTAssertEqual(shown(model).minX, 7 / stageSize.width * shown(model).width, accuracy: 1e-9,
                       "An anchor beyond the edge is no dead zone")
    }

    func testAPinchZoomsWithinTheLimits() async {
        let model = await openModel()
        model.pinch(to: 1.5)
        model.pinch(to: 2)
        XCTAssertEqual(model.draft.zoom, 2, accuracy: 1e-9)
        model.endPinch()
        model.pinch(to: 4)
        XCTAssertEqual(model.draft.zoom, 3)
        model.pinch(to: 2)
        XCTAssertEqual(model.draft.zoom, 1.5, accuracy: 1e-9, "The way back zooms at once")
        for bad in [0, -1, Double.nan, .infinity] { model.pinch(to: bad) }
        XCTAssertEqual(model.draft.zoom, 1.5, accuracy: 1e-9)
    }

    // MARK: - Display and availability

    func testTheSheetOpensOnADisplayThatShowsTheWallpaper() {
        // No such display is connected, so none of them is the main one.
        let targets = [target(900_001, display), target(900_002, display), target(900_003, display)]
        XCTAssertEqual(makeModel(targets: targets, shownOn: [900_002, 900_003]).targetID, 900_002)
        XCTAssertEqual(makeModel(targets: targets).targetID, 900_001)
    }

    func testFramingNeedsFillOnlyWithMetal() {
        XCTAssertTrue(WallpaperFramingModel.isAvailable(scaling: .fill, usesMetal: true))
        XCTAssertFalse(WallpaperFramingModel.isAvailable(scaling: .fitBlurred, usesMetal: true))
        XCTAssertTrue(WallpaperFramingModel.isAvailable(scaling: .fitBlurred, usesMetal: false))
    }
}
