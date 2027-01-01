import SwiftUI
import AppKit

/// A wallpaper playing in a sheet, in the shape of the model's display. Until
/// the first frame it shows a still, and it pauses while its window is hidden.
struct WallpaperStageView: View {
    @ObservedObject var model: WallpaperStageModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .fill(Color.black)
            if let stage = model.stage, let target = model.target {
                PreviewStageHost(stage: stage, visibleFraction: target.visibleFraction, scale: target.scale)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            }
            // Until the video's first frame the renderer is black: cover it
            // with a still drawn the same way, then fade to the video. The
            // z-index keeps the leaving still above the stage while it
            // fades; without it a ZStack moves a removed view to the back.
            if !model.hasFirstFrame {
                if let still = model.still {
                    WallpaperStill(image: still, scaling: model.stageScaling, framing: model.stageFraming)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                        .transition(.opacity)
                        .zIndex(1)
                } else {
                    ProgressView().controlSize(.small)
                        .zIndex(1)
                }
            }
        }
        // The renderer reports its first frame a frame or two before it is
        // on screen. Easing in keeps the still opaque over that gap.
        .animation(reduceMotion ? nil : .easeIn(duration: 0.25), value: model.hasFirstFrame)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.target.map {
            String(localized: "Preview of \(model.wallpaper.displayName) on \($0.name)")
        } ?? String(localized: "Preview of \(model.wallpaper.displayName)"))
        .accessibilityValue(model.isPlaying ? "Playing" : "Paused")
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didHideNotification)) { _ in
            model.suspend()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didUnhideNotification)) { _ in
            model.resume()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didMiniaturizeNotification)) { note in
            if (note.object as? NSWindow)?.attachedSheet != nil { model.suspend() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didDeminiaturizeNotification)) { note in
            if (note.object as? NSWindow)?.attachedSheet != nil { model.resume() }
        }
    }
}

// MARK: - Still

/// A still of the wallpaper, drawn the way the stage draws the video so the
/// change to the first frame does not jump (#395).
private struct WallpaperStill: View {
    let image: NSImage
    let scaling: WallpaperScaling
    let framing: WallpaperFraming

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                switch scaling {
                case .fill:
                    filling(proxy.size, framing: framing)
                case .fitBlurred:
                    // The renderer's backdrop: the same frame, blurred and
                    // dimmed to 55 %, with the whole frame over it. It does
                    // not use the framing (#419).
                    filling(proxy.size, framing: .standard)
                        .blur(radius: 24)
                        .overlay(Color.black.opacity(0.45))
                    picture
                        .aspectRatio(contentMode: .fit)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
    }

    private var picture: Image { Image(nsImage: image).resizable() }

    /// The whole picture, placed by the renderers' own geometry.
    private func filling(_ size: CGSize, framing: WallpaperFraming) -> some View {
        let shown = WallpaperAspectFill.textureRect(videoSize: image.size, viewSize: size, framing: framing)
        let frame = WallpaperAspectFill.layerFrame(showing: shown, in: CGRect(origin: .zero, size: size))
        return picture
            .frame(width: frame.width, height: frame.height)
            // The layer's y axis points up, SwiftUI's down.
            .position(x: frame.midX, y: size.height - frame.midY)
            .frame(width: size.width, height: size.height)
            .clipped()
    }
}

// MARK: - Stage host

/// Hosts the stage's AppKit view and tells the stage its size after layout.
private struct PreviewStageHost: NSViewRepresentable {
    let stage: WallpaperPreviewStaging
    let visibleFraction: CGRect
    let scale: CGFloat

    func makeNSView(context: Context) -> HostView {
        let host = HostView()
        host.wantsLayer = true
        // The host has no size yet. Its `layout` sizes the stage; shrinking
        // the stage to nothing here would collapse the views inside it.
        stage.view.autoresizingMask = []
        host.addSubview(stage.view)
        return host
    }

    func updateNSView(_ host: HostView, context: Context) {
        host.onLayout = { [weak stage] size in
            stage?.layout(size: size, visibleFraction: visibleFraction, scale: scale)
        }
        host.needsLayout = true
    }

    final class HostView: NSView {
        var onLayout: ((CGSize) -> Void)?

        override func layout() {
            super.layout()
            guard bounds.width > 0, bounds.height > 0 else { return }
            subviews.forEach { $0.frame = bounds }
            onLayout?(bounds.size)
        }

        // The stage only shows; clicks belong to the sheet's controls.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
