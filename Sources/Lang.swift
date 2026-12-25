import Foundation

/// Idioma da interface: segue o macOS. Para forçar:
/// `defaults write local.luis.baseline idioma en` (ou `pt`).
enum Lang {
    private static let forced = UserDefaults.standard.string(forKey: "idioma")

    static let isPortuguese: Bool = {
        if let forced { return forced.hasPrefix("pt") }
        return Bundle.main.preferredLocalizations.first?.hasPrefix("pt") ?? false
    }()

    static let locale: Locale = forced == nil ? .current : Locale(identifier: isPortuguese ? "pt_BR" : "en_US")
}

/// Texto da interface em português e inglês, lado a lado.
func tr(_ pt: String, _ en: String) -> String { Lang.isPortuguese ? pt : en }
