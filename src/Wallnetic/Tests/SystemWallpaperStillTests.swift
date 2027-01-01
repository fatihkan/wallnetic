import XCTest
import AppKit
import AVFoundation
@testable import Wallnetic

/// The system wallpaper still of a framed wallpaper (#419). Nothing here sets
/// a desktop picture.
@MainActor
final class SystemWallpaperStillTests: XCTestCase {
    private let ocean = URL(fileURLWithPath: "/Users/test/Movies/ocean.mp4")
    private let framing = WallpaperFraming(zoom: 1.5, anchorX: 0.3, anchorY: 0.6)
    private let laptop = CGSize(width: 2560, height: 1600)
    private let ultrawide = CGSize(width: 3440, height: 1440)

    private func still(_ framing: WallpaperFraming, scaling: WallpaperScaling = .fill, usesMetal: Bool = true,
                       on display: CGSize, video: URL? = nil) -> SystemWallpaperStill {
        SystemWallpaperStill(video: video ?? ocean, trim: nil, framing: framing, scaling: scaling,
                             usesMetal: usesMetal, displaySize: display)
    }

    // MARK: - File names

    /// The name stills had before framing existed. Changing it would extract
    /// every still again.
    func testStillWithoutAFramingKeepsItsName() {
        for display in [laptop, ultrawide, .zero] {
            XCTAssertEqual(still(.standard, on: display).fileName, "frame-58031d1032d97ff9.jpg")
        }
    }

    func testNameFollowsFramingAndDisplay() {
        let others = [
            WallpaperFraming(zoom: 1.6, anchorX: 0.3, anchorY: 0.6),
            WallpaperFraming(zoom: 1.5, anchorX: 0.31, anchorY: 0.6),
            WallpaperFraming(zoom: 1.5, anchorX: 0.3, anchorY: 0.61),
            WallpaperFraming(zoom: 1.5, anchorX: 0.6, anchorY: 0.3),
            .standard
        ].map { still($0, on: laptop).fileName } + [still(framing, on: ultrawide).fileName]
        let name = still(framing, on: laptop).fileName
        XCTAssertEqual(Set(others + [name]).count, 7)
        XCTAssertEqual(still(framing, on: laptop).fileName, name)
        // Settings > Storage recognizes stills by this pattern.
        XCTAssertNotNil(name.range(of: "^frame-[a-f0-9]{16}\\.jpg$", options: .regularExpression))
    }

    func testFitIgnoresTheFramingOnlyWithMetal() {
        let plain = still(.standard, on: laptop)
        XCTAssertEqual(still(framing, scaling: .fitBlurred, usesMetal: true, on: laptop), plain)
        XCTAssertEqual(still(framing, scaling: .fitBlurred, usesMetal: false, on: laptop), still(framing, on: laptop))
        XCTAssertNotEqual(still(framing, usesMetal: false, on: laptop), plain)
    }

    // MARK: - Displays

    func testDisplaysShareAStillOnlyWhenItFitsThem() {
        let displays = [laptop, ultrawide, laptop]
        let plain = SystemWallpaperStill.group(displays) { self.still(.standard, on: $0) }
        XCTAssertEqual(plain.map(\.displays), [displays], "Without a framing one still serves every display")

        let framed = SystemWallpaperStill.group(displays) { self.still(self.framing, on: $0) }
        XCTAssertEqual(framed.map(\.displays), [[laptop, laptop], [ultrawide]])
        XCTAssertEqual(framed.map(\.still.displaySize), [laptop, ultrawide])
    }

    // MARK: - Requests

    func testLastEditWinsWhateverFinishesLast() {
        let old = URL(fileURLWithPath: "/tmp/old.jpg"), new = URL(fileURLWithPath: "/tmp/new.jpg")
        var requests = SystemWallpaperStillRequests()
        requests.request(old, for: [1, 2])
        XCTAssertTrue(requests.beginExtraction(of: old, for: [1, 2]))
        requests.request(new, for: [1])
        XCTAssertTrue(requests.beginExtraction(of: new, for: [1]))
        XCTAssertEqual(requests.finishExtraction(of: new), [1])
        XCTAssertEqual(requests.finishExtraction(of: old), [2], "Display 1 was edited since")
    }

