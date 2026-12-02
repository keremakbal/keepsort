import Foundation
import SwiftUI

enum AppLanguage: String, CaseIterable, Identifiable {
    case system, en, tr
    var id: String { rawValue }
}

enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
}

/// Looks strings up in the String Catalog for the chosen language. Core's English never reaches the screen:
/// views format Core's structured values through this type.
struct Strings {
    let bundle: Bundle
    let locale: Locale

    init(language: AppLanguage) {
        switch language {
        case .system:
            bundle = .main
            locale = .current
        case .en, .tr:
            let code = language.rawValue
            bundle = Bundle.main.path(forResource: code, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
            locale = Locale(identifier: code)
        }
    }

    /// `t("key")`, `t("key", 3)`, `t("key", "name", 2)`. Integers must be Int. Plural variations in the catalog follow the first number.
    func t(_ key: String, _ args: any CVarArg...) -> String { t(key, args) }
}

/// The user's language and appearance choices. Changes apply immediately and are remembered.
@MainActor
final class Localizer: ObservableObject {
    nonisolated(unsafe) static var defaults = UserDefaults.standard

    @Published var language: AppLanguage {
        didSet { Self.defaults.set(language.rawValue, forKey: "language"); strings = Strings(language: language) }
    }
    @Published var appearance: AppAppearance {
        didSet { Self.defaults.set(appearance.rawValue, forKey: "appearance"); applyAppearance() }
    }
    @Published private(set) var strings: Strings

    init() {
        let lang = AppLanguage(rawValue: Self.defaults.string(forKey: "language") ?? "") ?? .system
        language = lang
        strings = Strings(language: lang)
        appearance = AppAppearance(rawValue: Self.defaults.string(forKey: "appearance") ?? "") ?? .system
        applyAppearance()
    }

    private func applyAppearance() {
        switch appearance {
        case .system: NSApp?.appearance = nil
        case .light: NSApp?.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp?.appearance = NSAppearance(named: .darkAqua)
        }
    }
}
