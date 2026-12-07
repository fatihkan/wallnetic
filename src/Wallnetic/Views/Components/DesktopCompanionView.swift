import AppKit

/// The companion drawn in a display's wallpaper window (#370): above the
/// video and its effects, below the clock, the desktop icons and every
/// window. It is decoration: click-through and not an accessibility element.
///
/// The view places the character and passes on what it is told. It reads no
/// input and holds no timer.
final class DesktopCompanionView: NSView {
    struct Content: Equatable {
        var character = DesktopCompanionSettings.Character.peekingCat
        /// The character's width in points.
        var width: CGFloat
        /// The peeking cat: the middle of its bottom edge, in window
        /// coordinates. The walking cat: the height of its ground; where it
        /// is along the ground is its walker's business.
        var base: CGPoint
        var scale: CGFloat
        var coat: DesktopCompanionSettings.Coat
    }

    /// The peeking cat (#370) and the walking cat (#371). Only the chosen
    /// one is drawn; the other stays an empty, hidden layer.
    let cat = PeekingCatLayer()
    let walker = WalkingCatLayer()
    private(set) var content: Content?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.addSublayer(cat)
        layer?.addSublayer(walker)
        walker.isHidden = true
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
            switch next.character {
            case .peekingCat:
                cat.build(width: next.width, scale: next.scale, palette: next.coat.palette)
                cat.position = next.base
            case .walkingCat:
                walker.build(width: next.width, scale: next.scale, palette: next.coat.palette)
                walker.position.y = next.base.y
            }
            cat.isHidden = next.character != .peekingCat
            walker.isHidden = next.character != .walkingCat
            CATransaction.commit()
        }
        if isHidden { isHidden = false }
    }

    func hide() {
        if !isHidden { isHidden = true }
    }

    /// One blink of the character that is shown.
    func blink() {
        switch content?.character {
        case .peekingCat: cat.blink()
        case .walkingCat: walker.blink()
        case nil: break
        }
    }

    /// Turns the peeking cat's eyes to a point in window coordinates; nil
    /// looks ahead.
    func look(at point: CGPoint?) {
        cat.look(at: point.map { CGPoint(x: $0.x - cat.position.x, y: $0.y - cat.position.y) })
    }

    /// How far a point in window coordinates is from the middle of the
    /// peeking cat's head.
    func distanceFromHead(to point: CGPoint) -> CGFloat {
        let head = CGPoint(x: cat.position.x + cat.headCenter.x, y: cat.position.y + cat.headCenter.y)
        let dx = point.x - head.x, dy = point.y - head.y
        return (dx * dx + dy * dy).squareRoot()
    }
}

extension DesktopCompanionSettings.Coat {
    var palette: CompanionPalette {
        switch self {
        case .charcoal: return .charcoal
        case .ginger: return .ginger
        case .gray: return .gray
        case .cream: return .cream
        }
    }
}
