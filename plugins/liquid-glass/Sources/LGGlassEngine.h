#pragma once

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "LGConfig.h"

NS_ASSUME_NONNULL_BEGIN

@interface LGGlassEngine : NSObject

+ (BOOL)isInternalView:(UIView *)view;
+ (BOOL)isGlassAppliedToView:(UIView *)view;
+ (void)applyGlassToView:(UIView *)view role:(LGRole)role;
+ (void)syncView:(UIView *)view;
+ (void)removeGlassFromView:(UIView *)view;
+ (void)upgradeVisualEffectView:(UIVisualEffectView *)view;
+ (void)removeUpgradeFromVisualEffectView:(UIVisualEffectView *)view;
+ (void)removeAll;

@end

NS_ASSUME_NONNULL_END
