import Foundation

enum APIConfiguration {
    private static let baseURLKey = "apiBaseURL"

    static var baseURL: URL {
        get {
            if let stored = UserDefaults.standard.string(forKey: baseURLKey),
               let url = URL(string: stored) {
                return url
            }

            #if targetEnvironment(simulator)
            return URL(string: "http://127.0.0.1:8000")!
            #else
            return URL(string: "http://192.168.1.100:8000")!
            #endif
        }
        set {
            UserDefaults.standard.set(newValue.absoluteString, forKey: baseURLKey)
        }
    }

    static var baseURLString: String {
        get { baseURL.absoluteString }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if let url = URL(string: trimmed) {
                baseURL = url
            }
        }
    }
}
