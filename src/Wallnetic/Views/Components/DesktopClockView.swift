import AppKit
import CoreText
import SwiftUI

/// The clock drawn in a display's wallpaper window (#311): above the video and
/// the effects, below desktop icons and windows, click-through. Its content is
/// a static image, drawn again only when its text, size, place, scale, style or
/// the contrast setting changes. It is never animated and is not an
/// accessibility element; the menu-bar clock stays the accessible source.
///
/// In the glass style the image holds a shadow round the digits and the date,
/// and the digits themselves are a glass shape over it that the system draws
/// (`DesktopClockGlass`).
final class DesktopClockView: NSView {
    struct Content: Equatable {
        var time: String
        var date: String?
        var fontSize: CGFloat
        var position: DesktopClockSettings.Position
        /// The display's visible area in window coordinates.
        var visibleRect: CGRect
        var scale: CGFloat
        /// Increase Contrast or Reduce Transparency: a solid backdrop.
        var backdrop: Bool
        /// The digits are glass. Needs `supportsGlass`, and is never set
        /// together with `backdrop`.
        var glass = false
    }

    /// Whether this system draws Liquid Glass (macOS 26 and later).
    static var supportsGlass: Bool {
        if #available(macOS 26.0, *) { return true }
        return false
    }

    private let imageLayer = CALayer()
    private(set) var content: Content?
    /// The glass digits, while the content asks for them.
    private(set) var glassView: NSView?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        // No implicit animation for anything a minute change or a hide touches.
        imageLayer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "frame": NSNull(),
                              "hidden": NSNull(), "opacity": NSNull(), "contentsScale": NSNull()]
        layer?.addSublayer(imageLayer)
        setAccessibilityElement(false)
        isHidden = true
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func accessibilityChildren() -> [Any]? { [] }

    /// Shows `content`, drawing it first when it changed, so a clock that
    /// appears already shows the current time.
    func show(_ next: Content) {
        if next != content {
            content = next
            draw(next)
        }
        if isHidden { isHidden = false }
    }

    func hide() {
        if !isHidden { isHidden = true }
    }

    private func draw(_ content: Content) {
        let drawing = Drawing(content)
        let image = drawing.image()
        let origin = DesktopClockLayout.origin(for: image.size, in: content.visibleRect, position: content.position)
        let frame = CGRect(origin: origin, size: image.size)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.contentsScale = content.scale
        imageLayer.contents = image.layerContents(forContentsScale: content.scale)
        imageLayer.frame = frame
        showGlass(drawing, in: frame)
        CATransaction.commit()
    }

    /// The glass digits lie exactly over the image, whose shadow is theirs.
    private func showGlass(_ drawing: Drawing, in frame: CGRect) {
        guard drawing.content.glass, #available(macOS 26.0, *) else {
            glassView?.removeFromSuperview()
            glassView = nil
            return
        }
        // The image has y up, a SwiftUI shape y down.
        var flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: frame.height)
        let digits = drawing.digits()
        let glass = DesktopClockGlass(digits: Path(digits.copy(using: &flip) ?? digits), size: frame.size)
        if let host = glassView as? NSHostingView<DesktopClockGlass> {
            host.rootView = glass
        } else {
            let host = NSHostingView(rootView: glass)
            // It never sizes the wallpaper window.
            host.sizingOptions = []
            host.safeAreaRegions = []
            addSubview(host)
            glassView = host
        }
        glassView?.frame = frame
    }

    /// The clock's still image. Plain: white text with a soft shadow drawn
    /// into the image itself, not a live layer shadow or blur, so nothing
    /// behind it is recomputed per frame. Glass: the same shadow round the
    /// digits with nothing inside them, and the date as in the plain clock.
    static func image(for content: Content) -> NSImage {
        Drawing(content).image()
    }

    /// The outlines of the time in the image's coordinates (y up), where the
    /// glass style has its digits.
    static func digits(for content: Content) -> CGPath {
        Drawing(content).digits()
    }

    /// A time's or a date's width in the clock's fonts.
    static func width(of text: String, _ field: DesktopClockFormat.Field, fontSize: CGFloat,
                      glass: Bool = false) -> CGFloat {
        let font = field == .time ? timeFont(fontSize, glass: glass) : dateFont(fontSize)
        return NSAttributedString(string: text, attributes: [.font: font]).size().width
    }

    /// Glass digits are a little heavier: thin strokes hold little glass.
    private static func timeFont(_ fontSize: CGFloat, glass: Bool) -> NSFont {
        .monospacedDigitSystemFont(ofSize: fontSize, weight: glass ? .semibold : .medium)
    }

    /// Monospaced digits here too, so no day of the month is wider than another.
    private static func dateFont(_ fontSize: CGFloat) -> NSFont {
        .monospacedDigitSystemFont(ofSize: (fontSize * 0.3).rounded(), weight: .medium)
    }

    /// What a content's image holds and where: one measure for the image and
    /// for the glass digits over it.
    private struct Drawing {
        let content: Content
        private let shadow = NSShadow()
        private let font: NSFont
        private let time: NSAttributedString
        private let date: NSAttributedString?
        private let timeSize: NSSize
        private let dateSize: NSSize
        private let padding: CGFloat
        let size: NSSize

        init(_ content: Content) {
            self.content = content
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.6)
            shadow.shadowBlurRadius = max(2, (content.fontSize * 0.06).rounded())
            shadow.shadowOffset = NSSize(width: 0, height: -max(1, (content.fontSize * 0.015).rounded()))
            let paragraph = NSMutableParagraphStyle()
            switch content.position {
            case .topLeading, .bottomLeading: paragraph.alignment = .left
            case .topCenter, .center, .bottomCenter: paragraph.alignment = .center
            case .bottomTrailing: paragraph.alignment = .right
            }
            let shadow = shadow
            func attributes(font: NSFont) -> [NSAttributedString.Key: Any] {
                [.font: font, .foregroundColor: NSColor.white, .shadow: shadow, .paragraphStyle: paragraph]
            }
            font = DesktopClockView.timeFont(content.fontSize, glass: content.glass)
            time = NSAttributedString(string: content.time, attributes: attributes(font: font))
            date = content.date.map {
                NSAttributedString(string: $0, attributes: attributes(font: DesktopClockView.dateFont(content.fontSize)))
            }
            timeSize = time.size()
            dateSize = date?.size() ?? .zero
            padding = ceil(shadow.shadowBlurRadius * 2 + content.fontSize * (content.backdrop ? 0.15 : 0))
            let spacing = date == nil ? 0 : ceil(content.fontSize * 0.06)
            size = NSSize(width: ceil(max(timeSize.width, dateSize.width)) + padding * 2,
                          height: ceil(timeSize.height + spacing + dateSize.height) + padding * 2)
        }

        /// The time's line at the top of the image, inside the padding.
        private var timeRect: NSRect {
            let inner = NSRect(origin: .zero, size: size).insetBy(dx: padding, dy: padding)
            return NSRect(x: inner.minX, y: inner.maxY - ceil(timeSize.height), width: inner.width,
                          height: ceil(timeSize.height))
        }

        func image() -> NSImage {
            let glass = content.glass ? digits() : nil
            return NSImage(size: size, flipped: false) { rect in
                if content.backdrop {
                    NSColor.black.withAlphaComponent(0.7).setFill()
                    let radius = content.fontSize * 0.2
                    NSBezierPath(roundedRect: rect.insetBy(dx: shadow.shadowBlurRadius, dy: shadow.shadowBlurRadius),
                                 xRadius: radius, yRadius: radius).fill()
                }
                if let glass {
                    drawShadow(round: glass)
                } else {
                    time.draw(in: timeRect)
                }
                let inner = rect.insetBy(dx: padding, dy: padding)
                date?.draw(in: NSRect(x: inner.minX, y: inner.minY, width: inner.width, height: ceil(dateSize.height)))
                return true
            }
        }

        /// The text's shadow round the digits and nothing inside them, where
        /// the glass is: it keeps them apart from a light wallpaper. The
        /// digits are drawn with their shadow and then taken out again, which
        /// holds for outlines that overlap as well.
        private func drawShadow(round digits: CGPath) {
            guard let context = NSGraphicsContext.current?.cgContext else { return }
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            context.saveGState()
            shadow.set()
            context.addPath(digits)
            context.setFillColor(NSColor.black.cgColor)
            context.fillPath()
            context.restoreGState()
            context.setBlendMode(.clear)
            context.addPath(digits)
            context.fillPath()
            context.setBlendMode(.normal)
            context.endTransparencyLayer()
        }

        /// The time's outlines where the plain clock draws its text: on the
        /// first line's baseline, placed as the position's side asks.
        func digits() -> CGPath {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: content.time,
                                                                           attributes: [.font: font]))
            let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
            let box = timeRect
            let x: CGFloat
            switch content.position {
            case .topLeading, .bottomLeading: x = box.minX
            case .topCenter, .center, .bottomCenter: x = box.midX - width / 2
            case .bottomTrailing: x = box.maxX - width
            }
            let baseline = CGPoint(x: x, y: box.maxY - font.ascender)
            let outlines = CGMutablePath()
            for run in (CTLineGetGlyphRuns(line) as? [CTRun]) ?? [] {
                // A run can be in a fallback font, as for non-Latin digits.
                let attributes = CTRunGetAttributes(run) as NSDictionary
                guard let value = attributes[kCTFontAttributeName as String] else { continue }
                let runFont = value as! CTFont
                let count = CTRunGetGlyphCount(run)
                var glyphs = [CGGlyph](repeating: 0, count: count)
                var positions = [CGPoint](repeating: .zero, count: count)
                CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
                CTRunGetPositions(run, CFRange(location: 0, length: 0), &positions)
                for index in 0..<count {
                    guard let glyph = CTFontCreatePathForGlyph(runFont, glyphs[index], nil) else { continue }
                    outlines.addPath(glyph, transform: CGAffineTransform(translationX: baseline.x + positions[index].x,
                                                                         y: baseline.y + positions[index].y))
                }
            }
            return outlines
        }
    }
}
