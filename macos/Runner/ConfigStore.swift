import Foundation

class ConfigStore {
    static let shared = ConfigStore()
    private let defaults = UserDefaults.standard
    private let prefix = "presenter_mirror_"

    private init() {}

    func getConfig() -> [String: Any] {
        return [
            "aDisplayId": defaults.integer(forKey: prefix + "aDisplayId"),
            "bDisplayId": defaults.integer(forKey: prefix + "bDisplayId"),
            "captureFps": max(defaults.integer(forKey: prefix + "captureFps"), 30),
            "previewSize": max(defaults.integer(forKey: prefix + "previewSize"), 25),
            "clickDelay": max(defaults.integer(forKey: prefix + "clickDelay"), 50),
            "theme": defaults.string(forKey: prefix + "theme") ?? "dark",
        ]
    }

    func setConfig(_ config: [String: Any]) {
        if let v = config["aDisplayId"] as? Int { defaults.set(v, forKey: prefix + "aDisplayId") }
        if let v = config["bDisplayId"] as? Int { defaults.set(v, forKey: prefix + "bDisplayId") }
        if let v = config["captureFps"] as? Int { defaults.set(v, forKey: prefix + "captureFps") }
        if let v = config["previewSize"] as? Int { defaults.set(v, forKey: prefix + "previewSize") }
        if let v = config["clickDelay"] as? Int { defaults.set(v, forKey: prefix + "clickDelay") }
        if let v = config["theme"] as? String { defaults.set(v, forKey: prefix + "theme") }
    }
}
