import XCTest
import SwiftUI
@testable import Wallnetic

/// #382: the desktop clock's glass style. Its setting, when a display gets
/// it, the outlines of its text, the still image under the glass, the light
/// drawn on it and the view that holds the glass. What the system draws for
/// the glass itself is not tested here.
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
        // A 1080 × 1920 portrait display. Glass text is heavier, so wider,
        // than the plain clock's; the fitted size is measured with it.
        let visible = CGRect(x: 0, y: 0, width: 1080, height: 1895)
        let clock = makeClock(style: .glass, supportsGlass: true, locale: Locale(identifier: "en_US"),
                              geometry: .init(frame: CGRect(x: 0, y: 0, width: 1080, height: 1920),
                                              visibleFrame: visible, scale: 2))
        for position in DesktopClockSettings.Position.allCases {
            clock.settings.update { $0.size = .large; $0.position = position }
            clock.coordinator.update([.init(id: 1, hasPresentedFrame: true, reasons: [])])
            let view = try XCTUnwrap(clock.coordinator.view(for: 1))
            let content = try XCTUnwrap(view.content)
            XCTAssertTrue(content.glass)
            XCTAssertLessThan(content.fontSize, (1895 * 0.13).rounded(), "\(position)")
            // The clock's box lies inside the visible area, and the text inside the box.
            let size = DesktopClockView.image(for: content).size
            let origin = DesktopClockLayout.origin(for: size, in: content.visibleRect, position: position)
            XCTAssertTrue(content.visibleRect.contains(CGRect(origin: origin, size: size)), "\(position)")
            let text = box(of: DesktopClockView.outlines(for: content))
            XCTAssertTrue(CGRect(origin: .zero, size: size).contains(text), "\(text) \(position)")
        }
    }

    // MARK: - The text's outlines

    func testTheTimeAndTheDateAreBothGlassText() {
        var content = glassContent()
        let lines = DesktopClockView.outlines(for: content)
        XCTAssertEqual(lines.count, 2)
        let time = lines[0].boundingBoxOfPath, date = lines[1].boundingBoxOfPath
        XCTAssertLessThan(date.maxY, time.minY, "The date lies under the time")
        XCTAssertGreaterThan(time.height, date.height * 2, "The time is the large line")
        let dated = DesktopClockView.image(for: content).size

        content.date = nil
        XCTAssertEqual(DesktopClockView.outlines(for: content).count, 1)
        XCTAssertGreaterThan(dated.height, DesktopClockView.image(for: content).size.height)
    }

    func testGlassTextIsHeavierAndKeepsItsDigitsOneWidth() {
        // Thin strokes hold little glass: both lines are heavier, so wider.
        XCTAssertGreaterThan(DesktopClockView.width(of: "21:41", .time, fontSize: 72, glass: true),
                             DesktopClockView.width(of: "21:41", .time, fontSize: 72))
        XCTAssertGreaterThan(DesktopClockView.width(of: "Monday", .date, fontSize: 72, glass: true),
                             DesktopClockView.width(of: "Monday", .date, fontSize: 72))
        // No minute and no day of the month is wider than another.
        XCTAssertEqual(DesktopClockView.width(of: "11:11", .time, fontSize: 72, glass: true),
                       DesktopClockView.width(of: "00:00", .time, fontSize: 72, glass: true), accuracy: 0.01)
        XCTAssertEqual(DesktopClockView.width(of: "11", .date, fontSize: 72, glass: true),
                       DesktopClockView.width(of: "00", .date, fontSize: 72, glass: true), accuracy: 0.01)
    }

    func testTheTextFollowsThePositionsSide() {
        var content = glassContent()
        // Digits with the same space on both sides, over a date wider than they are.
        content.time = "00:00"
        content.date = "Wednesday 30 September"
        let width = DesktopClockView.image(for: content).size.width
        func lines(_ position: DesktopClockSettings.Position) -> [CGRect] {
            content.position = position
            return DesktopClockView.outlines(for: content).map(\.boundingBoxOfPath)
        }
        let centred = lines(.topCenter), leading = lines(.bottomLeading), trailing = lines(.bottomTrailing)
        XCTAssertEqual(centred[0].midX, width / 2, accuracy: 3)
        XCTAssertLessThan(leading[0].midX, centred[0].midX - 20)
        XCTAssertGreaterThan(trailing[0].midX, centred[0].midX + 20)
        XCTAssertEqual((leading[0].midX + trailing[0].midX) / 2, centred[0].midX, accuracy: 0.05,
                       "Both sides keep the same space from the image's edge")
        XCTAssertEqual(leading[0].minY, centred[0].minY, accuracy: 0.05)
        // The widest line fills the box, so it stands in the same place on every side.
        XCTAssertEqual(leading[1].midX, trailing[1].midX, accuracy: 1)
        for line in leading + centred + trailing {
            XCTAssertGreaterThan(line.minX, 0)
            XCTAssertLessThan(line.maxX, width)
        }
    }

    // MARK: - The image under the glass

    func testTheGlassImageHoldsAShadowRoundTheTextAndNothingInsideIt() throws {
        let content = glassContent()
        let lines = DesktopClockView.outlines(for: content)
        let picture = try Picture(DesktopClockView.image(for: content))
        func isText(_ point: CGPoint) -> Bool { lines.contains { $0.contains(point) } }
        // Well inside a stroke: no edge in the pixel's reach, not even that
        // of a narrow gap between two strokes.
        func isDeep(_ point: CGPoint) -> Bool {
            guard isText(point) else { return false }
            for y in stride(from: -2.5, through: 2.5, by: 0.5) {
                for x in stride(from: -2.5, through: 2.5, by: 0.5)
                where !isText(CGPoint(x: point.x + x, y: point.y + y)) { return false }
            }
            return true
        }

        var inside = 0, drawnInside = 0, darkestRound = 0.0
        let box = box(of: lines)
        for y in stride(from: box.minY - 6, through: box.maxY + 6, by: 1) {
            for x in stride(from: box.minX - 6, through: box.maxX + 6, by: 1) {
                let point = CGPoint(x: x, y: y)
                let pixel = picture.pixel(at: point)
                // The image is only shadow: black, with no text drawn in it.
                XCTAssertLessThan(pixel.red, 0.05, "\(point)")
                if isDeep(point) {
                    inside += 1
                    if pixel.alpha > 0.02 { drawnInside += 1 }
                } else if !isText(point) {
                    darkestRound = max(darkestRound, pixel.alpha)
                }
            }
        }
        XCTAssertGreaterThan(inside, 300, "The text has strokes to look inside")
        XCTAssertEqual(drawnInside, 0, "Nothing is drawn where the glass is")
        XCTAssertGreaterThan(darkestRound, 0.15, "A shadow lies round the text")
        XCTAssertLessThan(darkestRound, 0.45, "It is softer than the plain clock's")
    }

    // MARK: - The light on the glass

    func testTheLightIsCutFromTheTextsOwnOutlines() {
        let content = glassContent()
        let lines = DesktopClockView.outlines(for: content)
        let text = box(of: lines).insetBy(dx: -0.05, dy: -0.05)
        let light = DesktopClockView.light(for: content)
        XCTAssertEqual(light.count, 5)
        XCTAssertEqual(light.filter { $0.white == 1 }.count, 4)
        XCTAssertEqual(light.filter { $0.white == 0 }.count, 1, "One piece is shade")
        for piece in light {
            XCTAssertFalse(piece.path.isEmpty)
            XCTAssertTrue(text.contains(piece.path.boundingBoxOfPath), "\(piece.path.boundingBoxOfPath)")
            XCTAssertGreaterThan(piece.opacity, 0)
            XCTAssertLessThanOrEqual(piece.opacity, 1)
            // Nothing of it lies beside the text.
            var lit = 0, beside = 0
            let box = piece.path.boundingBoxOfPath
            for y in stride(from: box.minY + 0.25, through: box.maxY, by: 0.5) {
                for x in stride(from: box.minX + 0.25, through: box.maxX, by: 0.5) {
                    let point = CGPoint(x: x, y: y)
                    guard piece.path.contains(point) else { continue }
                    lit += 1
                    if !lines.contains(where: { $0.contains(point) }) { beside += 1 }
                }
            }
            XCTAssertGreaterThan(lit, 50)
            XCTAssertLessThanOrEqual(Double(beside), Double(lit) * 0.01)
        }
    }

    func testTheBrightEdgeFacesTheLightFromTheTopLeft() throws {
        var content = glassContent()
        content.time = "00:00"
        content.date = nil
        let time = try XCTUnwrap(DesktopClockView.outlines(for: content).first)
        let light = DesktopClockView.light(for: content)
        let bright = try XCTUnwrap(light.max { $0.opacity < $1.opacity })
        XCTAssertEqual(bright.white, 1)
        let far = try XCTUnwrap(light.filter { $0.white == 1 }.sorted { $0.opacity > $1.opacity }.dropFirst().first)

        // Just under the top of the first zero and just over its bottom.
        let box = time.boundingBoxOfPath
        func middle(atY y: CGFloat) throws -> CGPoint {
            let inside = stride(from: box.minX, to: box.minX + box.width / 5, by: 0.25).filter {
                time.contains(CGPoint(x: $0, y: y))
            }
            return CGPoint(x: try XCTUnwrap(inside.isEmpty ? nil : inside[inside.count / 2]), y: y)
        }
        let top = try middle(atY: box.maxY - 0.3), bottom = try middle(atY: box.minY + 0.3)
        XCTAssertTrue(bright.path.contains(top), "The top edge faces the light")
        XCTAssertFalse(bright.path.contains(bottom))
        XCTAssertTrue(far.path.contains(bottom), "The far edge has a fainter rim")
        XCTAssertFalse(far.path.contains(top))
        XCTAssertLessThan(far.opacity, bright.opacity)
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
            // Before macOS 26 nothing draws glass: the content alone adds no
            // view, and the clock is the plain one.
            let view = DesktopClockView(frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
            view.show(glassContent())
            XCTAssertNil(view.glassView)
            XCTAssertFalse(DesktopClockView.supportsGlass)
            var plain = glassContent()
            plain.glass = false
            XCTAssertEqual(try XCTUnwrap(view.layer?.sublayers?.first).frame.size,
                           DesktopClockView.image(for: plain).size)
            return
        }
        XCTAssertTrue(DesktopClockView.supportsGlass)
        let view = DesktopClockView(frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
        let content = glassContent()
        view.show(content)
        let glass = try XCTUnwrap(view.glassView as? NSHostingView<DesktopClockGlass>)
        let layer = try XCTUnwrap(view.layer?.sublayers?.first)
        XCTAssertEqual(glass.frame, layer.frame)
        XCTAssertEqual(glass.frame.size, DesktopClockView.image(for: content).size)
        XCTAssertEqual(glass.rootView.size, layer.frame.size)
        XCTAssertTrue(content.visibleRect.contains(glass.frame), "\(glass.frame)")
        XCTAssertTrue(glass.superview === view)
        XCTAssertEqual(glass.sizingOptions, [], "It never sizes the wallpaper window")
        // Still decorative and click-through.
        XCTAssertNil(view.hitTest(NSPoint(x: layer.frame.midX, y: layer.frame.midY)))
        XCTAssertEqual(view.accessibilityChildren()?.count ?? 0, 0)
        // The glass has the image's text, both lines, turned the other way up.
        let text = box(of: DesktopClockView.outlines(for: content))
        let shape = glass.rootView.text.boundingRect
        XCTAssertEqual(shape.minX, text.minX, accuracy: 0.01)
        XCTAssertEqual(shape.width, text.width, accuracy: 0.01)
        XCTAssertEqual(shape.minY, layer.frame.height - text.maxY, accuracy: 0.01)
        XCTAssertEqual(shape.height, text.height, accuracy: 0.01)
        XCTAssertEqual(glass.rootView.lines.count, 2)
        // The light lies on the text.
        XCTAssertEqual(glass.rootView.light.count, DesktopClockView.light(for: content).count)
        for piece in glass.rootView.light {
            XCTAssertTrue(shape.insetBy(dx: -0.05, dy: -0.05).contains(piece.path.boundingRect))
        }

        // A minute change keeps the view and gives it the new text.
        let before = glass.rootView.lines[0].boundingRect
        var next = content
        next.time = "21:42"
        view.show(next)
        XCTAssertTrue(view.glassView === glass)
        XCTAssertNotEqual(glass.rootView.lines[0].boundingRect, before)

        // Without the date only the time is glass.
        next.date = nil
        view.show(next)
        XCTAssertTrue(view.glassView === glass)
        XCTAssertEqual(glass.rootView.lines.count, 1)
        XCTAssertEqual(glass.frame, layer.frame)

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

    /// The box round several lines' outlines.
    private func box(of lines: [CGPath]) -> CGRect {
        lines.map(\.boundingBoxOfPath).reduce(CGRect.null) { $0.union($1) }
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
