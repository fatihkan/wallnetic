import AppKit
import CoreText
import SwiftUI

/// The clock drawn in a display's wallpaper window (#311): above the video and
/// the effects, below desktop icons and windows, click-through. Its content is
/// a static image, drawn again only when its text, size, place, scale, style or
/// the contrast setting changes. It is never animated and is not an
/// accessibility element; the menu-bar clock stays the accessible source.
///
/// In the glass style the time and the date are glass text: the image holds
/// only a soft shadow round their outlines, and a view over it holds the
/// glass the system draws in them and the light on its edges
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
        /// The time and the date are glass text. Needs `supportsGlass`, and
        /// is never set together with `backdrop`.
        var glass = false
    }

    /// A piece of the light drawn on the glass text, in the image's
    /// coordinates (y up): white or black, and how much of it.
    struct Light {
        var path: CGPath
        var white: CGFloat
        var opacity: CGFloat
    }

    /// Whether this system draws Liquid Glass (macOS 26 and later).
    static var supportsGlass: Bool {
        if #available(macOS 26.0, *) { return true }
        return false
    }

    private let imageLayer = CALayer()
    private(set) var content: Content?
    /// The glass text, while the content asks for it.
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
        // A system without glass shows the plain clock.
        var content = content
        if content.glass, !Self.supportsGlass { content.glass = false }
        let drawing = Drawing(content)
        let lines = content.glass ? drawing.outlines() : []
        let image = drawing.image(round: lines.isEmpty ? nil : Drawing.joined(lines))
        let origin = DesktopClockLayout.origin(for: image.size, in: content.visibleRect, position: content.position)
        let frame = CGRect(origin: origin, size: image.size)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.contentsScale = content.scale
        imageLayer.contents = image.layerContents(forContentsScale: content.scale)
        imageLayer.frame = frame
        showGlass(drawing, lines, in: frame)
        CATransaction.commit()
    }

    /// The glass text lies exactly over the image, whose shadow is its own.
    private func showGlass(_ drawing: Drawing, _ lines: [CGPath], in frame: CGRect) {
        guard !lines.isEmpty, #available(macOS 26.0, *) else {
            glassView?.removeFromSuperview()
            glassView = nil
            return
        }
        // The image has y up, a SwiftUI shape y down.
        var flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: frame.height)
        func turned(_ path: CGPath) -> Path { Path(path.copy(using: &flip) ?? path) }
        let text = Drawing.joined(lines)
        let glass = DesktopClockGlass(
            text: turned(text), lines: lines.map(turned),
            light: drawing.light(on: text).map {
                .init(path: turned($0.path), color: Color(white: $0.white, opacity: $0.opacity))
            },
            size: frame.size)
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
    /// behind it is recomputed per frame. Glass: a softer shadow round the
    /// outlines of the time and the date, and nothing inside them.
    static func image(for content: Content) -> NSImage {
        Drawing(content).image()
    }

    /// The outlines of the glass style's text in the image's coordinates
    /// (y up): the time and, with a date, the date under it.
    static func outlines(for content: Content) -> [CGPath] {
        Drawing(content).outlines()
    }

    /// The light the glass style draws on its text.
    static func light(for content: Content) -> [Light] {
        let drawing = Drawing(content)
        return drawing.light(on: Drawing.joined(drawing.outlines()))
    }

    /// A time's or a date's width in the clock's fonts.
    static func width(of text: String, _ field: DesktopClockFormat.Field, fontSize: CGFloat,
                      glass: Bool = false) -> CGFloat {
        let font = field == .time ? timeFont(fontSize, glass: glass) : dateFont(fontSize, glass: glass)
        return NSAttributedString(string: text, attributes: [.font: font]).size().width
    }

    private static func timeFont(_ fontSize: CGFloat, glass: Bool) -> NSFont {
        glass ? glassFont(fontSize, weight: .heavy) : .monospacedDigitSystemFont(ofSize: fontSize, weight: .medium)
    }

    /// Monospaced digits here too, so no day of the month is wider than another.
    private static func dateFont(_ fontSize: CGFloat, glass: Bool) -> NSFont {
        let size = (fontSize * 0.3).rounded()
        return glass ? glassFont(size, weight: .bold) : .monospacedDigitSystemFont(ofSize: size, weight: .medium)
    }

    /// Glass text is heavy and round: thin strokes hold little glass, and
    /// round ones catch the light along their whole edge.
    private static func glassFont(_ size: CGFloat, weight: NSFont.Weight) -> NSFont {
        let plain = NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
        guard let round = NSFont.systemFont(ofSize: size, weight: weight).fontDescriptor.withDesign(.rounded) else {
            return plain
        }
        let digits = round.addingAttributes([.featureSettings: [[
            NSFontDescriptor.FeatureKey.typeIdentifier: kNumberSpacingType,
            NSFontDescriptor.FeatureKey.selectorIdentifier: kMonospacedNumbersSelector,
        ]]])
        return NSFont(descriptor: digits, size: size) ?? plain
    }

    /// What a content's image holds and where: one measure for the image and
    /// for the glass text over it.
    private struct Drawing {
        let content: Content
        private let shadow = NSShadow()
        private let timeFont: NSFont
        private let dateFont: NSFont
        private let time: NSAttributedString
        private let date: NSAttributedString?
        private let timeSize: NSSize
        private let dateSize: NSSize
        private let padding: CGFloat
        let size: NSSize

        init(_ content: Content) {
            self.content = content
            if content.glass {
                // Glass stands off the wallpaper: a softer shadow that falls further.
                shadow.shadowColor = NSColor.black.withAlphaComponent(0.4)
                shadow.shadowBlurRadius = max(2, (content.fontSize * 0.07).rounded())
                shadow.shadowOffset = NSSize(width: 0, height: -max(1, (content.fontSize * 0.03).rounded()))
            } else {
                shadow.shadowColor = NSColor.black.withAlphaComponent(0.6)
                shadow.shadowBlurRadius = max(2, (content.fontSize * 0.06).rounded())
                shadow.shadowOffset = NSSize(width: 0, height: -max(1, (content.fontSize * 0.015).rounded()))
            }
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
            let timeFont = DesktopClockView.timeFont(content.fontSize, glass: content.glass)
            let dateFont = DesktopClockView.dateFont(content.fontSize, glass: content.glass)
            self.timeFont = timeFont
            self.dateFont = dateFont
            time = NSAttributedString(string: content.time, attributes: attributes(font: timeFont))
            date = content.date.map { NSAttributedString(string: $0, attributes: attributes(font: dateFont)) }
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

        /// The date's line at the bottom of the image, inside the padding.
        private var dateRect: NSRect {
            let inner = NSRect(origin: .zero, size: size).insetBy(dx: padding, dy: padding)
            return NSRect(x: inner.minX, y: inner.minY, width: inner.width, height: ceil(dateSize.height))
        }

        /// The glass style's image is the shadow round `text`, the joined
        /// outlines of its lines; they are worked out when it is drawn if
        /// none are given.
        func image(round text: CGPath? = nil) -> NSImage {
            NSImage(size: size, flipped: false) { rect in
                if content.backdrop {
                    NSColor.black.withAlphaComponent(0.7).setFill()
                    let radius = content.fontSize * 0.2
                    NSBezierPath(roundedRect: rect.insetBy(dx: shadow.shadowBlurRadius, dy: shadow.shadowBlurRadius),
                                 xRadius: radius, yRadius: radius).fill()
                }
                if content.glass {
                    drawShadow(round: text ?? Drawing.joined(outlines()))
                } else {
                    time.draw(in: timeRect)
                    date?.draw(in: dateRect)
                }
                return true
            }
        }

        /// The shadow round the glass text and nothing inside it, where the
        /// glass is: it keeps the text apart from a light wallpaper. The
        /// text is drawn with its shadow and then taken out again.
        private func drawShadow(round text: CGPath) {
            guard let context = NSGraphicsContext.current?.cgContext else { return }
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            context.saveGState()
            shadow.set()
            context.addPath(text)
            context.setFillColor(NSColor.black.cgColor)
            context.fillPath()
            context.restoreGState()
            context.setBlendMode(.clear)
            context.addPath(text)
            context.fillPath()
            context.setBlendMode(.normal)
            context.endTransparencyLayer()
        }

        /// One path of several lines' outlines.
        static func joined(_ lines: [CGPath]) -> CGPath {
            let all = CGMutablePath()
            lines.forEach { all.addPath($0) }
            return all
        }

        /// The outlines of the time and, with a date, of the date, each where
        /// the clock's box has its line and on the side the position asks for.
        func outlines() -> [CGPath] {
            var lines = [outline(of: content.time, font: timeFont, in: timeRect)]
            if let date = content.date { lines.append(outline(of: date, font: dateFont, in: dateRect)) }
            return lines
        }

        /// The light on glass text with these outlines: a thin rim all
        /// round, a bright line on the edges that face the light from the
        /// top left, a softer glow inside it, a fainter line on the far
        /// edges and a little shade beside it. Each piece is a part of the
        /// outlines themselves, so it scales with them and needs no bitmap.
        func light(on text: CGPath) -> [Light] {
            let step = max(0.75, content.fontSize * 0.011)
            func edge(_ x: CGFloat, _ y: CGFloat) -> CGPath {
                var move = CGAffineTransform(translationX: x * step, y: y * step)
                guard let moved = text.copy(using: &move) else { return CGMutablePath() }
                return text.subtracting(moved)
            }
            let rim = text.intersection(text.copy(strokingWithWidth: max(1, step), lineCap: .butt, lineJoin: .round,
                                                  miterLimit: 4))
            return [
                Light(path: edge(-2.6, 2.6), white: 0, opacity: 0.14),
                Light(path: edge(2.4, -2.4), white: 1, opacity: 0.20),
                Light(path: edge(1, -1), white: 1, opacity: 0.80),
                Light(path: edge(-0.8, 0.8), white: 1, opacity: 0.45),
                Light(path: rim, white: 1, opacity: 0.22),
            ]
        }

        /// A line's outlines on the baseline the clock's text has in `box`.
        /// Glyphs may overlap: everything that uses them fills by winding.
        private func outline(of text: String, font: NSFont, in box: NSRect) -> CGPath {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
            var ascent: CGFloat = 0
            let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, nil, nil))
            let x: CGFloat
            switch content.position {
            case .topLeading, .bottomLeading: x = box.minX
            case .topCenter, .center, .bottomCenter: x = box.midX - width / 2
            case .bottomTrailing: x = box.maxX - width
            }
            let baseline = CGPoint(x: x, y: box.maxY - ascent)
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