    func testEditingBackJoinsTheExtractionUnderWay() {
        let first = URL(fileURLWithPath: "/tmp/first.jpg"), second = URL(fileURLWithPath: "/tmp/second.jpg")
        var requests = SystemWallpaperStillRequests()
        for (frame, isNew) in [(first, true), (second, true), (first, false)] {
            requests.request(frame, for: [1])
            XCTAssertEqual(requests.beginExtraction(of: frame, for: [1]), isNew)
        }
        XCTAssertEqual(requests.finishExtraction(of: first), [1])
        XCTAssertEqual(requests.finishExtraction(of: second), [])
        XCTAssertTrue(requests.beginExtraction(of: first, for: [1]), "A finished extraction is forgotten")
        requests.forgetRequests()
        XCTAssertEqual(requests.finishExtraction(of: first), [], "Sync was turned off meanwhile")
    }

    func testChangedPathsListsAddedEditedAndRemoved() {
        XCTAssertEqual(SystemWallpaperSync.changedPaths(from: ["same": 1, "edited": 1, "removed": 1],
                                                        to: ["same": 1, "edited": 2, "added": 1]),
                       ["edited", "removed", "added"])
    }

    // MARK: - Pixels

    /// The video has red and green on top, blue and white below.
    func testFramedStillShowsTheChosenCorner() async throws {
        let video = try await quadrantVideo()
        let corners: [(x: Double, y: Double, colour: Quadrant)] = [
            (0, 0, .red), (1, 0, .green), (0, 1, .blue), (1, 1, .white)
        ]
        // Wider and narrower than the video, so each axis is cropped by Fill.
        for display in [CGSize(width: 240, height: 100), CGSize(width: 100, height: 160)] {
            for corner in corners {
                let framing = WallpaperFraming(zoom: 3, anchorX: corner.x, anchorY: corner.y)
                let image = try await extract(still(framing, on: display, video: video))
                for (x, y) in [(0.1, 0.1), (0.9, 0.1), (0.1, 0.9), (0.9, 0.9)] {
                    XCTAssertEqual(Quadrant(image, x, y), corner.colour, "\(corner) on \(display) at \(x), \(y)")
                }
            }
        }
    }

    /// Without zoom only the axis Fill crops can move.
    func testUnzoomedFramingMovesTheCroppedAxis() async throws {
        let video = try await quadrantVideo()
        let narrow = try await extract(still(WallpaperFraming(anchorX: 1), on: CGSize(width: 80, height: 180), video: video))
        XCTAssertEqual(Quadrant(narrow, 0.1, 0.1), .green)
        XCTAssertEqual(Quadrant(narrow, 0.1, 0.9), .white)
        let wide = try await extract(still(WallpaperFraming(anchorY: 1), on: CGSize(width: 320, height: 80), video: video))
        XCTAssertEqual(Quadrant(wide, 0.1, 0.1), .blue)
        XCTAssertEqual(Quadrant(wide, 0.9, 0.1), .white)
    }

    func testStillWithoutAFramingIsTheWholePicture() async throws {
        let image = try await extract(still(.standard, on: CGSize(width: 100, height: 160), video: try await quadrantVideo()))
        XCTAssertEqual(image.pixelsWide, 320)
        XCTAssertEqual(image.pixelsHigh, 180)
        XCTAssertEqual(Quadrant(image, 0.1, 0.1), .red)
        XCTAssertEqual(Quadrant(image, 0.9, 0.1), .green)
        XCTAssertEqual(Quadrant(image, 0.1, 0.9), .blue)
        XCTAssertEqual(Quadrant(image, 0.9, 0.9), .white)
    }

