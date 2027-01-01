import SwiftUI

/// Chooses which part of a wallpaper stays on screen in Fill (#419). The video
/// plays here with the draft; Save stores it, Cancel leaves the desktop and
/// the saved framing as they are.
struct WallpaperFramingSheet: View {
    @StateObject private var model: WallpaperFramingModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var isDragging = false
    @GestureState private var isPinching = false

    /// The room the stage has in the sheet.
    private static let stageBounds = CGSize(width: 640, height: 360)

    init(wallpaper: Wallpaper) {
        _model = StateObject(wrappedValue: WallpaperFramingModel(wallpaper: wallpaper))
    }

    private var stageSize: CGSize {
        WallpaperPreviewLayout.stageSize(displaySize: model.target?.size ?? CGSize(width: 16, height: 9),
                                         fitting: Self.stageBounds)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Adjust Framing").font(.headline)
                Text(model.wallpaper.displayName)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            if case .failed(let reason) = model.state {
                warning(reason)
            } else {
                editor
            }
            if let error = model.error { warning(error) }

            Divider()

            HStack(spacing: Space.xs) {
                Button("Reset") { model.reset() }
                    .disabled(!model.canReset)
                Spacer()
                Button("Cancel") { close() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") { if model.save() { close() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.state != .ready)
            }
        }
        .padding(Space.lg)
        .frame(width: Self.stageBounds.width + Space.lg * 2)
        .onAppear { model.start(autoplay: !reduceMotion) }
        .task { await model.load() }
        .onDisappear { model.close() }
    }

    @ViewBuilder
    private var editor: some View {
        WallpaperStageView(model: model)
            .frame(width: stageSize.width, height: stageSize.height)
            .contentShape(Rectangle())
            .gesture(drag.simultaneously(with: pinch))
            .onChange(of: isDragging) { if !$0 { model.endDrag() } }
            .onChange(of: isPinching) { if !$0 { model.endPinch() } }
            .frame(maxWidth: .infinity)

        HStack(spacing: Space.md) {
            Button {
                model.togglePlayback()
            } label: {
                Label(model.isPlaying ? "Pause Preview" : "Play Preview",
                      systemImage: model.isPlaying ? "pause.fill" : "play.fill")
            }
            if model.targets.count > 1 {
                Picker("Display", selection: $model.targetID) {
                    ForEach(model.targets) { target in
                        Text(target.name).tag(target.id)
                    }
                }
                .frame(maxWidth: 280)
            }
            Spacer(minLength: 0)
        }

        Grid(alignment: .leading, horizontalSpacing: Space.sm, verticalSpacing: Space.xs) {
            sliderRow(String(localized: "Zoom"), value: model.draft.zoom, in: WallpaperFraming.zoomRange,
                      text: model.draft.zoom.formatted(.number.precision(.fractionLength(2))) + "×",
                      isEnabled: model.state == .ready) { model.setZoom($0) }
            positionRow(String(localized: "Horizontal Position"), .horizontal)
            positionRow(String(localized: "Vertical Position"), .vertical)
        }

        Text("Drag the picture to move it, or pinch to zoom. The framing is used on every display. The video file is not changed.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func positionRow(_ title: String, _ axis: WallpaperFramingModel.Axis) -> some View {
        let position = model.position(axis)
        return sliderRow(title, value: position, in: 0...1,
                         text: position.formatted(.percent.precision(.fractionLength(0))),
                         isEnabled: model.canMove(axis)) { model.setPosition($0, axis) }
    }

    private func sliderRow(_ title: String, value: Double, in range: ClosedRange<Double>, text: String,
                           isEnabled: Bool, set: @escaping (Double) -> Void) -> some View {
        GridRow {
            Text(title).accessibilityHidden(true)
            Slider(value: Binding(get: { value }, set: set), in: range)
                .disabled(!isEnabled)
                .accessibilityLabel(title)
                .accessibilityValue(text)
            Text(text)
                .monospacedDigit()
                .foregroundStyle(isEnabled ? .primary : .secondary)
                .frame(width: 56, alignment: .trailing)
                .accessibilityHidden(true)
        }
    }

    private func warning(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .font(.callout)
            .foregroundColor(.orange)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isDragging) { _, isDragging, _ in isDragging = true }
            .onChanged { model.drag(to: $0.translation, stageSize: stageSize) }
    }

    private var pinch: some Gesture {
        MagnificationGesture()
            .updating($isPinching) { _, isPinching, _ in isPinching = true }
            .onChanged { model.pinch(to: $0) }
    }

    private func close() {
        model.close()
        dismiss()
    }
}
