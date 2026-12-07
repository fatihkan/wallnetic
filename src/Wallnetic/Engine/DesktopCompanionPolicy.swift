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

/// Where and when a walking companion goes (#371). Pure rules: the walker
/// supplies the time, the pointer and the randomness.
enum CompanionWalkRules {
    /// A walking cat's length as a share of the peeking cat's width for the
    /// same size setting: it shows its whole body.
    static let lengthFraction: CGFloat = 0.8
    /// Half of the room a cat needs around its middle, in cat lengths: its
    /// tail and its whiskers reach a little past half its length.
    static let halfRoom: CGFloat = 0.56
    /// The shortest walk, in cat lengths.
    static let minimumStride: CGFloat = 1
    /// The cat stops to look when the pointer is nearer to its middle than
    /// the first number of cat lengths, and walks on when it is farther than
    /// the second. The gap keeps it from starting and stopping at the border.
    static let pointerDistance: (near: CGFloat, far: CGFloat) = (0.9, 1.3)
    /// How often a walk ends with the cat sitting down.
    static let sitChance = 0.35
    /// Seconds the cat sits before it walks on.
    static let sitTime: ClosedRange<TimeInterval> = 4...9
    /// Seconds the cat looks at a pointer that stays near, before it loses
    /// interest.
    static let watchTime: ClosedRange<TimeInterval> = 5...10
    /// Seconds the cat waits before it walks on: after waking, at the end
    /// of a walk it does not sit down after, and after the pointer has left.
    static let pauseTime: ClosedRange<TimeInterval> = 0.6...1.6

    /// Where the middle of the cat can be along the bottom of its window:
    /// inside the visible width, so beside a Dock at the side and never past
    /// the display's edge. On a display too narrow to walk on, one point.
    static func range(length: CGFloat, visible: CGRect) -> ClosedRange<CGFloat> {
        let room = (length * halfRoom).rounded(.up)
        let lower = visible.minX + room, upper = visible.maxX - room
        guard lower < upper else { return visible.midX...visible.midX }
        return lower...upper
    }

    /// Where the next walk from `x` ends: at `pick`, a point chosen in the
    /// range, or at the range's farther end when `pick` is too near to be a
    /// walk. Nil when the range has no room for a walk.
    static func target(from x: CGFloat, in range: ClosedRange<CGFloat>, length: CGFloat, pick: CGFloat) -> CGFloat? {
        let stride = minimumStride * length
        guard range.upperBound - range.lowerBound >= stride else { return nil }
        let pick = min(max(pick, range.lowerBound), range.upperBound)
        if abs(pick - x) >= stride { return pick }
        return x - range.lowerBound > range.upperBound - x ? range.lowerBound : range.upperBound
    }

    /// Seconds a walk takes at the cat's pace.
    static func duration(from: CGFloat, to: CGFloat, length: CGFloat, speed: CGFloat) -> TimeInterval {
        guard length > 0, speed > 0 else { return 0 }
        return TimeInterval(abs(to - from) / (length * speed))
    }

    /// Where a walk at an even pace is after `elapsed` seconds.
    static func position(from: CGFloat, to: CGFloat, duration: TimeInterval, elapsed: TimeInterval) -> CGFloat {
        guard duration > 0 else { return to }
        return from + (to - from) * CGFloat(min(1, max(0, elapsed / duration)))
    }

    /// Points by which the drawn place may run ahead of the time.
    static let drawnSlack: CGFloat = 2

    /// Where a walking cat is: where it is drawn, as long as that lies on
    /// the part of the walk that the time has covered, from `from` to
    /// `expected`. A layer asked just after its walk began answers with the
    /// walk's end, and the cat is not there.
    static func position(drawn: CGFloat?, from: CGFloat, expected: CGFloat) -> CGFloat {
        guard let drawn else { return expected }
        let covered = (min(from, expected) - drawnSlack)...(max(from, expected) + drawnSlack)
        return covered.contains(drawn) ? drawn : expected
    }

    /// How far a point is from the middle of a cat that stands at `x` on
    /// `ground`, with its middle `height` above the ground.
    static func distance(from point: CGPoint, toCatAt x: CGFloat, ground: CGFloat, height: CGFloat) -> CGFloat {
        let dx = point.x - x, dy = point.y - (ground + height)
        return (dx * dx + dy * dy).squareRoot()
    }

    /// Where a walk from `x` toward `target` stops for a pointer that lies
    /// in its way: the first point from which the pointer is near. Nil when
    /// the walk passes the pointer at a distance, or leads away from it.
    static func stop(for pointer: CGPoint, from x: CGFloat, to target: CGFloat, ground: CGFloat, height: CGFloat,
                     length: CGFloat) -> CGFloat? {
        let near = pointerDistance.near * length
        let dy = pointer.y - (ground + height)
        guard abs(dy) < near, target != x else { return nil }
        // A little inside the border, so that the cat is near when it arrives.
        let reach = (near * near - dy * dy).squareRoot() * 0.85
        let direction: CGFloat = target > x ? 1 : -1
        let stop = pointer.x - direction * reach
        guard (stop - x) * direction > 0, (target - stop) * direction > 0 else { return nil }
        return stop
    }
}
