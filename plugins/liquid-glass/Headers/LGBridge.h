#pragma once

#import <Foundation/Foundation.h>

typedef id _Nullable (^LGNativeMethodHandler)(NSArray *_Nonnull args);

void RegisterNativeMethod(NSString *_Nonnull name, LGNativeMethodHandler _Nonnull handler);
void UnregisterNativeMethod(NSString *_Nonnull name);
