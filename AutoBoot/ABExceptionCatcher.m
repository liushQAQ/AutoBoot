#import "ABExceptionCatcher.h"
#import <objc/message.h>

BOOL ABTryObjC(void (^block)(void)) {
    @try {
        block();
        return YES;
    } @catch (NSException *e) {
        NSLog(@"[AutoBoot] caught NSException %@: %@", e.name, e.reason);
        return NO;
    }
}

BOOL ABLaunchApp(NSString *bundleID, void (^onResult)(BOOL, NSString *)) {
    @try {
        Class wsCls = NSClassFromString(@"LSApplicationWorkspace");
        if (!wsCls) return NO;
        id ws = ((id(*)(id, SEL))objc_msgSend)(wsCls, NSSelectorFromString(@"defaultWorkspace"));
        if (!ws) return NO;

        // _LSOpenConfiguration 实例（LiveContainer 同款用法，不能传 nil）
        id cfg = nil;
        Class cfgCls = NSClassFromString(@"_LSOpenConfiguration");
        if (cfgCls) {
            id alloced = ((id(*)(id, SEL))objc_msgSend)(cfgCls, @selector(alloc));
            cfg = ((id(*)(id, SEL))objc_msgSend)(alloced, @selector(init));
        }

        SEL selUsing = NSSelectorFromString(@"openApplicationWithBundleIdentifier:usingConfiguration:completionHandler:");
        SEL selCfg = NSSelectorFromString(@"openApplicationWithBundleIdentifier:configuration:completionHandler:");

        if ([ws respondsToSelector:selUsing]) {
            ((void(*)(id, SEL, NSString *, id, id))objc_msgSend)(ws, selUsing, bundleID, cfg,
                ^(BOOL ok, NSError *err) {
                    if (onResult) onResult(ok, err ? err.localizedDescription : nil);
                });
            return YES;
        }
        if ([ws respondsToSelector:selCfg]) {
            ((void(*)(id, SEL, NSString *, id, id))objc_msgSend)(ws, selCfg, bundleID, cfg,
                ^(BOOL ok, NSError *err) {
                    if (onResult) onResult(ok, err ? err.localizedDescription : nil);
                });
            return YES;
        }
        return NO;
    } @catch (NSException *e) {
        NSLog(@"[AutoBoot] ABLaunchApp exception %@: %@", e.name, e.reason);
        return NO;
    }
}

int ABRunUIopen(NSString *bundleID, NSString **outText) {
    @try {
        NSArray<NSString *> *paths = @[
            @"/var/jb/usr/bin/uiopen", @"/usr/bin/uiopen",
            @"/var/jb/usr/bin/open", @"/usr/bin/open"
        ];
        NSString *bin = nil;
        for (NSString *p in paths) {
            if ([[NSFileManager defaultManager] isExecutableFileAtPath:p]) { bin = p; break; }
        }
        if (!bin) return -1;

        NSString *cmd = [NSString stringWithFormat:@"%@ %@ 2>&1", bin, bundleID];
        FILE *fp = popen(cmd.UTF8String, "r");
        if (!fp) return -2;
        char buf[512];
        NSMutableString *text = [NSMutableString string];
        while (fgets(buf, sizeof(buf), fp) != NULL) {
            NSString *chunk = [NSString stringWithUTF8String:buf];
            if (chunk) [text appendString:chunk];
        }
        int st = pclose(fp);
        int code = (st >> 8) & 0xff;
        if (outText) *outText = text;
        return code;
    } @catch (NSException *e) {
        if (outText) *outText = [NSString stringWithFormat:@"EXC %@ %@", e.name, e.reason];
        return -3;
    }
}