    /// The crop has the display's own pixels, or all the video has to give.
    func testFramedStillIsAsSharpAsTheDisplayOrTheVideo() async throws {
        let video = try await quadrantVideo()
        let small = CGSize(width: 80, height: 50), large = CGSize(width: 1600, height: 1000)
        let sharp = try await extract(still(WallpaperFraming(zoom: 2), on: small, video: video))
        XCTAssertEqual(Double(sharp.pixelsWide), 80, accuracy: 1)
        XCTAssertEqual(Double(sharp.pixelsHigh), 50, accuracy: 1)
        // Half of the 288x180 that Fill shows of a 320x180 video at 16:10.
        let limited = try await extract(still(WallpaperFraming(zoom: 2), on: large, video: video))
        XCTAssertEqual(limited.pixelsWide, 144)
        XCTAssertEqual(limited.pixelsHigh, 90)
    }

    func testCropStaysInsideThePicture() {
        let images = [CGSize(width: 1, height: 1), CGSize(width: 101, height: 57), CGSize(width: 1080, height: 1920)]
        for image in images {
            for display in [laptop, ultrawide, CGSize(width: 1440, height: 2560)] {
                for anchor in [0, 0.33, 1] {
                    let still = still(WallpaperFraming(zoom: 2.7, anchorX: anchor, anchorY: 1 - anchor), on: display)
                    let crop = still.cropRect(imageSize: image)
                    XCTAssertTrue(CGRect(origin: .zero, size: image).contains(crop), "\(crop) in \(image)")
                    XCTAssertGreaterThanOrEqual(min(crop.width, crop.height), 1)
                    XCTAssertEqual(crop, crop.integral)
                }
            }
        }
    }

    // MARK: - Fixtures

    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("still-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try FileManager.default.removeItem(at: directory)
    }

    private func extract(_ still: SystemWallpaperStill) async throws -> NSBitmapImageRep {
        let file = directory.appendingPathComponent("\(UUID().uuidString).jpg")
        let written = await SystemWallpaperSync.extractFrame(still, maxSize: CGSize(width: 1920, height: 1080), to: file)
        XCTAssertTrue(written)
        return try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: file)))
    }

    /// 320x180, one second.
    private func quadrantVideo() async throws -> URL {
        let width = 320, height = 180
        let url = directory.appendingPathComponent("\(UUID().uuidString).mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        var created: CVPixelBuffer?
        CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, nil, &created)
        let buffer = try XCTUnwrap(created)
        CVPixelBufferLockBaseAddress(buffer, [])
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer)).assumingMemoryBound(to: UInt8.self)
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        for y in 0..<height {
            for x in 0..<width {
                let colour = Quadrant.at(right: x >= width / 2, bottom: y >= height / 2)
                for (channel, value) in colour.bgra.enumerated() { base[y * rowBytes + x * 4 + channel] = value }
            }
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        for frame in 0..<10 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 1_000_000) }
            XCTAssertTrue(adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(frame), timescale: 10)))
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: 1, timescale: 1))
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed)
        return url
    }
}

private enum Quadrant: Equatable {
    case red, green, blue, white, other

    static func at(right: Bool, bottom: Bool) -> Quadrant {
        bottom ? (right ? .white : .blue) : (right ? .green : .red)
    }

    var bgra: [UInt8] {
        switch self {
        case .red: return [0, 0, 255, 255]
        case .green: return [0, 255, 0, 255]
        case .blue: return [255, 0, 0, 255]
        case .white: return [255, 255, 255, 255]
        case .other: return [0, 0, 0, 255]
        }
    }

    /// The colour at a share of the image from its top-left corner.
    init(_ image: NSBitmapImageRep, _ x: Double, _ y: Double) {
        let colour = image.colorAt(x: Int(x * Double(image.pixelsWide)), y: Int(y * Double(image.pixelsHigh)))
        switch ((colour?.redComponent ?? 0) > 0.6, (colour?.greenComponent ?? 0) > 0.6, (colour?.blueComponent ?? 0) > 0.6) {
        case (true, false, false): self = .red
        case (false, true, false): self = .green
        case (false, false, true): self = .blue
        case (true, true, true): self = .white
        default: self = .other
        }
    }
}
