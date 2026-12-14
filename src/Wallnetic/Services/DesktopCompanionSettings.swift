import Foundation
import Combine

/// Desktop companion preferences (#370). Off by default. Like the clock's,
/// they are kept out of `WallpaperEffectsManager`, so Reset All Effects
/// leaves them alone.
final class DesktopCompanionSettings: ObservableObject {
    static let shared = DesktopCompanionSettings()
    static let storageKey = "desktopCompanion.v1"

    enum Character: String, Codable, CaseIterable, Identifiable {
        /// Looks over the bottom edge, in one place (#370).
        case peekingCat
        /// Walks along the bottom of the display (#371).
        case walkingCat

        var id: String { rawValue }
        var title: String {
            switch self {
            case .peekingCat: return String(localized: "Peeking Cat")
            case .walkingCat: return String(localized: "Walking Cat")
            }
        }
    }

    enum Position: String, Codable, CaseIterable, Identifiable {
        case bottomLeading, bottomCenter, bottomTrailing

        var id: String { rawValue }
        var title: String {
            switch self {
            case .bottomLeading: return String(localized: "Bottom Left")
            case .bottomCenter: return String(localized: "Bottom Center")
            case .bottomTrailing: return String(localized: "Bottom Right")
            }
        }
    }

    enum Size: String, Codable, CaseIterable, Identifiable {
        case small, medium, large

        var id: String { rawValue }
        var title: String {
            switch self {
            case .small: return String(localized: "Small")
            case .medium: return String(localized: "Medium")
            case .large: return String(localized: "Large")
            }
        }
        /// The companion's width as a share of the display's visible height.
        var widthFraction: Double {
            switch self {
            case .small: return 0.14
            case .medium: return 0.20
            case .large: return 0.28
            }
        }
    }

    enum Coat: String, Codable, CaseIterable, Identifiable {
        case charcoal, ginger, gray, cream

        var id: String { rawValue }
        var title: String {
            switch self {
            case .charcoal: return String(localized: "Charcoal")
            case .ginger: return String(localized: "Ginger")
            case .gray: return String(localized: "Gray")
            case .cream: return String(localized: "Cream")
            }
        }
    }

    /// The default corner is the one the Dock, Stage Manager's strip and the
    /// first desktop icons leave free on most desktops.
    struct Preferences: Codable, Equatable {
        var isEnabled = false
        var character: Character = .peekingCat
        /// Where the peeking cat looks over the edge. The walking cat has
        /// the whole edge.
        var position: Position = .bottomTrailing
        var size: Size = .medium
        var coat: Coat = .charcoal

        init() {}

        /// A value that is missing, or that this version does not know,
        /// takes its default and the rest is kept.
        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            func value<Value: Decodable>(_ key: CodingKeys, _ fallback: Value) -> Value {
                ((try? values.decodeIfPresent(Value.self, forKey: key)) ?? nil) ?? fallback
            }
            let defaults = Preferences()
            isEnabled = value(.isEnabled, defaults.isEnabled)
            character = value(.character, defaults.character)
            position = value(.position, defaults.position)
            size = value(.size, defaults.size)
            coat = value(.coat, defaults.coat)
        }
    }

    @Published private(set) var preferences: Preferences
    private let defaults: UserDefaults

    /// Missing or unreadable preferences fall back to the defaults.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        preferences = defaults.data(forKey: Self.storageKey)
            .flatMap { try? JSONDecoder().decode(Preferences.self, from: $0) } ?? Preferences()
    }

    func update(_ change: (inout Preferences) -> Void) {
        var next = preferences
        change(&next)
        guard next != preferences, let data = try? JSONEncoder().encode(next) else { return }
        defaults.set(data, forKey: Self.storageKey)
        preferences = next
    }
}
