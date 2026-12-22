import WidgetKit
import SwiftUI

struct AutoBootEntry: TimelineEntry {
    let date: Date
    let lastRun: String
}

struct AutoBootProvider: TimelineProvider {
    private let defaults = UserDefaults(suiteName: "group.com.liush.autoboot")

    func placeholder(in context: Context) -> AutoBootEntry {
        AutoBootEntry(date: Date(), lastRun: "—")
    }

    func getSnapshot(in context: Context, completion: @escaping (AutoBootEntry) -> Void) {
        completion(entry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<AutoBootEntry>) -> Void) {
        // 系统在重启后刷新小组件时间线，这里顺便留下刷新痕迹（诊断用）
        let logURL = FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: "group.com.liush.autoboot")?
            .appendingPathComponent("AutoBoot/widget.log")
        if let url = logURL {
            let line = "widget timeline \(Date())\n"
            if let h = FileHandle(forWritingAtPath: url.path) {
                h.seekToEndOfFile(); h.write(line.data(using: .utf8) ?? Data()); h.closeFile()
            } else {
                try? line.write(to: url, atomically: false, encoding: .utf8)
            }
        }
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        completion(Timeline(entries: [entry()], policy: .after(next)))
    }

    private func entry() -> AutoBootEntry {
        let d = defaults?.object(forKey: "AutoBoot.lastRunDate") as? Date
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return AutoBootEntry(date: Date(), lastRun: d.map { f.string(from: $0) } ?? "未执行")
    }
}

struct AutoBootWidgetEntryView: View {
    var entry: AutoBootEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("AutoBoot").font(.headline)
            Text("上次执行：\(entry.lastRun)").font(.caption)
            Link(destination: URL(string: "autoboot://run")!) {
                Text("立即执行").font(.caption2).padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Color.accentColor.opacity(0.15)).cornerRadius(6)
            }
        }
        .padding()
    }
}

@main
struct AutoBootWidgetBundle: WidgetBundle {
    var body: some Widget {
        AutoBootWidget()
    }
}

struct AutoBootWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "AutoBootWidget", provider: AutoBootProvider()) { entry in
            AutoBootWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("AutoBoot")
        .description("重启后自动执行启动项")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
