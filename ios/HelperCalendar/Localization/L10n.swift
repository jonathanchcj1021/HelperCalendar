import Foundation

enum L10n {
    static func t(_ key: String, language: AppLanguage) -> String {
        let bundle = bundle(for: language)
        return bundle.localizedString(forKey: key, value: key, table: "Localizable")
    }

    static func bundle(for language: AppLanguage) -> Bundle {
        if let path = Bundle.main.path(forResource: language.rawValue, ofType: "lproj"),
           let bundle = Bundle(path: path) {
            return bundle
        }
        return .main
    }
}
