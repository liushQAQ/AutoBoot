import Foundation
import Darwin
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

    private typealias SBSLaunchFn = @convention(c) (NSString, UInt8) -> Int32

    /// 拉起指定 bundle id 的 App。优先 SpringBoardServices（AutoRun 同款路径），
    /// 失败再退回 LSApplicationWorkspace 的私有 selector。
    private func open(bundleID: String) -> Bool {
        // 方式 0（iOS 15+ 正路）：LSApplicationWorkspace
        //   openApplicationWithBundleIdentifier:usingConfiguration:completionHandler:
        //   iOS 16.3 实测该 selector 存在；旧的 openApplicationWithBundleID: 返回 false、SBS 老函数 rc=7
        let invoked = ABLaunchApp(bundleID) { ok, err in
            BootConfig.log("LS16 open \(bundleID) success=\(ok) err=\(err ?? "-")")
        }
        if invoked {
            BootConfig.log("LS16 open \(bundleID) invoked")
            return true
        }

        // 方式 A：SBSLaunchApplicationWithIdentifier(bundleID, suspended=0)  返回 0 即成功
        if let h = dlopen("/System/Library/PrivateFrameworks/SpringBoardServices.framework/SpringBoardServices", RTLD_NOW | RTLD_GLOBAL) {
            if let sym = dlsym(h, "SBSLaunchApplicationWithIdentifier") {
                let fn = unsafeBitCast(sym, to: SBSLaunchFn.self)
                let rc = fn(bundleID as NSString, 0)
                BootConfig.log("SBSLaunch \(bundleID) rc=\(rc)")
                if rc == 0 { return true }
            } else {
                BootConfig.log("SBSLaunch symbol missing")
            }
        } else {
            BootConfig.log("SBS dlopen FAIL")
        }

        // 方式 B：LSApplicationWorkspace 私有方法
        guard let cls = NSClassFromString("LSApplicationWorkspace") as? NSObject.Type else {
            BootConfig.log("LSApplicationWorkspace 不可用")
            return false
        }
        guard let wsUnmanaged = cls.perform(NSSelectorFromString("defaultWorkspace")) else {
            BootConfig.log("defaultWorkspace 不可用")
            return false
        }
        // defaultWorkspace 返回 autoreleased 单例，必须 takeUnretainedValue，
        // 用 takeRetainedValue 会多 release 一次 → 悬垂指针 → objc_retain SIGSEGV（0.1.1 实测崩溃）
        let ws = wsUnmanaged.takeUnretainedValue() as AnyObject
        let wsc = object_getClass(ws)

        // 诊断：把类里 open/launch 相关 selector 记进日志，便于排查
        var names: [String] = []
        var count: UInt32 = 0
        if let methods = class_copyMethodList(wsc, &count) {
            for i in 0..<Int(count) {
                let n = NSStringFromSelector(method_getName(methods[i]))
                if n.lowercased().contains("open") || n.lowercased().contains("launch") { names.append(n) }
            }
            free(methods)
        }
        BootConfig.log("LS selectors: \(names.joined(separator: ","))")

        let selOpen = NSSelectorFromString("openApplicationWithBundleID:")
        if class_getInstanceMethod(wsc, selOpen) != nil {
            let imp = class_getMethodImplementation(wsc, selOpen)
            typealias Fn = @convention(c) (AnyObject, Selector, NSString) -> Bool
            let fn = unsafeBitCast(imp, to: Fn.self)
            let ok = fn(ws, selOpen, bundleID as NSString)
            BootConfig.log("LS openApplication \(bundleID) -> \(ok)")
            if ok { return true }
        }

        let selLaunch = NSSelectorFromString("launchApplication:suspended:error:")
        if class_getInstanceMethod(wsc, selLaunch) != nil {
            let imp = class_getMethodImplementation(wsc, selLaunch)
            typealias Fn2 = @convention(c) (AnyObject, Selector, NSString, Bool, UnsafeMutablePointer<AnyObject?>?) -> Bool
            let fn2 = unsafeBitCast(imp, to: Fn2.self)
            var err: AnyObject?
            let ok = fn2(ws, selLaunch, bundleID as NSString, false, &err)
            BootConfig.log("LS launchApplication \(bundleID) -> \(ok) err=\(String(describing: err))")
            return ok
        }
        BootConfig.log("LS 无可用 launch selector")
        return false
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
