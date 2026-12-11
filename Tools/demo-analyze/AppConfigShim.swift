// Stands in for the app's AppConfig, which reads Info.plist. GeminiClient only
// uses it for the default key; demo-analyze always passes the key explicitly.

enum AppConfig {
    static var geminiAPIKey: String { "" }
}
