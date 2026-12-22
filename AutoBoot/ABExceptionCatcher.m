#import "ABExceptionCatcher.h"

BOOL ABTryObjC(void (^block)(void)) {
    @try {
        block();
        return YES;
    } @catch (NSException *e) {
        NSLog(@"[AutoBoot] caught NSException %@: %@", e.name, e.reason);
        return NO;
    }
}
