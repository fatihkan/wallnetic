import XCTest
@testable import Wallnetic

/// The geometry of a wallpaper's zoom and position (#419).
final class WallpaperFramingTests: XCTestCase {
    private let videos: [CGSize] = [
        CGSize(width: 1080, height: 1920),   // portrait
        CGSize(width: 1080, height: 1080),   // square
        CGSize(width: 1920, height: 1080),   // 16:9
        CGSize(width: 2560, height: 1080),   // 21:9
    ]
    private let views: [CGSize] = [
        CGSize(width: 2560, height: 1600),   // 16:10
        CGSize(width: 3440, height: 1440),   // ultrawide
    ]
    private let framings: [WallpaperFraming] = [1, 1.37, 2, 3].flatMap { zoom in
        [0, 0.2, 0.5, 0.81, 1].flatMap { x in
            [0, 0.35, 0.5, 1].map { y in WallpaperFraming(zoom: zoom, anchorX: x, anchorY: y) }
        }
    }

    private func forEachCase(_ body: (CGSize, CGSize, WallpaperFraming, String) -> Void) {
        for video in videos {
            for view in views {
                for framing in framings { body(video, view, framing, "\(video) on \(view), \(framing)") }
            }
        }
    }

    func testTheStandardFramingIsExactlyTheCentredCrop() {
        // The formula Fill has used since before framings, written out here.
        for video in videos {
            for view in views {
                let videoAspect = video.width / video.height, viewAspect = view.width / view.height
                let expected: CGRect
                if videoAspect > viewAspect {
                    let visible = viewAspect / videoAspect
                    expected = CGRect(x: (1 - visible) / 2, y: 0, width: visible, height: 1)
                } else {
                    let visible = videoAspect / viewAspect
                    expected = CGRect(x: 0, y: (1 - visible) / 2, width: 1, height: visible)
                }
                XCTAssertEqual(WallpaperAspectFill.textureRect(videoSize: video, viewSize: view), expected)
                XCTAssertEqual(WallpaperAspectFill.textureRect(videoSize: video, viewSize: view,
                                                               framing: WallpaperFraming()), expected)
            }
        }
    }

    func testThePictureAlwaysCoversTheViewWithoutStretching() {
        forEachCase { video, view, framing, name in
            let rect = WallpaperAspectFill.textureRect(videoSize: video, viewSize: view, framing: framing)
            XCTAssertGreaterThanOrEqual(rect.minX, 0, name)
            XCTAssertGreaterThanOrEqual(rect.minY, 0, name)
            XCTAssertLessThanOrEqual(rect.maxX, 1 + 1e-12, name)
            XCTAssertLessThanOrEqual(rect.maxY, 1 + 1e-12, name)
            XCTAssertEqual((rect.width * video.width) / (rect.height * video.height),
                           view.width / view.height, accuracy: 1e-9, name)
            let centred = WallpaperAspectFill.textureRect(videoSize: video, viewSize: view)
            XCTAssertEqual(rect.width, centred.width / framing.zoom, accuracy: 1e-12, name)
        }
    }

    func testTheAnchorIsCentredUnlessThePicturesEdgeIsInTheWay() {
        forEachCase { video, view, framing, name in
            let rect = WallpaperAspectFill.textureRect(videoSize: video, viewSize: view, framing: framing)
            func check(_ middle: CGFloat, _ length: CGFloat, _ anchor: Double) {
                let reachable = min(max(anchor, length / 2), 1 - length / 2)
                XCTAssertEqual(middle, reachable, accuracy: 1e-12, name)
            }
            check(rect.midX, rect.width, framing.anchorX)
            check(rect.midY, rect.height, framing.anchorY)
        }
    }

    func testAnAnchorYOfZeroShowsTheTop() {
        let rect = WallpaperAspectFill.textureRect(videoSize: videos[0], viewSize: views[0],
                                                   framing: WallpaperFraming(anchorY: 0))
        XCTAssertEqual(rect.minY, 0)
        XCTAssertEqual(rect.width, 1)
    }

