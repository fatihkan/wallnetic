import SwiftUI

/// The desktop clock's digits as Liquid Glass (macOS 26 and later): the
/// outlines of the time are one glass shape, and the system draws it over
/// whatever the wallpaper shows beneath. The app draws nothing per frame for
/// it; the window server composes the glass with the video.
///
/// It is always light glass, like the plain clock's white digits, and it
/// neither animates nor takes clicks or accessibility focus.
@available(macOS 26.0, *)
struct DesktopClockGlass: View {
    /// The digits' outlines, y down, in a box of `size`.
    var digits: Path
    var size: CGSize

    var body: some View {
        Color.clear
            .frame(width: size.width, height: size.height)
            .glassEffect(.regular, in: Outlines(path: digits))
            .glassEffectTransition(.identity)
            .transaction { $0.animation = nil }
            .environment(\.colorScheme, .light)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private struct Outlines: Shape {
        let path: Path

        func path(in rect: CGRect) -> Path { path }
    }
}
