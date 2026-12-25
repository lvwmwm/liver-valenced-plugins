#pragma once

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "LGConfig.h"

NS_ASSUME_NONNULL_BEGIN

@interface LGGlassEffect : NSObject

+ (BOOL)liquidGlassAvailable;
+ (UIVisualEffect *)effectForRole:(LGRole)role;
+ (nullable UIView *)privateBackdropViewForFrame:(CGRect)frame;
+ (CAShapeLayer *)rimLayerForBounds:(CGRect)bounds cornerRadius:(CGFloat)radius;
+ (CAGradientLayer *)highlightLayerForBounds:(CGRect)bounds cornerRadius:(CGFloat)radius;

@end

NS_ASSUME_NONNULL_END
