import SwiftUI

/// The desktop clock's text as Liquid Glass (macOS 26 and later): the
/// outlines of the time and the date are one glass shape, and the system
/// draws it over whatever the wallpaper shows beneath. The app draws nothing
/// per frame for it; the window server composes the glass with the video.
///
/// The glass is clear, so the wallpaper shows through the text, and it is
/// always the dark kind: the light kind lays a white veil over the wallpaper,
/// which turns to flat grey on a dark one. Over it lies the light a piece of
/// glass catches: a little from above in its body and bright lines on its
/// edges. That light is still shapes cut from the outlines, drawn once.
/// Nothing here animates or takes clicks or accessibility focus.
@available(macOS 26.0, *)
struct DesktopClockGlass: View {
    /// A piece of the light on the glass, y down, in a box of `size`.
    struct Light {
        var path: Path
        var color: Color
    }

    /// The outlines of all the text, y down, in a box of `size`.
    var text: Path
    /// The same outlines line by line: the time, then the date.
    var lines: [Path]
    var light: [Light]
    var size: CGSize

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
                .frame(width: size.width, height: size.height)
                .glassEffect(.clear, in: Outlines(path: text))
                .glassEffectTransition(.identity)
                .environment(\.colorScheme, .dark)
            // Each line is lit from above on its own.
            ForEach(lines.indices, id: \.self) { index in
                let box = lines[index].boundingRect
                lines[index].fill(LinearGradient(
                    colors: [.white.opacity(0.3), .white.opacity(0.045)],
                    startPoint: UnitPoint(x: 0.5, y: box.minY / max(1, size.height)),
                    endPoint: UnitPoint(x: 0.5, y: box.maxY / max(1, size.height))))
            }
            ForEach(light.indices, id: \.self) { index in
                light[index].path.fill(light[index].color)
            }
        }
        .frame(width: size.width, height: size.height)
        .transaction { $0.animation = nil }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private struct Outlines: Shape {
        let path: Path

        func path(in rect: CGRect) -> Path { path }
    }
}
