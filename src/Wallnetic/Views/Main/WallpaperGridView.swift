import SwiftUI

/// Grid filter mode
enum GridFilter: String {
    case all, favorites, recent
}

struct WallpaperGridView: View {
    @EnvironmentObject var wallpaperManager: WallpaperManager
    @Binding var selectedWallpaper: Wallpaper?
    let searchText: String
    var filter: GridFilter = .all
    @State private var previewWallpaper: Wallpaper?
    @State private var optimizingWallpaper: Wallpaper?
    @State private var trimmingWallpaper: Wallpaper?
    @State private var framingWallpaper: Wallpaper?
    @State private var renamingWallpaper: Wallpaper?
    @State private var renameText: String = ""

    private let columns = [
        GridItem(.adaptive(minimum: 200, maximum: 300), spacing: 16)
    ]

    var filteredWallpapers: [Wallpaper] {
        var wallpapers = wallpaperManager.wallpapers

        switch filter {
        case .all:
            break
        case .favorites:
            wallpapers = wallpapers.filter { $0.isFavorite }
        case .recent:
            let oneWeekAgo = Date().addingTimeInterval(-7 * 24 * 60 * 60)
            wallpapers = wallpapers
                .filter { $0.dateAdded > oneWeekAgo }
                .sorted { $0.dateAdded > $1.dateAdded }
        }

        if !searchText.isEmpty {
            wallpapers = wallpapers.filter {
                $0.displayName.localizedCaseInsensitiveContains(searchText)
            }
        }

        return wallpapers
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(Array(filteredWallpapers.enumerated()), id: \.element.id) { index, wallpaper in
                        WallpaperCard(
                            wallpaper: wallpaper,
                            isSelected: selectedWallpaper?.id == wallpaper.id
                        )
                        .onTapGesture {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                selectedWallpaper = wallpaper
                            }
                        }
                        .onTapGesture(count: 2) {
                            wallpaperManager.setWallpaper(wallpaper)
                        }
                        .contextMenu {
                            WallpaperContextMenu(
                                wallpaper: wallpaper,
                                onPreview: {
                                    withAnimation { previewWallpaper = wallpaper }
                                },
                                onOptimize: { optimizingWallpaper = wallpaper },
                                onTrim: { trimmingWallpaper = wallpaper },
                                onAdjustFraming: { framingWallpaper = wallpaper },
                                onRename: {
                                    renameText = wallpaper.displayName
                                    renamingWallpaper = wallpaper
                                }
                            )
                        }
                        .transition(.opacity.combined(with: .scale(scale: 0.95)))
                    }
                }
                .padding()
                .animation(.easeInOut(duration: 0.3), value: filteredWallpapers.map(\.id))
            }
            .background(Color(nsColor: .controlBackgroundColor))

            // Bottom bar with selected wallpaper info
            if let selected = selectedWallpaper {
                SelectedWallpaperBar(wallpaper: selected)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: selectedWallpaper?.id)
        .overlay {
            if let preview = previewWallpaper {
                VideoPreviewView(
                    wallpaper: preview,
                    onApply: {
                        wallpaperManager.setWallpaper(preview)
                    },
                    onDismiss: {
                        withAnimation(.easeOut(duration: 0.2)) {
                            previewWallpaper = nil
                        }
                    }
                )
                .transition(.opacity)
            }
        }
        .sheet(item: $optimizingWallpaper) { VideoOptimizationSheet(wallpaper: $0) }
        .sheet(item: $trimmingWallpaper) { VideoTrimSheet(wallpaper: $0) }
        .sheet(item: $framingWallpaper) { WallpaperFramingSheet(wallpaper: $0) }
        .sheet(item: $renamingWallpaper) { wallpaper in
            RenameWallpaperSheet(
                wallpaper: wallpaper,
                title: $renameText,
                onSave: { newTitle in
                    wallpaperManager.renameWallpaper(wallpaper, to: newTitle)
                    renamingWallpaper = nil
                },
                onCancel: { renamingWallpaper = nil }
            )
        }
        .modifier(KeyPressModifier(
            onSpace: {
                if let selected = selectedWallpaper {
                    withAnimation(.easeIn(duration: 0.2)) { previewWallpaper = selected }
                }
            },
            onEscape: {
                if previewWallpaper != nil {
                    withAnimation(.easeOut(duration: 0.2)) { previewWallpaper = nil }
                }
            },
            onReturn: {
                if let preview = previewWallpaper {
                    wallpaperManager.setWallpaper(preview)
                    withAnimation { previewWallpaper = nil }
                } else if let selected = selectedWallpaper {
                    wallpaperManager.setWallpaper(selected)
                }
            }
        ))
    }
}

