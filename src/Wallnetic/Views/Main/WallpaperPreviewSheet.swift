import SwiftUI
import AppKit

// MARK: - Model

/// State of one wallpaper preview (#349). Nothing here changes the desktop
/// until `apply` runs.
@MainActor
final class WallpaperPreviewModel: WallpaperStageModel {
    /// A draft: saved with the wallpaper only when it is applied.
    @Published var scaling: WallpaperScaling {
        didSet { stage?.setScaling(scaling) }
    }
    private let savedScaling: WallpaperScaling
    private let savedFraming: WallpaperFraming

    /// - Parameters:
    ///   - offersScaling: nil reads the renderer setting.
    ///   - savedScaling, savedFraming: nil reads the wallpaper's saved value.
    ///   - makeStage, cachedStill, loadStill, schedule: replaced in tests.
    init(wallpaper: Wallpaper, targets: [Target] = Target.current(),
         offersScaling: Bool? = nil, savedScaling: WallpaperScaling? = nil,
         savedFraming: WallpaperFraming? = nil,
         makeStage: @escaping StageFactory = WallpaperStageModel.defaultStage,
         cachedStill: StillCache = WallpaperStageModel.defaultCachedStill,
         loadStill: @escaping StillLoader = WallpaperStageModel.defaultStill,
         schedule: @escaping Scheduler = WallpaperStageModel.defaultScheduler) {
        let saved = savedScaling ?? WallpaperScalingStore.shared.scaling(for: wallpaper.url)
        self.savedScaling = saved
        self.savedFraming = savedFraming ?? WallpaperFramingStore.shared.framing(for: wallpaper.url)
        scaling = saved
        super.init(wallpaper: wallpaper, targets: targets, usesMetal: offersScaling, makeStage: makeStage,
                   cachedStill: cachedStill, loadStill: loadStill, schedule: schedule)
    }

    /// The Scaling choice needs the Metal renderer.
    var offersScaling: Bool { usesMetal }

    /// The scaling the stage draws with: the AVPlayer renderer always fills.
    override var stageScaling: WallpaperScaling { offersScaling ? scaling : .fill }
    override var stageFraming: WallpaperFraming { savedFraming }

    /// Saves the scaling draft and sets the wallpaper: on every display, or
    /// only on the previewed one, which leaves the others as they are.
    func apply(toAllDisplays: Bool, manager: WallpaperManager) {
        if scaling != savedScaling {
            WallpaperScalingStore.shared.setScaling(scaling, for: wallpaper.url)
        }
        if toAllDisplays {
            manager.setWallpaper(wallpaper)
        } else if let screen = NSScreen.screens.first(where: { $0.displayID == targetID }) {
            if manager.wallpaperMode != .different { manager.setWallpaperMode(.different) }
            manager.setWallpaper(wallpaper, for: screen)
        }
    }
}

// MARK: - Sheet

/// Try a wallpaper before it reaches the desktop (#349): it plays here with
/// its loop range, scaling, the current effects and the Desktop Clock, at
/// the chosen display's shape. Close leaves the desktop untouched.
struct WallpaperPreviewSheet: View {
    @StateObject private var model: WallpaperPreviewModel
    @EnvironmentObject private var wallpaperManager: WallpaperManager
    @ObservedObject private var themeManager = ThemeManager.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The room the stage has in the sheet.
    private static let stageBounds = CGSize(width: 720, height: 420)

    init(wallpaper: Wallpaper) {
        _model = StateObject(wrappedValue: WallpaperPreviewModel(wallpaper: wallpaper))
    }

    private var stageSize: CGSize {
        WallpaperPreviewLayout.stageSize(displaySize: model.target?.size ?? CGSize(width: 16, height: 9),
                                         fitting: Self.stageBounds)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.wallpaper.displayName)
                    .font(.headline)
                    .lineLimit(1)
                Text("A preview. Your desktop stays as it is until you apply.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            WallpaperStageView(model: model)
                .frame(width: stageSize.width, height: stageSize.height)
                .frame(maxWidth: .infinity)

            controls

            Divider()

            HStack(spacing: Space.xs) {
                Button("Close") { close() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                if model.targets.count > 1, let target = model.target {
                    Button("Apply to \(target.name)") { apply(toAllDisplays: false) }
                    Button("Apply to All Displays") { apply(toAllDisplays: true) }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button("Apply") { apply(toAllDisplays: true) }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(Space.lg)
        .frame(width: Self.stageBounds.width + Space.lg * 2)
        .preferredColorScheme(themeManager.appearanceMode.swiftUIColorScheme)
        .onAppear { model.start(autoplay: !reduceMotion) }
        .onDisappear { model.close() }
    }

    private var controls: some View {
        HStack(spacing: Space.md) {
            Button {
                model.togglePlayback()
            } label: {
                Label(model.isPlaying ? "Pause Preview" : "Play Preview",
                      systemImage: model.isPlaying ? "pause.fill" : "play.fill")
            }
            .keyboardShortcut(.space, modifiers: [])

            if model.targets.count > 1 {
                Picker("Display", selection: $model.targetID) {
                    ForEach(model.targets) { target in
                        Text(target.name).tag(target.id)
                    }
                }
                .frame(maxWidth: 240)
            }

            if model.offersScaling {
                Picker("Scaling", selection: $model.scaling) {
                    ForEach(WallpaperScaling.allCases) { scaling in
                        Text(scaling.title).tag(scaling)
                    }
                }
                .frame(maxWidth: 300)
            }

            Spacer(minLength: 0)
        }
    }

    private func apply(toAllDisplays: Bool) {
        model.apply(toAllDisplays: toAllDisplays, manager: wallpaperManager)
        close()
    }

    private func close() {
        model.close()
        dismiss()
    }
}
