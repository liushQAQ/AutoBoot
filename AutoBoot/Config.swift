import Foundation

enum BootConfig {
    static let appGroup = "group.com.liush.autoboot"
    static let defaults = UserDefaults(suiteName: appGroup) ?? .standard
    static let logURL: URL = {
        let fm = FileManager.default
        let dir = fm.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?.appendingPathComponent("AutoBoot", isDirectory: true)
            ?? fm.urls(for: .documentDirectory, in: .userDomainMask).first!.appendingPathComponent("AutoBoot", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("boot.log")
    }()
    static let configURL: URL = logURL.deletingLastPathComponent().appendingPathComponent("startup.json")

    /// 默认启动项：RootHide 版 Dopamine（本机 cn.zqbb.dopaRH）
    static let defaultItems: [String] = ["cn.zqbb.dopaRH"]

    struct StartupItem: Codable {
        var bundleID: String
        var delay: Double = 1.5   // 与下一项之间的间隔（秒）
        var enabled: Bool = true
    }

    static func loadItems() -> [StartupItem] {
        guard let data = try? Data(contentsOf: configURL),
              let items = try? JSONDecoder().decode([StartupItem].self, from: data),
              !items.isEmpty else {
            return defaultItems.map { StartupItem(bundleID: $0) }
        }
        return items.filter { $0.enabled }
    }

    static func log(_ message: String) {
        let ts = DateFormatter.localizedString(from: Date(), dateStyle: .short, timeStyle: .medium)
        let line = "[\(ts)] \(message)\n"
        guard let handle = FileHandle(forWritingAtPath: logURL.path) else {
            try? line.write(to: logURL, atomically: false, encoding: .utf8)
            return
        }
        defer { handle.closeFile() }
        handle.seekToEndOfFile()
        handle.write(line.data(using: .utf8) ?? Data())
    }
}
