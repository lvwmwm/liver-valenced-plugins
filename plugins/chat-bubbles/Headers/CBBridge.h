#pragma once

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef id _Nullable (^CBNativeMethodHandler)(NSArray *_Nonnull args);

void RegisterNativeMethod(NSString *_Nonnull name, CBNativeMethodHandler _Nonnull handler);
void UnregisterNativeMethod(NSString *_Nonnull name);

#ifdef __cplusplus
}
#endif
