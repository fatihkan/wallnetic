import AppKit

/// The companion drawn in a display's wallpaper window (#370): above the
/// video and its effects, below the clock, the desktop icons and every
/// window. It is decoration: click-through and not an accessibility element.
///
/// The view places the character and passes on what it is told. It reads no
/// input and holds no timer.
final class DesktopCompanionView: NSView {
    struct Content: Equatable {
        /// The character's width in points.
        var width: CGFloat
        /// The middle of its bottom edge, in window coordinates.
        var base: CGPoint
        var scale: CGFloat
        var coat: DesktopCompanionSettings.Coat
    }

    let cat = PeekingCatLayer()
    private(set) var content: Content?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.addSublayer(cat)
        setAccessibilityElement(false)
        isHidden = true
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func accessibilityChildren() -> [Any]? { [] }

    /// Shows the character, drawing it again only when `content` changed.
    func show(_ next: Content) {
        if next != content {
            content = next
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            cat.build(width: next.width, scale: next.scale, palette: next.coat.palette)
            cat.position = next.base
            CATransaction.commit()
        }
        if isHidden { isHidden = false }
    }

    func hide() {
        if !isHidden { isHidden = true }
    }

    /// Turns the eyes to a point in window coordinates; nil looks ahead.
    func look(at point: CGPoint?) {
        cat.look(at: point.map { CGPoint(x: $0.x - cat.position.x, y: $0.y - cat.position.y) })
    }

    /// How far a point in window coordinates is from the middle of the head.
    func distanceFromHead(to point: CGPoint) -> CGFloat {
        let head = CGPoint(x: cat.position.x + cat.headCenter.x, y: cat.position.y + cat.headCenter.y)
        let dx = point.x - head.x, dy = point.y - head.y
        return (dx * dx + dy * dy).squareRoot()
    }
}

extension DesktopCompanionSettings.Coat {
    var palette: PeekingCatLayer.Palette {
        switch self {
        case .charcoal: return .charcoal
        case .ginger: return .ginger
        case .gray: return .gray
        case .cream: return .cream
        }
    }
}