// MARK: - Wallpaper Card

struct WallpaperCard: View {
    let wallpaper: Wallpaper
    let isSelected: Bool
    @ObservedObject private var trims = PlaybackTrimStore.shared
    @State private var thumbnail: NSImage?
    @State private var isHovering = false
    @State private var isFlipped = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Thumbnail with flip
            ZStack {
                if !isFlipped {
                    // Front: thumbnail
                    frontView
                } else {
                    // Back: metadata
                    backView
                }
            }
            .rotation3DEffect(.degrees(isFlipped ? 180 : 0), axis: (x: 0, y: 1, z: 0))
            .animation(Anim.gentle, value: isFlipped)
            .cornerRadius(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 3)
            )

            // Info
            VStack(alignment: .leading, spacing: 2) {
                Text(wallpaper.displayName)
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .lineLimit(1)

                Text("\(wallpaper.formattedResolution) • \(wallpaper.formattedFileSize)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .scaleEffect(isHovering ? 1.03 : 1.0)
        .shadow(color: .black.opacity(isHovering ? 0.2 : 0), radius: 8, y: 4)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.2)) {
                isHovering = hovering
            }
            // Auto-unflip when mouse leaves
            if !hovering && isFlipped {
                withAnimation(Anim.gentle) { isFlipped = false }
            }
        }
        .task {
            thumbnail = await wallpaper.generateThumbnail()?.image
        }
    }

    // MARK: - Front View

    private var frontView: some View {
        ZStack {
            if let thumbnail = thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .aspectRatio(16/9, contentMode: .fill)
                    .clipped()
            } else {
                Rectangle()
                    .fill(Color.gray.opacity(0.3))
                    .aspectRatio(16/9, contentMode: .fit)
                    .overlay { ProgressView() }
            }

            // Duration badge
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    durationBadge
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.ultraThinMaterial)
                        .cornerRadius(4)
                        .padding(8)
                }
            }

            // Hover overlay
            if isHovering {
                Color.black.opacity(0.3)

                HStack(spacing: 16) {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 44))
                        .foregroundColor(.white)

                    // Flip button
                    Button {
                        withAnimation(Anim.gentle) { isFlipped = true }
                    } label: {
                        Image(systemName: "info.circle.fill")
                            .font(.system(size: 22))
                            .foregroundColor(.white.opacity(0.7))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Back View (metadata)

    private var backView: some View {
        ZStack {
            Rectangle()
                .fill(Surface.glassProminent)
                .aspectRatio(16/9, contentMode: .fit)

            VStack(alignment: .leading, spacing: 8) {
                Text(wallpaper.displayName)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.primary)
                    .lineLimit(2)

                Divider().background(Surface.hairline)

                metadataRow(String(localized: "Resolution"), value: wallpaper.formattedResolution)
                metadataRow(String(localized: "Duration"), value: LoopRangeStatus.durationText(loopStatus, duration: wallpaper.duration))
                if loopStatus == .notApplied {
                    metadataRow(String(localized: "Loop"), value: String(localized: "Trim not applied"))
                }
                metadataRow(String(localized: "File Size"), value: wallpaper.formattedFileSize)
                metadataRow(String(localized: "Added"), value: wallpaper.dateAdded.formatted(.dateTime.month().day().year()))

                if wallpaper.isFavorite {
                    HStack(spacing: 4) {
                        Image(systemName: "heart.fill")
                            .foregroundColor(.pink)
                        Text("Favorite")
                            .foregroundColor(.pink)
                    }
                    .font(.system(size: 10))
                }
            }
            .padding(12)
            .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
        }
    }

    private var loopStatus: LoopRangeStatus {
        LoopRangeStatus(trim: trims.trim(for: wallpaper.url), fileAt: wallpaper.url, duration: wallpaper.duration,
                        unbuilt: trims.isUnbuilt(wallpaper.url))
    }

    /// Trimmed items show the loop length with scissors; a range that cannot
    /// apply says so, because the full video plays instead.
    @ViewBuilder private var durationBadge: some View {
        switch loopStatus {
        case .none:
            Text(wallpaper.formattedDuration)
        case .applied:
            Label(loopStatus.loopLengthText ?? "", systemImage: "scissors")
                .accessibilityLabel("Trimmed loop, \(LoopRangeStatus.durationText(loopStatus, duration: wallpaper.duration))")
        case .notApplied:
            Label("Trim not applied", systemImage: "exclamationmark.triangle")
                .foregroundColor(.orange)
                .accessibilityLabel("Trim not applied, the full video plays")
        }
    }

    private func metadataRow(_ label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 10))
                .foregroundColor(.primary.opacity(0.55))
            Spacer()
            Text(value)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundColor(.primary.opacity(0.85))
        }
    }
}

