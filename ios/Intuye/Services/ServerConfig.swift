import Foundation

/// Which backend the app talks to. The build bakes one in (Info.plist `LCAPIBaseURL`); you can point the app at
/// another, such as the backend on your own computer while testing a sideloaded build (docs/18-sideloading.md),
/// or your own server if you host Intuye yourself. The choice is read once at launch.
enum ServerConfig {
    static let key = "server.url"

    static var bundled: URL {
        let raw = Bundle.main.object(forInfoDictionaryKey: "LCAPIBaseURL") as? String ?? ""
        return URL(string: raw).flatMap(valid) ?? URL(string: "http://localhost:8000")!
    }

    static var current: URL {
        UserDefaults.standard.string(forKey: key).flatMap(parse) ?? bundled
    }

    static var isCustom: Bool { UserDefaults.standard.string(forKey: key).flatMap(parse) != nil }

    /// What the app should show for an address: host and port, no scheme.
    static func label(_ url: URL) -> String {
        guard let host = url.host() else { return url.absoluteString }
        return url.port.map { "\(host):\($0)" } ?? host
    }

    /// Turns what someone typed into a server address: "192.168.1.20:8000" becomes http://192.168.1.20:8000.
    /// Addresses on your own network may use http; anything else has to be https.
    static func parse(_ typed: String) -> URL? {
        var s = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if !s.contains("://") { s = (looksLocal(s) ? "http://" : "https://") + s }
        while s.hasSuffix("/") { s.removeLast() }
        return URL(string: s).flatMap(valid)
    }

    private static func valid(_ url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased(), let host = url.host(), !host.isEmpty else { return nil }
        if scheme == "https" { return url }
        if scheme == "http" && looksLocal(host) { return url }
        return nil
    }

    /// Private IPv4 ranges, localhost and .local names: the only places plain http is allowed.
    static func looksLocal(_ hostOrAddress: String) -> Bool {
        let host = hostOrAddress.split(separator: "/").first.map(String.init)?.split(separator: ":").first.map(String.init)?.lowercased() ?? ""
        if host == "localhost" || host.hasSuffix(".local") { return true }
        let parts = host.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4, parts.allSatisfy({ (0...255).contains($0) }) else { return false }
        return parts[0] == 10 || parts[0] == 127 || (parts[0] == 192 && parts[1] == 168) || (parts[0] == 172 && (16...31).contains(parts[1]))
    }

    /// Saves a new address (nil goes back to the built-in one). Returns whether anything changed.
    @discardableResult
    static func set(_ url: URL?) -> Bool {
        let before = current
        if let url, url != bundled { UserDefaults.standard.set(url.absoluteString, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        return current != before
    }
}
