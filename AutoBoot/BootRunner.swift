import Foundation
import UIKit
import NetworkExtension
import PushKit
import ObjectiveC

final class BootRunner: NSObject, PKPushRegistryDelegate {
    static let shared = BootRunner()

    private var voipRegistry: PKPushRegistry?
    private var didTriggerThisBoot = false
    private let bootEpochKey = "AutoBoot.lastBootEpoch"
    private let lastRunKey = "AutoBoot.lastRunDate"

    /// 估计本次开机时间戳（秒），同一开机周期内基本稳定
    private var bootEpoch: TimeInterval {
        Date().timeIntervalSince1970 - ProcessInfo.processInfo.systemUptime
    }

    func start() {
        BootConfig.log("START uptime=\(Int(ProcessInfo.processInfo.systemUptime))s")

        // 路径 1：VoIP（iOS 重启后系统重新拉起带 legacyvoip 权限的 App）
        let reg = PKPushRegistry(queue: .main)
        reg.delegate = self
        reg.desiredPushTypes = [.voIP]
        voipRegistry = reg
        BootConfig.log("VOIP registry ready")

        // 路径 2：Hotspot Helper（重启后由系统拉起并回调）
        NEHotspotHelper.register(options: [:], queue: .main) { command in
            BootConfig.log("HOTSPOT command=\(command.commandType.rawValue)")
            command.setConfirmed(true)
            BootRunner.shared.trigger(reason: "hotspot")
        }
        BootConfig.log("HOTSPOT helper registered")

        // 路径 3：App 进入前台（含被 widget/URL 打开、用户手动打开）
        trigger(reason: "launch")
    }

    func trigger(reason: String, force: Bool = false) {
        let now = Date()
        let epoch = bootEpoch
        let saved = BootConfig.defaults.double(forKey: bootEpochKey)
        let newBoot = abs(epoch - saved) > 10 || saved == 0

        if newBoot {
            didTriggerThisBoot = false
            BootConfig.defaults.set(epoch, forKey: bootEpochKey)
            BootConfig.log("NEW_BOOT epoch=\(Int(epoch))")
        }

        if didTriggerThisBoot && !force {
            BootConfig.log("SKIP reason=\(reason) 本次开机已执行")
            return
        }
        if !force, let last = BootConfig.defaults.object(forKey: lastRunKey) as? Date,
           now.timeIntervalSince(last) < 20 {
            BootConfig.log("SKIP reason=\(reason) 20s 防抖")
            return
        }
        didTriggerThisBoot = true
        BootConfig.defaults.set(now, forKey: lastRunKey)
        BootConfig.log("TRIGGER reason=\(reason)")

        // 等待 SpringBoard 就绪，避免开机瞬间 open 被丢弃
        DispatchQueue.main.asyncAfter(deadline: .now() + (newBoot ? 3.0 : 0.5)) { [weak self] in
            self?.runItems()
        }
    }

    private func runItems() {
        let items = BootConfig.loadItems()
        BootConfig.log("ITEMS count=\(items.count) \(items.map { $0.bundleID }.joined(separator: ","))")
        var delay: Double = 0
        for item in items {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                let ok = self.open(bundleID: item.bundleID)
                BootConfig.log("OPEN \(item.bundleID) -> \(ok ? "OK" : "FAIL")")
            }
            delay += item.delay
        }
    }

    /// 通过 LaunchServices 私有类按 bundle id 拉起 App（需 springboard.launchapplications 权限）
    private func open(bundleID: String) -> Bool {
        guard let cls = NSClassFromString("LSApplicationWorkspace") as? NSObject.Type else {
            BootConfig.log("LSApplicationWorkspace 不可用")
            return false
        }
        guard let wsUnmanaged = cls.perform(NSSelectorFromString("defaultWorkspace")) else {
            BootConfig.log("defaultWorkspace 不可用")
            return false
        }
        let ws = wsUnmanaged.takeRetainedValue() as AnyObject
        let sel = NSSelectorFromString("openApplication(withBundleID:)")
        guard let wsc = object_getClass(ws), class_getInstanceMethod(wsc, sel) != nil else {
            BootConfig.log("openApplication(withBundleID:) 不可用")
            return false
        }
        let imp = class_getMethodImplementation(wsc, sel)
        typealias Fn = @convention(c) (AnyObject, Selector, NSString) -> Bool
        let fn = unsafeBitCast(imp, to: Fn.self)
        return fn(ws, sel, bundleID as NSString)
    }

    // MARK: - PKPushRegistryDelegate
    func pushRegistry(_ registry: PKPushRegistry, didUpdate pushCredentials: PKPushCredentials, for type: PKPushType) {
        BootConfig.log("VOIP token updated")
        trigger(reason: "voip-token")
    }

    func pushRegistry(_ registry: PKPushRegistry, didReceiveIncomingPushWith payload: PKPushPayload, for type: PKPushType) {
        BootConfig.log("VOIP push received")
        trigger(reason: "voip-push")
    }

    func pushRegistry(_ registry: PKPushRegistry, didReceiveIncomingPushWith payload: PKPushPayload, for type: PKPushType, completion: @escaping () -> Void) {
        BootConfig.log("VOIP push received (completion)")
        trigger(reason: "voip-push")
        completion()
    }
}
