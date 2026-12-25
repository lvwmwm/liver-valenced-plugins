#pragma once

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface LGTargetResolver : NSObject

+ (instancetype)shared;
- (void)install;
- (void)uninstall;
- (void)scheduleScan;
- (void)scanNow;

@end

NS_ASSUME_NONNULL_END
