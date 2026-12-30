import Foundation

struct APIConfig {
    static let production = "https://dispensapp.onrender.com"

    static var baseURLString: String {
        get { UserDefaults.standard.string(forKey: "apiBaseURL") ?? production }
        set { UserDefaults.standard.set(newValue, forKey: "apiBaseURL") }
    }

    /// Validates that the string is a usable http/https URL with a host.
    static func validatedBase(_ input: String) -> URL? {
        let cleaned = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: cleaned),
              let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else { return nil }
        return url
    }

    static var isValidURL: Bool { baseURL != nil }
    static var baseURL: URL? { validatedBase(baseURLString) }

    /// Validated fallback used only when callers need a guaranteed URL for display.
    static var fallbackURL: URL { URL(string: "http://127.0.0.1:8000")! }
}
