import Foundation

// Apple apps keep translations in their main bundle. Other clients receive the source text.
#if canImport(Darwin)
func archiveText(_ key: String.LocalizationValue) -> String {
    String(localized: key, bundle: .main)
}
#else
func archiveText(_ key: String) -> String { key }
#endif
