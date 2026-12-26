#pragma once

#import <Foundation/Foundation.h>

typedef id _Nullable (^CBNativeMethodHandler)(NSArray *_Nonnull args);

void RegisterNativeMethod(NSString *_Nonnull name, CBNativeMethodHandler _Nonnull handler);
void UnregisterNativeMethod(NSString *_Nonnull name);
