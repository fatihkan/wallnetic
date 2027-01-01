import AppKit
import XCTest
@testable import Wallnetic

/// Framing edits through the real controller, with spy renderers on every
/// connected display (#419).
final class WallpaperFramingControllerTests: XCTestCase {
    private var suite: String!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        suite = "WallpaperFramingControllerTests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    /// The saved framing comes before the load. A later edit reaches the
    /// renderer as one framing call: no load, no play and no pause, whether
    /// playback is requested or paused by hand.
    func testASavedFramingLoadsAndAnEditNeitherReloadsNorResumes() throws {
        let store = WallpaperFramingStore(defaults: defaults)
        let url = URL(fileURLWithPath: "/tmp/framing-controller.mp4")
        let saved = WallpaperFraming(zoom: 2), edited = WallpaperFraming(zoom: 3, anchorX: 0.1, anchorY: 0.9)
        store.setFraming(saved, for: url)
        var spies: [FramingRendererSpy] = []
        let controller = DesktopWindowController(framingStore: store) { _ in
            let spy = FramingRendererSpy()
            spies.append(spy)
            return spy
        }
        defer { controller.cleanup() }
        guard !spies.isEmpty else { throw XCTSkip("No display is connected") }

        controller.setWallpaper(url: url)
        for spy in spies {
            XCTAssertEqual(Array(spy.calls.filter { $0 != .other }.prefix(2)), [.prepare(saved), .load])
            spy.playbackMonitor.framePresented()
        }

        controller.play()
        spies.forEach { $0.calls = [] }
        store.setFraming(edited, for: url)
        XCTAssertEqual(spies.map(\.calls), spies.map { _ in [.apply(edited)] })

        controller.pause(manual: true)
        spies.forEach { $0.calls = [] }
        store.setFraming(.standard, for: url)
        XCTAssertEqual(spies.map(\.calls), spies.map { _ in [.apply(.standard)] })
        XCTAssertFalse(controller.isCurrentlyPlaying, "An edit must not resume a pause")
    }
}

private final class FramingRendererSpy: WallpaperRenderer {
    enum Call: Equatable { case prepare(WallpaperFraming), apply(WallpaperFraming), load, other }

    let playbackMonitor = RendererPlaybackMonitor()
    let rendererView = NSView()
    let filterLayer: CALayer? = nil
    let hasPresentedFrame = true
    var onBecameReady: (() -> Void)?
    let currentPlaybackTime: TimeInterval? = nil
    let currentPlaybackRate: Float = 0
    var calls: [Call] = []

    func prepareFraming(_ framing: WallpaperFraming) { calls.append(.prepare(framing)) }
    func applyFraming(_ framing: WallpaperFraming) { calls.append(.apply(framing)) }
    func loadVideo(url: URL, trim: PlaybackTrim?) { calls.append(.load) }
    func applyTrim(_ trim: PlaybackTrim?) { calls.append(.other) }
    func play() { calls.append(.other) }
    func pause() { calls.append(.other) }
    func stop() { calls.append(.other) }
    func applyPerformanceMode(_ mode: PerformanceManager.PerformanceMode) { calls.append(.other) }
    func recoverPlayback() { calls.append(.other) }
    func maintainPlayback() { calls.append(.other) }
}
