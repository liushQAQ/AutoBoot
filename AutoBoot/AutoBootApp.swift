import SwiftUI
import UIKit

@main
struct AutoBootApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        BootRunner.shared.start()
        return true
    }

    func applicationDidBecomeActive(_ application: UIApplication) {
        BootRunner.shared.trigger(reason: "foreground")
    }

    func application(_ app: UIApplication, open url: URL,
                     options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        BootConfig.log("URL open \(url.absoluteString)")
        BootRunner.shared.trigger(reason: "url", force: true)
        return true
    }
}

struct ContentView: View {
    @State private var logText: String = ""
    @State private var itemsText: String = ""
    @State private var saved: Bool = false

    var body: some View {
        NavigationView {
            VStack(alignment: .leading, spacing: 12) {
                Text("开机自启 · 启动项").font(.headline)
                Text("每行一个 Bundle ID，例如 cn.zqbb.dopaRH")
                    .font(.caption).foregroundStyle(.secondary)
                TextEditor(text: $itemsText)
                    .frame(height: 110)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.gray.opacity(0.4)))
                HStack {
                    Button("保存启动项") {
                        let ids = itemsText.split(whereSeparator: { $0.isWhitespace })
                            .map(String.init)
                            .filter { !$0.isEmpty }
                        let items = ids.map { BootConfig.StartupItem(bundleID: $0) }
                        if let data = try? JSONEncoder().encode(items) {
                            try? data.write(to: BootConfig.configURL)
                            BootConfig.log("CONFIG saved \(ids.joined(separator: ","))")
                            saved = true
                        }
                    }
                    Button("立即执行一次") {
                        BootRunner.shared.trigger(reason: "manual", force: true)
                    }
                    if saved { Text("已保存").font(.caption).foregroundStyle(.green) }
                }
                Divider()
                Text("运行日志").font(.headline)
                ScrollView {
                    Text(logText.isEmpty ? "（暂无日志）" : logText)
                        .font(.footnote.monospaced())
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding()
            .navigationTitle("AutoBoot")
            .onAppear {
                itemsText = BootConfig.loadItems().map { $0.bundleID }.joined(separator: "\n")
                logText = (try? String(contentsOf: BootConfig.logURL, encoding: .utf8)) ?? ""
            }
        }
    }
}
