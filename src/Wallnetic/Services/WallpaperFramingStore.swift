import Foundation
import Combine

/// The framing of Library videos that do not use the default, keyed by
/// standardized file path like `WallpaperScalingStore` (#419). Not
/// actor-isolated: the desktop controller reads it synchronously while
/// loading a wallpaper.
final class WallpaperFramingStore: ObservableObject {
    static let shared = WallpaperFramingStore()
    static let key = "wallpaper.framing.v1"

    /// Only non-default framings are kept; a missing path means the centred
    /// picture at 1×.
    @Published private(set) var framings: [String: WallpaperFraming] = [:]
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([String: WallpaperFraming].self, from: data) {
            framings = saved.filter { $0.value != .standard }
        }
    }

    static func framing(for url: URL, in framings: [String: WallpaperFraming]) -> WallpaperFraming {
        framings[url.standardizedFileURL.path] ?? .standard
    }

    func framing(for url: URL) -> WallpaperFraming {
        Self.framing(for: url, in: framings)
    }

    func setFraming(_ framing: WallpaperFraming, for url: URL) {
        var next = framings
        next[url.standardizedFileURL.path] = framing == .standard ? nil : framing
        save(next)
    }

    /// Forgets the framings of removed Library items, so a different video
    /// imported later at the same path starts from the default.
    func removeFramings(for urls: Set<URL>) {
        var next = framings
        for url in urls { next[url.standardizedFileURL.path] = nil }
        save(next)
    }

    private func save(_ next: [String: WallpaperFraming]) {
        guard next != framings else { return }
        if let data = try? JSONEncoder().encode(next) {
            defaults.set(data, forKey: Self.key)
        }
        framings = next
    }
}
