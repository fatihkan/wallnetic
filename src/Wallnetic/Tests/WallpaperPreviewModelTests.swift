import XCTest
@testable import Wallnetic

/// The preview sheet's model while the sheet loads and closes (#395).
@MainActor
final class WallpaperPreviewModelTests: XCTestCase {
    /// A stage that plays nothing and counts what it is asked to do.
    private final class FakeStage: WallpaperPreviewStaging {
        let view: NSView
        private(set) var isPlaying: Bool
        var onFirstFrame: (() -> Void)?
        private(set) var playCount = 0
        private(set) var pauseCount = 0
        private(set) var stopCount = 0

        init(autoplay: Bool, view: NSView) {
            isPlaying = autoplay
            self.view = view
        }

        func layout(size: CGSize, visibleFraction: CGRect, scale: CGFloat) {}
        func setScaling(_ scaling: WallpaperScaling) {}
        func setFraming(_ framing: WallpaperFraming) {}
        func play() { playCount += 1; isPlaying = true }
        func pause() { pauseCount += 1; isPlaying = false }
        func stop() { stopCount += 1; isPlaying = false }
    }

    private var stages: [FakeStage] = []
    private var scheduled: [(delay: TimeInterval, work: () -> Void)] = []
    private var stillLoads = 0

    override func setUp() {
        super.setUp()
        stages = []
        scheduled = []
        stillLoads = 0
    }

    private func makeModel(still: NSImage? = nil, cached: NSImage? = nil) -> WallpaperPreviewModel {
        let target = WallpaperPreviewModel.Target(
            id: 1, name: "Test", size: CGSize(width: 1920, height: 1080),
            visibleFraction: CGRect(x: 0, y: 0, width: 1, height: 1), scale: 1)
        let loaded = still.map(SendableImage.init(image:))
        return WallpaperPreviewModel(
            wallpaper: Wallpaper(url: URL(fileURLWithPath: "/nonexistent/preview-model-test.mp4")),
            targets: [target], offersScaling: false, savedScaling: .fill, savedFraming: .standard,
            makeStage: { [unowned self] _, _, _, _, autoplay in
                let stage = FakeStage(autoplay: autoplay, view: NSView())
                self.stages.append(stage)
                return stage
            },
            cachedStill: { _ in cached },
            loadStill: { [unowned self] _ in
                await MainActor.run { self.stillLoads += 1 }
                return loaded
            },
            schedule: { [unowned self] delay, work in self.scheduled.append((delay, work)) })
    }

    /// Lets the model's still-loading task run.
    private func waitForStillLoad() async {
        for _ in 0..<400 where stillLoads == 0 {
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        // The loader has returned; give the model its turn on the main actor.
        try? await Task.sleep(nanoseconds: 50_000_000)
    }

    // MARK: - Closing

    func testClosingKeepsTheStageAndItsStateUntilTheSheetIsGone() throws {
        let model = makeModel()
        model.start(autoplay: true)
        let stage = try XCTUnwrap(stages.first)
        XCTAssertTrue(model.isPlaying)

        model.close()

        XCTAssertNotNil(model.stage, "The closing sheet still shows the stage")
        XCTAssertTrue(model.isPlaying, "The label and the VoiceOver value do not change while the sheet closes")
        XCTAssertEqual(stage.stopCount, 0, "The player is not stopped before the sheet is dismissed")
        XCTAssertEqual(stage.pauseCount, 0)
        XCTAssertEqual(scheduled.count, 1)
        XCTAssertEqual(scheduled.first?.delay, WallpaperPreviewModel.closeDelay)

        scheduled.first?.work()

        XCTAssertEqual(stage.stopCount, 1, "The player ends once the sheet has closed")
        XCTAssertTrue(model.isPlaying, "Nothing the view shows changes afterwards either")
    }

    func testClosingTwiceStopsThePlayerOnce() throws {
        let model = makeModel()
        model.start(autoplay: true)

        model.close()   // the button
        model.close()   // the sheet's onDisappear

        XCTAssertEqual(scheduled.count, 1)
        scheduled.forEach { $0.work() }
        XCTAssertEqual(try XCTUnwrap(stages.first).stopCount, 1)
    }

    func testTheStageStopsEvenWhenTheModelIsGoneBeforeTheDelayPasses() throws {
        var model: WallpaperPreviewModel? = makeModel()
        model?.start(autoplay: true)
        model?.close()
        model = nil

        scheduled.first?.work()

        XCTAssertEqual(try XCTUnwrap(stages.first).stopCount, 1)
    }

    func testControlsDoNothingWhileTheSheetCloses() throws {
        let model = makeModel()
        model.start(autoplay: true)
        let stage = try XCTUnwrap(stages.first)
        model.close()

        model.togglePlayback()
        model.suspend()
        model.resume()

        XCTAssertEqual(stage.pauseCount, 0)
        XCTAssertEqual(stage.playCount, 0)
        XCTAssertTrue(model.isPlaying)
    }

    func testAClosedModelStartsNoNewStage() {
        let model = makeModel()
        model.close()

        model.start(autoplay: true)

        XCTAssertTrue(stages.isEmpty)
        XCTAssertNil(model.stage)
        XCTAssertTrue(scheduled.isEmpty, "Nothing to stop")
    }

    // MARK: - Loading

    func testTheStillShowsUntilTheFirstFrame() async throws {
        let image = NSImage(size: NSSize(width: 32, height: 18))
        let model = makeModel(still: image)
        model.start(autoplay: true)
        XCTAssertFalse(model.hasFirstFrame)

        await waitForStillLoad()
        XCTAssertTrue(model.still === image)

        try XCTUnwrap(stages.first).onFirstFrame?()
        XCTAssertTrue(model.hasFirstFrame)
    }

    func testAThumbnailInMemoryIsTheStillFromTheStart() async {
        let image = NSImage(size: NSSize(width: 32, height: 18))
        let model = makeModel(still: NSImage(size: NSSize(width: 64, height: 36)), cached: image)
        XCTAssertTrue(model.still === image, "The sheet's first frame already has the still")

        model.start(autoplay: true)
        try? await Task.sleep(nanoseconds: 100_000_000)

        XCTAssertEqual(stillLoads, 0, "Nothing is loaded when a thumbnail is in memory")
        XCTAssertTrue(model.still === image)
    }

    func testAStillThatArrivesAfterTheFirstFrameIsNotShown() async throws {
        let model = makeModel(still: NSImage(size: NSSize(width: 32, height: 18)))
        model.start(autoplay: true)
        // The first frame arrives before the loading task has had a turn.
        try XCTUnwrap(stages.first).onFirstFrame?()

        await waitForStillLoad()

        XCTAssertEqual(stillLoads, 1)
        XCTAssertNil(model.still)
    }

    func testAPausedStartStillReportsItsFirstFrame() throws {
        // Reduce Motion: the stage shows the first frame and waits for Play.
        let model = makeModel()
        model.start(autoplay: false)
        XCTAssertFalse(model.isPlaying)

        try XCTUnwrap(stages.first).onFirstFrame?()

        XCTAssertTrue(model.hasFirstFrame)
        XCTAssertFalse(model.isPlaying)
    }
}