// MARK: - Context Menu

@MainActor
struct WallpaperContextMenu: View {
    @EnvironmentObject var wallpaperManager: WallpaperManager
    let wallpaper: Wallpaper
    @ObservedObject private var optimizedCopies = OptimizedCopyStore.shared
    @ObservedObject private var trims = PlaybackTrimStore.shared
    @ObservedObject private var scalings = WallpaperScalingStore.shared
    @ObservedObject private var spaceManager = SpaceWallpaperManager.shared
    var onPreview: (() -> Void)? = nil
    var onOptimize: (() -> Void)? = nil
    var onTrim: (() -> Void)? = nil
    var onAdjustFraming: (() -> Void)? = nil
    var onRename: (() -> Void)? = nil

    var body: some View {
        Button {
            wallpaperManager.setWallpaper(wallpaper)
        } label: {
            Label("Set as Wallpaper", systemImage: "photo.on.rectangle")
        }

        if let onPreview = onPreview {
            Button {
                onPreview()
            } label: {
                Label("Preview…", systemImage: "eye")
            }
        }

        Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) {
                wallpaperManager.toggleFavorite(wallpaper)
            }
        } label: {
            Label(
                wallpaper.isFavorite ? "Remove from Favorites" : "Add to Favorites",
                systemImage: wallpaper.isFavorite ? "heart.fill" : "heart"
            )
        }

        if let onRename = onRename {
            Button {
                onRename()
            } label: {
                Label("Rename", systemImage: "pencil")
            }
        }

        if let onOptimize {
            Button(action: onOptimize) { Label("Create Optimized Copy…", systemImage: "arrow.down.right.and.arrow.up.left") }
        }
        if let onTrim {
            if trims.trim(for: wallpaper.url) == nil {
                Button(action: onTrim) { Label("Trim…", systemImage: "scissors") }
            } else {
                Button(action: onTrim) { Label("Edit Trim…", systemImage: "scissors") }
                Button {
                    do {
                        try trims.setTrim(nil, for: wallpaper.url)
                    } catch {
                        Log.app.error("Could not remove loop range: \(error.localizedDescription, privacy: .public)")
                    }
                } label: { Label("Remove Trim", systemImage: "arrow.uturn.backward") }
            }
        }
        // How the video sits on a display of another shape (#348). The
        // AVPlayer renderer always fills, so the choice is offered with Metal.
        if wallpaperManager.useMetalRenderer {
            Picker("Scaling", selection: Binding(
                get: { scalings.scaling(for: wallpaper.url) },
                set: { scalings.setScaling($0, for: wallpaper.url) }
            )) {
                ForEach(WallpaperScaling.allCases) { scaling in
                    Text(scaling.title).tag(scaling)
                }
            }
        }
        if let onAdjustFraming {
            let isAvailable = WallpaperFramingModel.isAvailable(
                scaling: scalings.scaling(for: wallpaper.url), usesMetal: WallpaperStageModel.rendererUsesMetal)
            Button(action: onAdjustFraming) { Label("Adjust Framing…", systemImage: "crop") }
                .disabled(!isAvailable)
            // A menu shows no help text, so the reason is a line of its own.
            if !isAvailable { Text("Framing needs Fill scaling") }
        }

        if let path = optimizedCopies.originalPath(for: wallpaper.url) {
            if let original = wallpaperManager.wallpapers.first(where: { $0.url.standardizedFileURL == URL(fileURLWithPath: path).standardizedFileURL }) {
                Button { wallpaperManager.setWallpaper(original) } label: { Label("Use Original Video", systemImage: "arrow.uturn.backward") }
            } else {
                Text("Original video is no longer in Library")
            }
        }

        // Save intent for manual recovery; no persistent Space identity exists.
        if spaceManager.isEnabled {
            Divider()

            Button {
                spaceManager.saveForRecovery(wallpaper)
            } label: {
                Label(spaceManager.selections.contains(where: { $0.wallpaperPath == wallpaper.url.path })
                      ? "Saved for Space Recovery" : "Save for Space Recovery", systemImage: "square.stack.3d.up")
            }
            .disabled(spaceManager.hasUnreadableData || spaceManager.selections.count >= 500 ||
                      spaceManager.selections.contains(where: { $0.wallpaperPath == wallpaper.url.path }))
        }

        Divider()

        Button {
            NSWorkspace.shared.activateFileViewerSelecting([wallpaper.url])
        } label: {
            Label("Show in Finder", systemImage: "folder")
        }

        Divider()

        Button(role: .destructive) {
            wallpaperManager.removeWallpaper(wallpaper)
        } label: {
            Label("Delete", systemImage: "trash")
        }
    }
}

