#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "LGConfig.h"
#import "LGGlassEngine.h"
#import "LGGlassEffect.h"
#import "LGTargetResolver.h"
#include <stdio.h>
#include <time.h>
#include <stdlib.h>

static const char *LGProbePath(void) {
    const char *tmp = getenv("TMPDIR");
    static char path[512];
    snprintf(path, sizeof(path), "%s/valenced-liquid-glass-probe.log", tmp && *tmp ? tmp : "/tmp");
    return path;
}

static void LGProbe(const char *stage) {
    FILE *file = fopen(LGProbePath(), "a");
    if (!file) return;
    fprintf(file, "[%lld] %s\n", (long long)time(NULL), stage);
    fclose(file);
}

static void LGClipboard(NSString *text) {
    @try {
        [UIPasteboard generalPasteboard].string = text;
    } @catch (NSException *e) {}
}

__attribute__((constructor)) static void LGConstructor(void) {
    LGProbe("constructor");
}

@interface LGPlugin : NSObject
- (void)start:(id)scope;
- (void)stop:(id)scope;
@end

@implementation LGPlugin

- (void)start:(id)scope {
    LGProbe("start: entered");
    LGClipboard(@"[LiquidGlass] start entered v2.4.0");

    NSString *storageDir = nil;
    @try {
        storageDir = [scope valueForKey:@"storageDir"] ?: [scope valueForKey:@"storagePath"];
    } @catch (NSException *exception) {
        storageDir = nil;
    }
    if (storageDir.length == 0) {
        storageDir = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/liquid-glass"];
    }
    LGClipboard([NSString stringWithFormat:@"[LiquidGlass] storage=%@", storageDir]);
    LGProbe("storage resolved");

    @try {
        LGConfig *config = [LGConfig shared];
        LGProbe("LGConfig shared");
        [config loadFromStorageDir:storageDir];
        LGProbe("config loaded");

        [[LGTargetResolver shared] install];
        LGProbe("resolver installed");

        NSString *line = [NSString stringWithFormat:@"[LiquidGlass] started, iOS %@, %@, roles=0x%lx, storage=%@",
                          [UIDevice currentDevice].systemVersion,
                          [LGGlassEffect liquidGlassAvailable] ? @"UIGlassEffect" : @"material fallback",
                          (unsigned long)config.enabledRoles, storageDir];
        NSLog(@"%@", line);
        LGClipboard(line);
        LGProbe("started");
    } @catch (NSException *exception) {
        NSString *errorLine = [NSString stringWithFormat:@"[LiquidGlass] start error: %@: %@",
                               exception.name, exception.reason];
        LGClipboard(errorLine);
        LGProbe(errorLine.UTF8String);
        @throw;
    }
}

- (void)stop:(id)scope {
    LGProbe("stop: called");
    [[LGTargetResolver shared] uninstall];
}

@end

extern "C" __attribute__((visibility("default"))) id ValencedPluginMain(void) {
    LGProbe("ValencedPluginMain");
    return [[LGPlugin alloc] init];
}
