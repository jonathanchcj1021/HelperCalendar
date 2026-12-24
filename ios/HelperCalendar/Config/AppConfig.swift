import Foundation

enum AppConfig {
    static var supabaseURL: String {
        resolvedValue(plistKey: "SUPABASE_URL", envKey: "SUPABASE_URL", fallback: "https://wftymboymcenmrbqppyi.supabase.co")
    }

    static var supabaseAnonKey: String {
        resolvedValue(plistKey: "SUPABASE_ANON_KEY", envKey: "SUPABASE_ANON_KEY", fallback: "sb_publishable_8UW84JrUWNu5mqiWg8mrMQ_6nSuFpVn")
    }

    static var functionsBaseURL: URL? {
        URL(string: supabaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/functions/v1")
    }

    static var realtimeURL: URL? {
        var components = URLComponents(string: supabaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")))
        let scheme = components?.scheme == "http" ? "ws" : "wss"
        components?.scheme = scheme
        components?.path = "/realtime/v1/websocket"
        components?.queryItems = [
            URLQueryItem(name: "apikey", value: supabaseAnonKey),
            URLQueryItem(name: "vsn", value: "1.0.0"),
        ]
        return components?.url
    }

    private static func resolvedValue(plistKey: String, envKey: String, fallback: String) -> String {
        if let env = ProcessInfo.processInfo.environment[envKey], !env.isEmpty {
            return env
        }
        if let plist = Bundle.main.object(forInfoDictionaryKey: plistKey) as? String, !plist.isEmpty {
            return plist
        }
        return fallback
    }
}
