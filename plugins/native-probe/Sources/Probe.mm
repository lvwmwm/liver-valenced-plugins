#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#include <stdio.h>
#include <time.h>
#include <stdlib.h>

static const char *ProbeLogPath(void) {
    const char *tmp = getenv("TMPDIR");
    static char path[512];
    snprintf(path, sizeof(path), "%s/valenced-native-probe.log", tmp && *tmp ? tmp : "/tmp");
    return path;
}

static void ProbeMark(const char *stage) {
    FILE *file = fopen(ProbeLogPath(), "a");
    if (!file) return;
    time_t now = time(NULL);
    fprintf(file, "[%lld] %s\n", (long long)now, stage);
    fclose(file);
}

__attribute__((constructor)) static void ProbeDlopen(void) {
    ProbeMark("dlopen/constructor");
}

@interface ProbePlugin : NSObject
- (void)start:(id)scope;
- (void)stop:(id)scope;
@end

@implementation ProbePlugin

- (void)start:(id)scope {
    ProbeMark("ValencedPluginMain returned");
    ProbeMark("start: called");
    NSString *storage = nil;
    @try {
        storage = [scope valueForKey:@"storageDir"];
    } @catch (NSException *e) {
        storage = @"exception";
    }
    NSString *line = [NSString stringWithFormat:@"probe start storage=%@ ios=%@",
                      storage, [UIDevice currentDevice].systemVersion];
    const char *utf8 = line.UTF8String;
    if (utf8) ProbeMark(utf8);
    @try {
        [UIPasteboard generalPasteboard].string = line;
        ProbeMark("clipboard set");
    } @catch (NSException *e) {
        ProbeMark("clipboard exception");
    }
    @try {
        NSLog(@"[NativeProbe] %@", line);
        ProbeMark("NSLog called");
    } @catch (NSException *e) {
        ProbeMark("NSLog exception");
    }
}

- (void)stop:(id)scope {
    ProbeMark("stop: called");
}

@end

extern "C" __attribute__((visibility("default"))) id ValencedPluginMain(void) {
    ProbeMark("ValencedPluginMain called");
    return [[ProbePlugin alloc] init];
}
