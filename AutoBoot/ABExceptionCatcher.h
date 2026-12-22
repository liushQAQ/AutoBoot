#import <Foundation/Foundation.h>

/// 用 @try/@catch 包住一段可能抛 ObjC NSException 的代码，避免 Swift 侧被 terminate → SIGABRT
BOOL ABTryObjC(void (^block)(void));

/// iOS 15+ 的 LSApplicationWorkspace 新接口：
/// openApplicationWithBundleIdentifier:usingConfiguration:completionHandler:
/// 返回 YES 表示已成功发起调用（真正结果走 completion 回调）。
BOOL ABLaunchApp(NSString *bundleID, void (^ _Nullable onResult)(BOOL success, NSString * _Nullable errorDesc));
