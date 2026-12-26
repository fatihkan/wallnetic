import SwiftUI

/// Settings view for wallpaper visual effects
struct EffectsSettingsView: View {
    @ObservedObject private var effects = WallpaperEffectsManager.shared
    @ObservedObject private var clock = DesktopClockSettings.shared
    @ObservedObject private var companion = DesktopCompanionSettings.shared

    var body: some View {
        Form {
            // Presets
            Section("Presets") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(WallpaperEffectsManager.presets) { preset in
                            presetButton(preset)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            // Adjustments
            Section("Adjustments") {
                sliderRow(String(localized: "Brightness"), icon: "sun.max", value: $effects.brightness,
                          range: -0.5...0.5, defaultValue: 0)

                sliderRow(String(localized: "Contrast"), icon: "circle.lefthalf.filled", value: $effects.contrast,
                          range: 0.5...2.0, defaultValue: 1.0)

                sliderRow(String(localized: "Saturation"), icon: "paintpalette", value: $effects.saturation,
                          range: 0...2.0, defaultValue: 1.0)

                sliderRow(String(localized: "Blur"), icon: "aqi.medium", value: $effects.blur,
                          range: 0...20, defaultValue: 0)
            }

            // Color Overlay
            Section("Color Overlay") {
                Toggle("Enable Tint", isOn: $effects.tintEnabled)

                if effects.tintEnabled {
                    ColorPicker("Tint Color", selection: tintColorBinding)

                    sliderRow(String(localized: "Opacity"), icon: "drop.halffull", value: $effects.tintOpacity,
                              range: 0...0.8, defaultValue: 0.3)
                }
            }

            // Vignette
            Section("Vignette") {
                Toggle("Enable Vignette", isOn: $effects.vignetteEnabled)

                if effects.vignetteEnabled {
                    sliderRow(String(localized: "Intensity"), icon: "circle.dashed", value: $effects.vignetteIntensity,
                              range: 0...2.0, defaultValue: 0.5)
                }
            }

            // Desktop clock (#311): not an effect, so Reset All Effects keeps it.
            Section("Desktop Clock") {
                Toggle("Show clock", isOn: clockBinding(\.showClock))
                if clock.preferences.showClock {
                    Toggle("Show date", isOn: clockBinding(\.showDate))
                    Picker("Position", selection: clockBinding(\.position)) {
                        ForEach(DesktopClockSettings.Position.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("Size", selection: clockBinding(\.size)) {
                        ForEach(DesktopClockSettings.Size.allCases) { Text($0.title).tag($0) }
                    }
                    // The Glass style (#382) needs macOS 26.
                    if DesktopClockView.supportsGlass {
                        Picker("Style", selection: clockBinding(\.style)) {
                            ForEach(DesktopClockSettings.Style.allCases) { Text($0.title).tag($0) }
                        }
                    }
                }
                Text("Drawn on the live wallpaper of every display, below desktop icons, in Wallnetic's language with your region's date and time format. The lock screen and Mission Control do not show it.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Desktop companion (#370): like the clock, not an effect.
            Section("Desktop Companion") {
                Toggle("Show companion", isOn: companionBinding(\.isEnabled))
                if companion.preferences.isEnabled {
                    Picker("Companion", selection: companionBinding(\.character)) {
                        ForEach(DesktopCompanionSettings.Character.allCases) { Text($0.title).tag($0) }
                    }
                    // The walking cat has the whole bottom edge.
                    if companion.preferences.character == .peekingCat {
                        Picker("Position", selection: companionBinding(\.position)) {
                            ForEach(DesktopCompanionSettings.Position.allCases) { Text($0.title).tag($0) }
                        }
                    }
                    Picker("Size", selection: companionBinding(\.size)) {
                        ForEach(DesktopCompanionSettings.Size.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("Coat", selection: companionBinding(\.coat)) {
                        ForEach(DesktopCompanionSettings.Coat.allCases) { Text($0.title).tag($0) }
                    }
                }
                companionCaption
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Reset
            Section {
                HStack {
                    Spacer()
                    Button("Reset All Effects") {
                        effects.resetEffects()
                    }
                    .disabled(!effects.hasActiveEffects)
                    Spacer()
                }
            }
        }
        .formStyle(.grouped)
        .onChange(of: effects.brightness) { _ in effects.notifyEffectsChanged() }
        .onChange(of: effects.contrast) { _ in effects.notifyEffectsChanged() }
        .onChange(of: effects.saturation) { _ in effects.notifyEffectsChanged() }
        .onChange(of: effects.blur) { _ in effects.notifyEffectsChanged() }
        .onChange(of: effects.tintEnabled) { _ in effects.notifyEffectsChanged() }
        .onChange(of: effects.tintOpacity) { _ in effects.notifyEffectsChanged() }
        .onChange(of: effects.vignetteEnabled) { _ in effects.notifyEffectsChanged() }
        .onChange(of: effects.vignetteIntensity) { _ in effects.notifyEffectsChanged() }
    }

    // MARK: - Components

    private func clockBinding<Value>(_ keyPath: WritableKeyPath<DesktopClockSettings.Preferences, Value>) -> Binding<Value> {
        Binding(get: { clock.preferences[keyPath: keyPath] },
                set: { value in clock.update { $0[keyPath: keyPath] = value } })
    }

    /// What the chosen companion does, under its controls.
    private var companionCaption: Text {
        switch companion.preferences.character {
        case .peekingCat:
            return Text("A cat looks over the bottom edge of every display that shows a live wallpaper. Its eyes follow the pointer while the wallpaper plays, and it sleeps while playback is paused. It sits below desktop icons and windows.")
        case .walkingCat:
            return Text("A cat walks along the bottom edge of every display that shows a live wallpaper. It stops to look at the pointer, sits down now and then, and sleeps while playback is paused. It stays below desktop icons, windows and the Dock.")
        }
    }

    private func companionBinding<Value>(_ keyPath: WritableKeyPath<DesktopCompanionSettings.Preferences, Value>) -> Binding<Value> {
        Binding(get: { companion.preferences[keyPath: keyPath] },
                set: { value in companion.update { $0[keyPath: keyPath] = value } })
    }

    private func presetButton(_ preset: WallpaperEffectsManager.EffectPreset) -> some View {
        Button {
            effects.applyPreset(preset)
        } label: {
            VStack(spacing: 4) {
                Image(systemName: preset.icon)
                    .font(.title3)
                    .frame(width: 36, height: 36)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(effects.activePreset == preset.id
                                  ? Color.accentColor.opacity(0.2)
                                  : Color.secondary.opacity(0.1))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(effects.activePreset == preset.id
                                    ? Color.accentColor : Color.clear, lineWidth: 2)
                    )

                Text(preset.name)
                    .font(.caption2)
                    .foregroundColor(effects.activePreset == preset.id ? .accentColor : .secondary)
            }
        }
        .buttonStyle(.plain)
    }

    private func sliderRow(_ title: String, icon: String, value: Binding<Double>,
                           range: ClosedRange<Double>, defaultValue: Double) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundColor(.secondary)
                .frame(width: 20)

            // Wide enough for the longest translation ("Насыщенность"),
            // which broke in the middle of the word at 80.
            Text(title)
                .frame(width: 100, alignment: .leading)

            Slider(value: value, in: range)

            Text(String(format: "%.1f", value.wrappedValue))
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(width: 32)

            Button {
                withAnimation { value.wrappedValue = defaultValue }
                effects.notifyEffectsChanged()
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
            .opacity(value.wrappedValue != defaultValue ? 1 : 0.3)
        }
    }

    // MARK: - Color Binding

    private var tintColorBinding: Binding<Color> {
        Binding(
            get: { Color(nsColor: effects.tintColor) },
            set: { newColor in
                if let components = NSColor(newColor).usingColorSpace(.sRGB) {
                    let hex = String(format: "#%02X%02X%02X",
                                    Int(components.redComponent * 255),
                                    Int(components.greenComponent * 255),
                                    Int(components.blueComponent * 255))
                    effects.tintColorHex = hex
                    effects.notifyEffectsChanged()
                }
            }
        )
    }
}
