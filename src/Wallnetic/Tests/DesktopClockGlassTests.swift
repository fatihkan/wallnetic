import XCTest
import SwiftUI
@testable import Wallnetic

/// #382: the desktop clock's glass style. Its setting, when a display gets
/// it, the still image under the glass and the view that holds the glass.
/// What the system draws for the glass itself is not tested here.
final class DesktopClockGlassTests: XCTestCase {
    /// Monday 26 October 2026, 21:41:37 UTC.
    private let date = Date(timeIntervalSince1970: 1_793_050_897)
    private var suite: String!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        suite = "DesktopClockGlassTests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDown() {
        if let defaults, let suite { defaults.removePersistentDomain(forName: suite) }
        super.tearDown()
    }

    // MARK: - Setting

    func testTheStyleStartsPlainAndPersists() {
        let settings = DesktopClockSettings(defaults: defaults)
        XCTAssertEqual(settings.preferences.style, .plain)
        settings.update { $0.showClock = true; $0.style = .glass }
        XCTAssertEqual(DesktopClockSettings(defaults: defaults).preferences,
                       .init(showClock: true, showDate: true, position: .topCenter, size: .medium, style: .glass))
        XCTAssertEqual(DesktopClockSettings.Style.allCases, [.plain, .glass])
    }

    func testPreferencesStoredBeforeStylesKeepEverythingElse() {
        let stored = [
            #"{"showClock":true,"showDate":false,"position":"bottomTrailing","size":"large"}"#,
            #"{"showClock":true,"showDate":false,"position":"bottomTrailing","size":"large","style":"neon"}"#,
            #"{"showClock":true,"showDate":false,"position":"bottomTrailing","size":"large","style":7}"#,
        ]
        for json in stored {
            defaults.set(Data(json.utf8), forKey: DesktopClockSettings.storageKey)
            XCTAssertEqual(DesktopClockSettings(defaults: defaults).preferences,
                           .init(showClock: true, showDate: false, position: .bottomTrailing, size: .large,
                                 style: .plain), json)
        }
    }

    // MARK: - Which displays get glass

    func testGlassNeedsTheStyleASystemThatDrawsItAndNoBackdrop() throws {
        for style in DesktopClockSettings.Style.allCases {
            for supported in [false, true] {
                for backdrop in [false, true] {
                    let clock = makeClock(style: style, supportsGlass: supported, backdrop: backdrop)
                    clock.coordinator.update([.init(id: 1, hasPresentedFrame: true, reasons: [])])
                    let content = try XCTUnwrap(clock.coordinator.view(for: 1)?.content)
                    let label = "\(style) supported \(supported) backdrop \(backdrop)"
                    XCTAssertEqual(content.glass, style == .glass && supported && !backdrop, label)
                    // Increase Contrast and Reduce Transparency keep their backdrop.
                    XCTAssertEqual(content.backdrop, backdrop, label)
                }
            }
        }
    }

    func testChoosingAStyleRedrawsTheClockAtOnce() throws {
        let clock = makeClock(style: .plain, supportsGlass: true)
        clock.coordinator.update([.init(id: 1, hasPresentedFrame: true, reasons: [])])
        let view = try XCTUnwrap(clock.coordinator.view(for: 1))
        let layer = try XCTUnwrap(view.layer?.sublayers?.first)
        let plain = try XCTUnwrap(layer.contents as AnyObject?)
        XCTAssertEqual(view.content?.glass, false)

        clock.settings.update { $0.style = .glass }
        XCTAssertEqual(view.content?.glass, true)
        XCTAssertFalse((layer.contents as AnyObject?) === plain)
        XCTAssertFalse(view.isHidden)

        clock.settings.update { $0.style = .plain }
        XCTAssertEqual(view.content?.glass, false)
        XCTAssertNil(view.glassView)
    }

    func testALargeGlassClockFitsANarrowDisplayAtEveryPosition() throws {
        // A 1080 × 1920 portrait display. Glass digits are heavier, so wider,
        // than the plain ones; the fitted size is measured with them.
        let visible = CGRect(x: 0, y: 0, width: 1080, height: 1895)
        let clock = makeClock(style: .glass, supportsGlass: true, locale: Locale(identifier: "en_US"),
                              geometry: .init(frame: CGRect(x: 0, y: 0, width: 1080, height: 1920),
                                              visibleFrame: visible, scale: 2))
        for position in DesktopClockSettings.Position.allCases {
            clock.settings.update { $0.size = .large; $0.position = position }
            clock.coordinator.update([.init(id: 1, hasPresentedFrame: true, reasons: [])])
            let view = try XCTUnwrap(clock.coordinator.view(for: 1))
            let content = try XCTUnwrap(view.content)
            let frame = try XCTUnwrap(view.layer?.sublayers?.first).frame
            XCTAssertTrue(content.glass)
            XCTAssertTrue(content.visibleRect.contains(frame), "\(frame) \(position)")
            XCTAssertLessThan(content.fontSize, (1895 * 0.13).rounded(), "\(position)")
            // The digits lie inside their image, so inside the visible area.
            let digits = DesktopClockView.digits(for: content).boundingBoxOfPath
            XCTAssertTrue(CGRect(origin: .zero, size: frame.size).contains(digits), "\(digits) \(position)")
        }
    }

    // MARK: - The image under the glass

    func testTheGlassImageHoldsAShadowRoundTheDigitsAndNothingInsideThem() throws {
        let content = glassContent()
        let digits = DesktopClockView.digits(for: content)
        let picture = try Picture(DesktopClockView.image(for: content))
        var plain = content
        plain.glass = false
        let plainPicture = try Picture(DesktopClockView.image(for: plain))

        var inside = 0, drawnInside = 0, darkestRound = 0.0, whiteInPlain = 0
        let box = digits.boundingBoxOfPath
        for y in stride(from: box.minY - 6, through: box.maxY + 6, by: 1) {
            for x in stride(from: box.minX - 6, through: box.maxX + 6, by: 1) {
                let point = CGPoint(x: x, y: y)
                let pixel = picture.pixel(at: point)
                // Well inside a stroke: no antialiased edge in the pixel's reach.
                let deep = [(-2.5, 0.0), (2.5, 0.0), (0.0, -2.5), (0.0, 2.5), (-2.0, -2.0), (2.0, -2.0), (-2.0, 2.0),
                            (2.0, 2.0), (0.0, 0.0)].allSatisfy {
                    digits.contains(CGPoint(x: x + $0.0, y: y + $0.1))
                }
                if deep {
                    inside += 1
                    if pixel.alpha > 0.02 { drawnInside += 1 }
                    let white = plainPicture.pixel(at: point)
                    if white.alpha > 0.9, white.red > 0.9 { whiteInPlain += 1 }
                } else if !digits.contains(point) {
                    // The shadow is black: no colour, only cover.
                    XCTAssertLessThan(pixel.red, 0.05, "\(point)")
                    darkestRound = max(darkestRound, pixel.alpha)
                }
            }
        }
        XCTAssertGreaterThan(inside, 300, "The digits have strokes to look inside")
        XCTAssertEqual(drawnInside, 0, "Nothing is drawn where the glass is")
        XCTAssertGreaterThan(darkestRound, 0.25, "A shadow lies round the digits")
        // The digits stand where the plain clock draws its own: most of what
        // is well inside a glass stroke is white text there.
        XCTAssertGreaterThan(Double(whiteInPlain) / Double(inside), 0.8)
    }

    func testTheGlassImageKeepsTheDateAndTheClocksSizeRules() throws {
        var content = glassContent()
        let dated = DesktopClockView.image(for: content)
        // The date is white text under the time, as in the plain clock.
        let picture = try Picture(dated)
        let digits = DesktopClockView.digits(for: content).boundingBoxOfPath
        var white = 0
        for y in stride(from: 0, to: digits.minY - 4, by: 1) {
            for x in stride(from: 0, to: dated.size.width, by: 1) {
                let pixel = picture.pixel(at: CGPoint(x: x, y: y))
                if pixel.alpha > 0.9, pixel.red > 0.9 { white += 1 }
            }
        }
        XCTAssertGreaterThan(white, 200)

        content.date = nil
        let alone = DesktopClockView.image(for: content)
        XCTAssertGreaterThan(dated.size.height, alone.size.height)
        // Heavier digits are wider than the plain ones.
        XCTAssertGreaterThan(DesktopClockView.width(of: "21:41", .time, fontSize: 72, glass: true),
                             DesktopClockView.width(of: "21:41", .time, fontSize: 72))
        XCTAssertEqual(DesktopClockView.width(of: "Monday", .date, fontSize: 72, glass: true),
                       DesktopClockView.width(of: "Monday", .date, fontSize: 72))
    }

    func testTheDigitsFollowThePositionsSide() {
        var content = glassContent()
        // Digits with the same space on both sides, under a date wider than they are.
        content.time = "00:00"
        content.date = "Wednesday 30 September"
        let width = DesktopClockView.image(for: content).size.width
        content.position = .topCenter
        let centred = DesktopClockView.digits(for: content).boundingBoxOfPath
        XCTAssertEqual(centred.midX, width / 2, accuracy: 3)
        content.position = .bottomLeading
        let leading = DesktopClockView.digits(for: content).boundingBoxOfPath
        content.position = .bottomTrailing
        let trailing = DesktopClockView.digits(for: content).boundingBoxOfPath
        XCTAssertLessThan(leading.midX, centred.midX - 20)
        XCTAssertGreaterThan(trailing.midX, centred.midX + 20)
        XCTAssertEqual((leading.midX + trailing.midX) / 2, centred.midX, accuracy: 0.01,
                       "Both sides keep the same space from the image's edge")
        XCTAssertGreaterThan(leading.minX, 0)
        XCTAssertLessThan(trailing.maxX, width)
        XCTAssertEqual(leading.minY, centred.minY, accuracy: 0.01)
    }

    // MARK: - View

    func testAPlainClockHasNoGlassView() {
        let view = DesktopClockView(frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
        var content = glassContent()
        content.glass = false
        view.show(content)
        XCTAssertNil(view.glassView)
        XCTAssertEqual(view.subviews.count, 0)
    }

    func testTheGlassLiesOverTheImageAndGoesWithThePlainStyle() throws {
        guard #available(macOS 26.0, *) else {
            // Before macOS 26 nothing draws glass: the content alone adds no view.
            let view = DesktopClockView(frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
            view.show(glassContent())
            XCTAssertNil(view.glassView)
            XCTAssertFalse(DesktopClockView.supportsGlass)
            return
        }
        XCTAssertTrue(DesktopClockView.supportsGlass)
        let view = DesktopClockView(frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
        let content = glassContent()
        view.show(content)
        let glass = try XCTUnwrap(view.glassView as? NSHostingView<DesktopClockGlass>)
        let layer = try XCTUnwrap(view.layer?.sublayers?.first)
        XCTAssertEqual(glass.frame, layer.frame)
        XCTAssertEqual(glass.rootView.size, layer.frame.size)
        XCTAssertTrue(glass.superview === view)
        XCTAssertEqual(glass.sizingOptions, [], "It never sizes the wallpaper window")
        // Still decorative and click-through.
        XCTAssertNil(view.hitTest(NSPoint(x: layer.frame.midX, y: layer.frame.midY)))
        XCTAssertEqual(view.accessibilityChildren()?.count ?? 0, 0)
        // The glass has the image's digits, turned the other way up.
        let digits = DesktopClockView.digits(for: content).boundingBoxOfPath
        let shape = glass.rootView.digits.boundingRect
        XCTAssertEqual(shape.minX, digits.minX, accuracy: 0.01)
        XCTAssertEqual(shape.width, digits.width, accuracy: 0.01)
        XCTAssertEqual(shape.minY, layer.frame.height - digits.maxY, accuracy: 0.01)

        // A minute change keeps the view and gives it the new digits.
        var next = content
        next.time = "21:42"
        view.show(next)
        XCTAssertTrue(view.glassView === glass)
        XCTAssertNotEqual(glass.rootView.digits.boundingRect, shape)

        view.hide()
        XCTAssertTrue(view.isHidden, "A hidden clock hides its glass with it")
        XCTAssertTrue(glass.isHiddenOrHasHiddenAncestor)

        next.glass = false
        view.show(next)
        XCTAssertNil(view.glassView)
        XCTAssertNil(glass.superview)
    }

    // MARK: - Helpers

    private struct Clock {
        let settings: DesktopClockSettings
        let coordinator: DesktopClockCoordinator
    }

    /// One display, 1440 × 900 at 2x with the menu bar and a bottom Dock,
    /// British English in UTC unless told otherwise. Its timer never fires.
    private func makeClock(style: DesktopClockSettings.Style, supportsGlass: Bool, backdrop: Bool = false,
                           locale: Locale = Locale(identifier: "en_GB"),
                           geometry: DesktopClockCoordinator.Geometry? = nil) -> Clock {
        let settings = DesktopClockSettings(defaults: defaults)
        settings.update { $0.showClock = true; $0.style = style }
        let date = self.date, utc = TimeZone(identifier: "UTC")!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        let scheduler = DesktopClockScheduler(now: { date }, calendar: { calendar }, schedule: { _, _ in {} },
                                              notificationCenter: NotificationCenter(),
                                              workspaceCenter: NotificationCenter())
        let geometry = geometry ?? .init(frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                         visibleFrame: CGRect(x: 0, y: 70, width: 1440, height: 805), scale: 2)
        let coordinator = DesktopClockCoordinator(settings: settings, scheduler: scheduler, now: { date },
                                                  locale: { locale }, timeZone: { utc }, geometry: { _ in geometry },
                                                  wantsBackdrop: { backdrop }, supportsGlass: { supportsGlass })
        _ = coordinator.makeView(for: 1, frame: NSRect(origin: .zero, size: geometry.frame.size))
        return Clock(settings: settings, coordinator: coordinator)
    }

    private func glassContent() -> DesktopClockView.Content {
        DesktopClockView.Content(time: "21:41", date: "Monday 26 October", fontSize: 72, position: .topCenter,
                                 visibleRect: CGRect(x: 0, y: 70, width: 1440, height: 805), scale: 2,
                                 backdrop: false, glass: true)
    }
}

/// An image drawn at one pixel a point, to read its pixels by the image's
/// own coordinates (y up).
private struct Picture {
    struct Pixel {
        let red: Double
        let alpha: Double
    }

    private let bitmap: NSBitmapImageRep

    init(_ image: NSImage) throws {
        let width = Int(image.size.width.rounded(.up)), height = Int(image.size.height.rounded(.up))
        bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(in: NSRect(origin: .zero, size: image.size))
        NSGraphicsContext.restoreGraphicsState()
    }

    /// Clear outside the image. Colours are not premultiplied.
    func pixel(at point: CGPoint) -> Pixel {
        let x = Int(point.x.rounded(.down)), y = bitmap.pixelsHigh - 1 - Int(point.y.rounded(.down))
        guard x >= 0, y >= 0, x < bitmap.pixelsWide, y < bitmap.pixelsHigh,
              let color = bitmap.colorAt(x: x, y: y) else { return Pixel(red: 0, alpha: 0) }
        return Pixel(red: Double(color.redComponent), alpha: Double(color.alphaComponent))
    }
}
