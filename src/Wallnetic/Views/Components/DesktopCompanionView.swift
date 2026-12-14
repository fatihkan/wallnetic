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
    /// one has pictures; the other stays an empty, hidden layer.
    let cat: PeekingCatLayer
    let walker: WalkingCatLayer
    private(set) var content: Content?

    /// `frames` draws the cats' pictures; without it they stay empty.
    init(frame frameRect: NSRect, frames: CatFrameSource? = CatRenderer.shared) {
        cat = PeekingCatLayer(frames: frames)
        walker = WalkingCatLayer(frames: frames)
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

    /// Shows the character, asking for its pictures again only when
    /// `content` changed.
    func show(_ next: Content) {
        if next != content {
            content = next
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            // The cats are pictures: between two pixels they would blur.
            let scale = max(next.scale, 1)
            let base = CGPoint(x: (next.base.x * scale).rounded() / scale, y: (next.base.y * scale).rounded() / scale)
            switch next.character {
            case .peekingCat:
                walker.clear()
                cat.build(width: next.width, scale: next.scale, coat: next.coat)
                cat.position = base
            case .walkingCat:
                cat.clear()
                walker.build(width: next.width, scale: next.scale, coat: next.coat)
                walker.position.y = base.y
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
