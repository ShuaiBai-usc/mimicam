// Runtime configuration: DemoMode and secrets. Owner: P1.

import Foundation

enum AppConfig {
    /// DemoMode replays the bundled demo video, the cached Gemini response and the
    /// cached room scan, so the demo runs with no network. On by default in Debug.
    /// Toggle it in Profile (P1-07) or with the launch argument `-demoMode NO`.
    static var isDemoMode: Bool {
        get {
            if UserDefaults.standard.object(forKey: demoModeKey) == nil {
                #if DEBUG
                return true
                #else
                return false
                #endif
            }
            return UserDefaults.standard.bool(forKey: demoModeKey)
        }
        set { UserDefaults.standard.set(newValue, forKey: demoModeKey) }
    }

    /// Gemini API key from Config/Secrets.xcconfig, through Info.plist.
    /// Empty when Secrets.xcconfig is missing or still holds the example placeholder,
    /// so the placeholder is never sent to Gemini.
    static var geminiAPIKey: String {
        let value = (Bundle.main.object(forInfoDictionaryKey: "GeminiAPIKey") as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("$(") || value == placeholderKey { return "" }
        return value
    }

    /// Dev link resolver (Tools/link-resolver/resolver.py) that downloads TikTok,
    /// Instagram and YouTube videos from a pasted link. Set LINK_RESOLVER_URL in
    /// Config/Secrets.xcconfig; the default in Base.xcconfig is http://localhost:8787,
    /// which only the simulator can reach. Nil when unset.
    static var linkResolverURL: URL? {
        let value = (Bundle.main.object(forInfoDictionaryKey: "LinkResolverURL") as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !value.hasPrefix("$("), let url = URL(string: value), url.host() != nil
        else { return nil }
        return url
    }

    /// The value in Config/Secrets.example.xcconfig.
    private static let placeholderKey = "paste-your-key-here"

    private static let demoModeKey = "demoMode"
}
