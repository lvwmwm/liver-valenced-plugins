#import "LGGlassEffect.h"
#import <objc/runtime.h>
#import <objc/message.h>

@implementation LGGlassEffect

+ (BOOL)liquidGlassAvailable {
    return NSClassFromString(@"UIGlassEffect") != nil;
}

+ (UIVisualEffect *)effectForRole:(LGRole)role {
    LGConfig *config = [LGConfig shared];
    if ([config shouldUseLiquidGlass]) {
        Class glassClass = NSClassFromString(@"UIGlassEffect");
        UIVisualEffect *effect = nil;
        if (glassClass) {
            NSInteger style = [config.glassStyle isEqualToString:@"clear"] ? 1 : 0;
            if ([glassClass respondsToSelector:@selector(effectWithStyle:)]) {
                // UIGlassEffectStyle is an integer, so performSelector:withObject: cannot be used here.
                UIVisualEffect * (*factory)(id, SEL, NSInteger) =
                    (UIVisualEffect * (*)(id, SEL, NSInteger))objc_msgSend;
                effect = factory(glassClass, @selector(effectWithStyle:), style);
            }
            if (!effect && [glassClass respondsToSelector:@selector(effect)]) {
                effect = [glassClass performSelector:@selector(effect)];
            }
            if (!effect && style == 1 && [glassClass respondsToSelector:@selector(clearEffect)]) {
                effect = [glassClass performSelector:@selector(clearEffect)];
            }
            if (effect) {
                UIColor *tint = config.glassTint;
                if (tint && [effect respondsToSelector:@selector(setTintColor:)]) {
                    [effect performSelector:@selector(setTintColor:) withObject:tint];
                }
                if ([effect respondsToSelector:@selector(setInteractive:)]) {
                    void (*setInteractive)(id, SEL, BOOL) = (void (*)(id, SEL, BOOL))objc_msgSend;
                    setInteractive(effect, @selector(setInteractive:), config.glassInteractive);
                }
                return effect;
            }
        }
    }

    UIUserInterfaceStyle style = UITraitCollection.currentTraitCollection.userInterfaceStyle;
    BOOL dark = (style == UIUserInterfaceStyleDark);
    NSString *material = config.legacyMaterial;
    UIBlurEffect *blur = nil;

    if ([material isEqualToString:@"dark"] || [material isEqualToString:@"light"]) {
        blur = [UIBlurEffect effectWithStyle:dark ? UIBlurEffectStyleDark : UIBlurEffectStyleLight];
    } else if ([material isEqualToString:@"systemThinMaterial"]) {
        blur = [UIBlurEffect effectWithStyle:dark ? UIBlurEffectStyleSystemThinMaterialDark : UIBlurEffectStyleSystemThinMaterialLight];
    } else if ([material isEqualToString:@"systemMaterial"]) {
        blur = [UIBlurEffect effectWithStyle:dark ? UIBlurEffectStyleSystemMaterialDark : UIBlurEffectStyleSystemMaterialLight];
    } else if ([material isEqualToString:@"systemChromeMaterial"]) {
        blur = [UIBlurEffect effectWithStyle:dark ? UIBlurEffectStyleSystemChromeMaterialDark : UIBlurEffectStyleSystemChromeMaterialLight];
    } else {
        blur = [UIBlurEffect effectWithStyle:dark ? UIBlurEffectStyleSystemUltraThinMaterialDark : UIBlurEffectStyleSystemUltraThinMaterialLight];
    }

    if ((role & (LGRoleChatInput | LGRoleYouBar | LGRoleProfileTab)) != 0 &&
        [material isEqualToString:@"systemUltraThinMaterial"]) {
        blur = [UIBlurEffect effectWithStyle:dark ? UIBlurEffectStyleSystemThinMaterialDark : UIBlurEffectStyleSystemThinMaterialLight];
    }
    return blur;
}

+ (nullable UIView *)privateBackdropViewForFrame:(CGRect)frame {
    LGConfig *config = [LGConfig shared];
    if (!config.usePrivateBackdrop || [config shouldUseLiquidGlass]) return nil;

    Class backdropClass = NSClassFromString(@"_UIBackdropView");
    Class settingsClass = NSClassFromString(@"_UIBackdropViewSettingsUltraThinMaterial");
    if (!backdropClass || !settingsClass) return nil;

    UIView *backdrop = nil;
    @try {
        id settings = [[settingsClass alloc] init];
        if ([settings respondsToSelector:@selector(setBlurRadius:)]) {
            [settings setValue:@(config.blurRadius) forKey:@"blurRadius"];
        }
        if ([settings respondsToSelector:@selector(setSaturation:)]) {
            [settings setValue:@(config.saturation) forKey:@"saturation"];
        }
        if ([backdropClass instancesRespondToSelector:@selector(initWithSettings:)]) {
            backdrop = [[backdropClass alloc] performSelector:@selector(initWithSettings:) withObject:settings];
        }
        backdrop.frame = frame;
        backdrop.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        backdrop.userInteractionEnabled = NO;
        backdrop.clipsToBounds = YES;
    } @catch (NSException *exception) {
        return nil;
    }
    return backdrop;
}

+ (CAShapeLayer *)rimLayerForBounds:(CGRect)bounds cornerRadius:(CGFloat)radius {
    LGConfig *config = [LGConfig shared];
    BOOL dark = (UITraitCollection.currentTraitCollection.userInterfaceStyle != UIUserInterfaceStyleLight);
    CGFloat opacity = dark ? config.borderOpacityDark : config.borderOpacityLight;
    UIColor *color = dark
        ? [UIColor colorWithWhite:1.0 alpha:opacity]
        : [UIColor colorWithWhite:0.0 alpha:opacity];

    CAShapeLayer *layer = [CAShapeLayer layer];
    layer.frame = bounds;
    layer.fillColor = UIColor.clearColor.CGColor;
    layer.strokeColor = color.CGColor;
    layer.lineWidth = config.borderWidth;
    layer.contentsScale = UIScreen.mainScreen.scale;
    UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:bounds cornerRadius:radius];
    layer.path = path.CGPath;
    return layer;
}

+ (CAGradientLayer *)highlightLayerForBounds:(CGRect)bounds cornerRadius:(CGFloat)radius {
    LGConfig *config = [LGConfig shared];
    CGFloat height = MIN(CGRectGetHeight(bounds), 36.0);
    CGRect frame = CGRectMake(0, 0, CGRectGetWidth(bounds), height);
    CAGradientLayer *layer = [CAGradientLayer layer];
    layer.frame = frame;
    layer.colors = @[
        (__bridge id)[UIColor colorWithWhite:1.0 alpha:config.highlightOpacity].CGColor,
        (__bridge id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
    ];
    layer.startPoint = CGPointMake(0.5, 0.0);
    layer.endPoint = CGPointMake(0.5, 1.0);
    layer.cornerRadius = radius;
    if (config.continuousCorners) {
        layer.cornerCurve = kCACornerCurveContinuous;
    }
    return layer;
}

@end
