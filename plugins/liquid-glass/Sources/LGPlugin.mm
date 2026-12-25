#import <Foundation/Foundation.h>
#import "LGConfig.h"
#import "LGGlassEngine.h"
#import "LGGlassEffect.h"
#import "LGTargetResolver.h"

// Valenced's native plugin ABI only requires -start:(PluginScope *) and an exported
// ValencedPluginMain symbol returning the plugin instance. Keeping the scope type `id`
// avoids duplicating host classes/protocols in this dylib.
@interface LGPlugin : NSObject
- (void)start:(id)scope;
- (void)stop:(id)scope;
@end

@implementation LGPlugin

- (void)start:(id)scope {
    NSString *storageDir = nil;
    @try {
        storageDir = [scope valueForKey:@"storageDir"] ?: [scope valueForKey:@"storagePath"];
    } @catch (NSException *exception) {
        storageDir = nil;
    }
    if (storageDir.length == 0) {
        storageDir = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/liquid-glass"];
    }

    @try {
        LGConfig *config = [LGConfig shared];
        [config loadFromStorageDir:storageDir];
        [[LGTargetResolver shared] install];

        NSString *startLine = [NSString stringWithFormat:@"[LiquidGlass] started, iOS %@, %@, roles=0x%lx, storage=%@\n",
                               [UIDevice currentDevice].systemVersion,
                               [LGGlassEffect liquidGlassAvailable] ? @"UIGlassEffect" : @"material fallback",
                               (unsigned long)config.enabledRoles, storageDir];
        NSLog(@"%@", startLine);
        if (config.clipboardDiagnostics) UIPasteboard.generalPasteboard.string = startLine;
        [startLine writeToFile:[config storagePathForFile:@"liquid-glass-status.txt"]
                    atomically:YES encoding:NSUTF8StringEncoding error:nil];
    } @catch (NSException *exception) {
        NSString *errorLine = [NSString stringWithFormat:@"[LiquidGlass] start error: %@: %@",
                               exception.name, exception.reason];
        UIPasteboard.generalPasteboard.string = errorLine;
        @throw;
    }
}

- (void)stop:(id)scope {
    [[LGTargetResolver shared] uninstall];
    NSLog(@"[LiquidGlass] stopped");
}

@end

extern "C" __attribute__((visibility("default"))) id ValencedPluginMain(void) {
    return [[LGPlugin alloc] init];
}