// MARK: - Selected Wallpaper Bar

struct SelectedWallpaperBar: View {
    @EnvironmentObject var wallpaperManager: WallpaperManager
    @ObservedObject private var trims = PlaybackTrimStore.shared
    let wallpaper: Wallpaper

    var body: some View {
        HStack(spacing: Space.sm) {
            AsyncThumbnailView(
                wallpaper: wallpaper,
                size: CGSize(width: 84, height: 47),
                cornerRadius: Radius.tag
            )
            .refractiveBorder(radius: Radius.tag)

            VStack(alignment: .leading, spacing: 2) {
                Text(wallpaper.displayName)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundColor(.primary)
                    .tracking(-0.1)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(wallpaper.formattedResolution)
                    Text("·").foregroundColor(.primary.opacity(0.3))
                    Text(LoopRangeStatus.durationText(LoopRangeStatus(trim: trims.trim(for: wallpaper.url),
                                                                      fileAt: wallpaper.url, duration: wallpaper.duration,
                                                                      unbuilt: trims.isUnbuilt(wallpaper.url)),
                                                      duration: wallpaper.duration))
                }
                .font(Typo.data)
                .tracking(Typo.dataTracking)
                .foregroundColor(.primary.opacity(0.6))
            }

            Spacer()

            WallneticButton.primary(String(localized: "Apply"), icon: "play.fill") {
                wallpaperManager.setWallpaper(wallpaper)
            }
        }
        .padding(.horizontal, Space.md)
        .padding(.vertical, Space.sm)
        .liquidGlassHUD(radius: Radius.panel)
        .padding(.horizontal, Space.md)
        .padding(.bottom, Space.sm)
    }
}

