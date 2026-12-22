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

        // 关键修复：PushKit/HotspotHelper 的注册可能抛 NSException（缺 aps-environment 时
        // -[PKPushRegistry setDesiredPushTypes:] 直接抛 → Swift std::terminate → SIGABRT）。
        // 这里延迟到首帧之后、并全部用 ABTryObjC 包住，任何一路失败都不能拖死主进程。
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.registerPushAndHotspot()
        }
        BootConfig.log("VOIP/HOTSPOT scheduled")

        // 路径 3：App 进入前台（含被 widget/URL 打开、用户手动打开）
        trigger(reason: "launch")
    }

    private func registerPushAndHotspot() {
        // 路径 1：VoIP（需 aps-environment 权限；失败只记日志，不崩）
        let voipOK = ABTryObjC { [weak self] in
            guard let self = self else { return }
            let reg = PKPushRegistry(queue: .main)
            reg.delegate = self
            reg.desiredPushTypes = [.voIP]
            self.voipRegistry = reg
        }
        BootConfig.log("VOIP registry \(voipOK ? "ready" : "EXC")")

        // 路径 2：Hotspot Helper（重启后由系统拉起并回调）
        let hotspotOK = ABTryObjC { [weak self] in
            NEHotspotHelper.register(options: [:], queue: .main) { command in
                BootConfig.log("HOTSPOT command=\(command.commandType.rawValue)")
                self?.trigger(reason: "hotspot")
            }
        }
        BootConfig.log("HOTSPOT helper \(hotspotOK ? "registered" : "EXC")")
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
