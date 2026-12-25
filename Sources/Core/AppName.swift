import Foundation

enum AppName {
    /// The default of ADVPILOT_DISPLAY_NAME in Config/AdvPilot.xcconfig (Scripts/check-project.py checks it).
    static let defaultDisplay = "MuseDive"
    /// CFBundleDisplayName of the app, the keyboard and the widget: all three are $(ADVPILOT_DISPLAY_NAME), which a
    /// local xcconfig may override, so the running bundle says which name Settings and Spotlight show. The Home Screen
    /// cuts names after about 12 characters, and clipboard_hop types this one into Spotlight.
    static let display = (Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
        .flatMap { $0.isEmpty || $0.hasPrefix("$(") ? nil : $0 } ?? defaultDisplay
    /// The product's whole name, for headings and documents.
    static let full = "MuseDive for iPhone"
    /// clipboard_hop types the first one into Spotlight; the others are how OCR may read the same Top Hit card.
    static let spotlightNames = [display, "Muse Dive", "Adv Pilot"]
}
