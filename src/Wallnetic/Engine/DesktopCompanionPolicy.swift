import Foundation
import CoreGraphics

/// Pure rules for the desktop companion (#370). Like the clock, it reads
/// presented-frame flags and pause reasons as values and never changes
/// playback.
enum DesktopCompanionPolicy {
    enum State: Equatable {
        /// Not on screen.
        case hidden
        /// On screen, still, eyes closed. Nothing of the feature runs for it.
        case resting
        /// On screen and following the pointer.
        case active
    }

    /// What a display's companion does. It is hidden where the clock is
    /// hidden: without a frame to stand on, and while nothing can be seen
    /// (sleep, lock, screen saver). It follows playback otherwise: active
    /// while the wallpaper plays, resting while it is paused for any reason,
    /// so a pause also stops the companion's own work.
    static func state(enabled: Bool, hasPresentedFrame: Bool, reasons: [PlaybackPauseReason]) -> State {
        guard enabled, hasPresentedFrame, DesktopClockPolicy.sessionHidingReasons.isDisjoint(with: reasons) else {
            return .hidden
        }
        return reasons.isEmpty ? .active : .resting
    }
}

/// Where a companion stands in its display's wallpaper window (origin bottom
/// left).
enum DesktopCompanionLayout {
    /// Space from the side of the visible area, as a share of its width.
    static let marginFraction: CGFloat = 0.06
    /// A companion is never wider than this share of the visible width.
    static let maximumWidthFraction: CGFloat = 0.45

    /// The companion's width: a share of the visible height, so that it
    /// looks the same size on wide and on narrow displays.
    static func width(_ size: DesktopCompanionSettings.Size, in visible: CGRect) -> CGFloat {
        let width = visible.height * CGFloat(size.widthFraction)
        return max(1, min(width, visible.width * maximumWidthFraction)).rounded()
    }

    /// The middle of the companion's bottom edge.
    ///
    /// In a corner it stands on the display's own bottom edge, beside a Dock
    /// that is there. In the middle it stands on the visible area's bottom
    /// edge: on top of the Dock when the Dock is at the bottom, and on the
    /// display's edge otherwise.
    static func base(width: CGFloat, position: DesktopCompanionSettings.Position, visible: CGRect) -> CGPoint {
        let margin = (visible.width * marginFraction).rounded()
        let half = width / 2
        let x: CGFloat
        switch position {
        case .bottomLeading: x = visible.minX + margin + half
        case .bottomCenter: x = visible.midX
        case .bottomTrailing: x = visible.maxX - margin - half
        }
        let clampedX = min(max(x, visible.minX + half), max(visible.minX + half, visible.maxX - half))
        return CGPoint(x: clampedX.rounded(), y: position == .bottomCenter ? max(0, visible.minY).rounded() : 0)
    }
}

/// Where a pupil sits in its eye when the eye looks at a point.
enum CompanionGaze {
    /// The pupil's offset from the middle of its eye: toward `point`, by the
    /// whole `reach` when the point is `falloff` away or farther, and by less
    /// when it is nearer, so the eyes settle as the pointer comes close.
    static func offset(toward point: CGPoint, from eye: CGPoint, reach: CGSize, falloff: CGFloat) -> CGSize {
        let dx = point.x - eye.x, dy = point.y - eye.y
        let distance = (dx * dx + dy * dy).squareRoot()
        guard distance > 0, falloff > 0 else { return .zero }
        // Eased: most of the movement happens while the pointer is near.
        let amount = sin(min(1, distance / falloff) * .pi / 2)
        return CGSize(width: dx / distance * reach.width * amount, height: dy / distance * reach.height * amount)
    }
}
