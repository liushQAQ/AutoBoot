#import <Foundation/Foundation.h>

/// 用 @try/@catch 包住一段可能抛 ObjC NSException 的代码，避免 Swift 侧被 terminate → SIGABRT
BOOL ABTryObjC(void (^block)(void));