    /// What the AVPlayer layer's frame leaves inside the clipped view is the
    /// rectangle the Metal renderer samples, and the layer has the video's
    /// shape, so its gravity crops nothing more.
    func testBothEnginesShowTheSamePart() {
        forEachCase { video, view, framing, name in
            let bounds = CGRect(origin: .zero, size: CGSize(width: view.width / 2, height: view.height / 2))
            let metal = WallpaperFrameCrop(videoSize: video, viewSize: view, framing: framing).textureRect
            let layer = WallpaperAspectFill.layerFrame(
                showing: WallpaperAspectFill.textureRect(videoSize: video, viewSize: bounds.size, framing: framing),
                in: bounds)
            XCTAssertEqual(layer.width / layer.height, video.width / video.height, accuracy: 1e-9, name)
            XCTAssertEqual((bounds.minX - layer.minX) / layer.width, metal.minX, accuracy: 1e-9, name)
            // The layer's y axis points up, the texture's down.
            XCTAssertEqual((layer.maxY - bounds.maxY) / layer.height, metal.minY, accuracy: 1e-9, name)
            XCTAssertEqual(bounds.width / layer.width, metal.width, accuracy: 1e-9, name)
            XCTAssertEqual(bounds.height / layer.height, metal.height, accuracy: 1e-9, name)
            XCTAssertTrue(layer.insetBy(dx: -1e-6, dy: -1e-6).contains(bounds), name)
        }
    }

    func testAnUnknownSizeKeepsTheWholeTexture() {
        let framing = WallpaperFraming(zoom: 2, anchorX: 0, anchorY: 0)
        let whole = CGRect(x: 0, y: 0, width: 1, height: 1)
        XCTAssertEqual(WallpaperAspectFill.textureRect(videoSize: .zero, viewSize: views[0], framing: framing), whole)
        XCTAssertEqual(WallpaperAspectFill.textureRect(videoSize: videos[0], viewSize: .zero, framing: framing), whole)
    }

    func testFitIgnoresTheFraming() {
        for video in videos {
            let framing = WallpaperFraming(zoom: 2, anchorX: 0.1, anchorY: 0.1)
            let fit = WallpaperFrameCrop(videoSize: video, viewSize: views[0], scaling: .fitBlurred, framing: framing)
            XCTAssertEqual(fit.textureRect, WallpaperAspectFill.textureRect(videoSize: video, viewSize: views[0]))
        }
    }

    func testAFramingChangeRebuildsTheQuad() throws {
        let plain = WallpaperFrameCrop(videoSize: videos[2], viewSize: views[0])
        let framing = WallpaperFraming(zoom: 2)
        let framed = try XCTUnwrap(WallpaperFrameCrop.rebuild(plain, forFrameOf: videos[2], viewSize: views[0],
                                                              framing: framing))
        XCTAssertEqual(framed.framing, framing)
        XCTAssertNil(WallpaperFrameCrop.rebuild(framed, forFrameOf: videos[2], viewSize: views[0], framing: framing))
    }

    func testValuesAreClampedAndNeverNonFinite() {
        XCTAssertEqual(WallpaperFraming(zoom: 9, anchorX: -4, anchorY: 7),
                       WallpaperFraming(zoom: 3, anchorX: 0, anchorY: 1))
        XCTAssertEqual(WallpaperFraming(zoom: 0).zoom, 1)
        for bad in [Double.nan, .infinity, -.infinity] {
            XCTAssertEqual(WallpaperFraming(zoom: bad, anchorX: bad, anchorY: bad), .standard)
        }
    }

    func testDecodingAcceptsAnythingAndRoundTrips() throws {
        func decode(_ json: String) throws -> WallpaperFraming {
            try JSONDecoder().decode(WallpaperFraming.self, from: Data(json.utf8))
        }
        let framing = WallpaperFraming(zoom: 1.7, anchorX: 0.123, anchorY: 0.9)
        XCTAssertEqual(try JSONDecoder().decode(WallpaperFraming.self, from: JSONEncoder().encode(framing)), framing)
        XCTAssertEqual(try decode(#"{"zoom":50,"anchorX":-1,"anchorY":2}"#),
                       WallpaperFraming(zoom: 3, anchorX: 0, anchorY: 1))
        XCTAssertEqual(try decode(#"{"zoom":"big","anchorX":0.25}"#), WallpaperFraming(anchorX: 0.25))
        XCTAssertEqual(try decode("{}"), .standard)
        XCTAssertEqual(try decode("[1,2]"), .standard)
    }
}