// MARK: - Async Thumbnail View

struct AsyncThumbnailView: View {
    let wallpaper: Wallpaper
    let size: CGSize
    var cornerRadius: CGFloat = 0
    var contentMode: ContentMode = .fill
    var showProgress: Bool = false
    @State private var thumbnail: NSImage?

    var body: some View {
        Group {
            if let thumbnail = thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .frame(width: size.width, height: size.height)
                    .clipped()
            } else {
                Rectangle()
                    .fill(Color.gray.opacity(0.3))
                    .frame(width: size.width, height: size.height)
                    .overlay {
                        if showProgress { ProgressView().scaleEffect(0.5) }
                    }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        // Keyed by the file, so a view that stays on screen while its
        // wallpaper changes (a display tile, the now-playing bar) reloads.
        .task(id: wallpaper.url) {
            thumbnail = await wallpaper.generateThumbnail(size: size)?.image
        }
    }
}

// MARK: - Key Press Modifier (macOS 13+ compatible)

struct KeyPressModifier: ViewModifier {
    var onSpace: (() -> Void)? = nil
    var onEscape: (() -> Void)? = nil
    var onReturn: (() -> Void)? = nil
    var onLeft: (() -> Void)? = nil
    var onRight: (() -> Void)? = nil
    var onUp: (() -> Void)? = nil
    var onDown: (() -> Void)? = nil
    var onDelete: (() -> Void)? = nil

    func body(content: Content) -> some View {
        if #available(macOS 14.0, *) {
            content
                .onKeyPress(.space) { onSpace?(); return onSpace != nil ? .handled : .ignored }
                .onKeyPress(.escape) { onEscape?(); return onEscape != nil ? .handled : .ignored }
                .onKeyPress(.return) { onReturn?(); return onReturn != nil ? .handled : .ignored }
                .onKeyPress(.leftArrow) { onLeft?(); return onLeft != nil ? .handled : .ignored }
                .onKeyPress(.rightArrow) { onRight?(); return onRight != nil ? .handled : .ignored }
                .onKeyPress(.upArrow) { onUp?(); return onUp != nil ? .handled : .ignored }
                .onKeyPress(.downArrow) { onDown?(); return onDown != nil ? .handled : .ignored }
                .onKeyPress(.delete) { onDelete?(); return onDelete != nil ? .handled : .ignored }
        } else {
            content
                .onExitCommand { onEscape?() }
        }
    }
}

// MARK: - Rename Wallpaper Sheet

struct RenameWallpaperSheet: View {
    let wallpaper: Wallpaper
    @Binding var title: String
    let onSave: (String) -> Void
    let onCancel: () -> Void

    private var trimmed: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        WallneticSheet(title: String(localized: "Rename Wallpaper"), icon: "play.rectangle.fill", width: 400) {
            VStack(alignment: .leading, spacing: 10) {
                Text("DISPLAY NAME")
                    .font(.system(size: 9, weight: .heavy, design: .monospaced))
                    .tracking(2)
                    .foregroundColor(.primary.opacity(0.5))

                WallneticTextField(
                    placeholder: wallpaper.name,
                    text: $title,
                    icon: "pencil"
                ) {
                    if !trimmed.isEmpty { onSave(title) }
                }

                if wallpaper.customTitle != nil {
                    Button {
                        onSave("")
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.uturn.backward")
                                .font(.system(size: 10))
                            Text("Reset to original filename")
                                .font(.system(size: 11))
                        }
                        .foregroundColor(.primary.opacity(0.6))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 4)
                }
            }
        } footer: {
            WallneticButton.cancel { onCancel() }
            Spacer()
            WallneticButton.primary(String(localized: "Save"), icon: "checkmark", isEnabled: !trimmed.isEmpty) {
                onSave(title)
            }
        }
    }
}
