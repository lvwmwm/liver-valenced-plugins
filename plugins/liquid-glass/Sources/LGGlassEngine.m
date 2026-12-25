#import "LGGlassEngine.h"
#import "LGGlassEffect.h"
#import <objc/runtime.h>

static const NSInteger kLGGlassTag = 0x4C474C53; // "LGLS"
static char kLGAppliedRoleKey;
static char kLGGlassViewKey;
static char kLGPrivateBackdropKey;
static char kLGRimLayerKey;
static char kLGHighlightLayerKey;
static char kLGOriginalBackgroundColorKey;
static char kLGOriginalLayerBackgroundColorKey;
static char kLGAppliedStyleKey;
static char kLGUpgradedEffectKey;
static char kLGUpgradedRimKey;
static char kLGInternalKey;

static UIColor *LGReducedAlphaColor(UIColor * _Nullable color, CGFloat factor) {
    if (!color) return UIColor.clearColor;
    CGFloat alpha = CGColorGetAlpha(color.CGColor);
    if (alpha <= 0.001) return UIColor.clearColor;
    return [color colorWithAlphaComponent:alpha * factor];
}

@implementation LGGlassEngine

+ (BOOL)isInternalView:(UIView *)view {
    if (!view) return YES;
    if (view.tag == kLGGlassTag) return YES;
    return [objc_getAssociatedObject(view, &kLGInternalKey) boolValue];
}

+ (BOOL)isGlassAppliedToView:(UIView *)view {
    return view && objc_getAssociatedObject(view, &kLGAppliedRoleKey) != nil;
}

+ (void)updateOriginalBackgroundColorForView:(UIView *)view color:(UIColor *)color {
    if (![self isGlassAppliedToView:view]) return;
    objc_setAssociatedObject(view, &kLGOriginalBackgroundColorKey, color ?: UIColor.clearColor,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

+ (void)applyGlassToView:(UIView *)view role:(LGRole)role {
    LGConfig *config = [LGConfig shared];
    if (!config.enabled || view == nil || view.superview == nil || [self isInternalView:view]) return;
    if (![config isRoleEnabled:role]) return;
    if (CGRectGetWidth(view.bounds) < 24 || CGRectGetHeight(view.bounds) < 20) return;

    NSNumber *existingRole = objc_getAssociatedObject(view, &kLGAppliedRoleKey);
    if (existingRole) {
        if (existingRole.unsignedIntegerValue == role) {
            [self syncView:view];
            return;
        }
        [self removeGlassFromView:view];
    }

    UIColor *originalBackground = view.backgroundColor;
    CGColorRef originalLayerBackground = view.layer.backgroundColor ? CGColorRetain(view.layer.backgroundColor) : NULL;
    objc_setAssociatedObject(view, &kLGOriginalBackgroundColorKey, originalBackground ?: UIColor.clearColor,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (originalLayerBackground) {
        objc_setAssociatedObject(view, &kLGOriginalLayerBackgroundColorKey,
                                 [NSValue valueWithPointer:originalLayerBackground], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    CGFloat factor = [config shouldUseLiquidGlass] ? config.backgroundAlpha : config.legacyBackgroundAlpha;
    UIColor *tinted = LGReducedAlphaColor(originalBackground, factor);
    view.backgroundColor = tinted;
    if (originalLayerBackground) {
        CGColorRef tintedLayer = CGColorCreateCopyWithAlpha(originalLayerBackground,
                                                            CGColorGetAlpha(originalLayerBackground) * factor);
        view.layer.backgroundColor = tintedLayer;
        CGColorRelease(tintedLayer);
    }

    // Fabric mounts RN children with insertSubview:atIndex: relative to _reactSubviews, so
    // the glass lives as a sibling directly behind the target instead of inside it.
    UIVisualEffectView *glass = [[UIVisualEffectView alloc] initWithEffect:[LGGlassEffect effectForRole:role]];
    glass.frame = view.frame;
    glass.transform = view.transform;
    glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    glass.userInteractionEnabled = NO;
    glass.clipsToBounds = YES;
    glass.tag = kLGGlassTag;
    glass.layer.cornerRadius = view.layer.cornerRadius;
    if (config.continuousCorners) glass.layer.cornerCurve = kCACornerCurveContinuous;
    objc_setAssociatedObject(glass, &kLGInternalKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [view.superview insertSubview:glass belowSubview:view];

    UIView *backdrop = [LGGlassEffect privateBackdropViewForFrame:view.frame];
    if (backdrop) {
        backdrop.transform = view.transform;
        backdrop.tag = kLGGlassTag;
        objc_setAssociatedObject(backdrop, &kLGInternalKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [view.superview insertSubview:backdrop belowSubview:glass];
        objc_setAssociatedObject(view, &kLGPrivateBackdropKey, backdrop, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    CAShapeLayer *rim = [LGGlassEffect rimLayerForBounds:glass.bounds cornerRadius:view.layer.cornerRadius];
    [glass.layer addSublayer:rim];

    CAGradientLayer *highlight = [LGGlassEffect highlightLayerForBounds:glass.bounds cornerRadius:view.layer.cornerRadius];
    [glass.contentView.layer addSublayer:highlight];

    objc_setAssociatedObject(view, &kLGAppliedRoleKey, @(role), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view, &kLGGlassViewKey, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view, &kLGRimLayerKey, rim, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view, &kLGHighlightLayerKey, highlight, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view, &kLGAppliedStyleKey,
                             @(UITraitCollection.currentTraitCollection.userInterfaceStyle),
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

+ (void)syncView:(UIView *)view {
    NSNumber *roleNumber = objc_getAssociatedObject(view, &kLGAppliedRoleKey);
    if (!roleNumber) return;
    LGRole role = (LGRole)roleNumber.unsignedIntegerValue;
    LGConfig *config = [LGConfig shared];
    if (!config.enabled || ![config isRoleEnabled:role]) {
        [self removeGlassFromView:view];
        return;
    }

    UIVisualEffectView *glass = objc_getAssociatedObject(view, &kLGGlassViewKey);
    UIView *backdrop = objc_getAssociatedObject(view, &kLGPrivateBackdropKey);
    CAShapeLayer *rim = objc_getAssociatedObject(view, &kLGRimLayerKey);
    CAGradientLayer *highlight = objc_getAssociatedObject(view, &kLGHighlightLayerKey);

    UIUserInterfaceStyle currentStyle = UITraitCollection.currentTraitCollection.userInterfaceStyle;
    NSNumber *appliedStyle = objc_getAssociatedObject(view, &kLGAppliedStyleKey);
    BOOL glassClassMatches = YES;
    if ([config shouldUseLiquidGlass]) {
        Class glassClass = NSClassFromString(@"UIGlassEffect");
        glassClassMatches = glassClass && [glass.effect isKindOfClass:glassClass];
    } else {
        glassClassMatches = [glass.effect isKindOfClass:[UIBlurEffect class]];
    }
    BOOL styleChanged = appliedStyle.integerValue != currentStyle;

    if (styleChanged || !glassClassMatches) {
        glass.effect = [LGGlassEffect effectForRole:role];
        objc_setAssociatedObject(view, &kLGAppliedStyleKey, @(currentStyle), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    if (view.superview == nil) return;
    if (glass.superview != view.superview) {
        [view.superview insertSubview:glass belowSubview:view];
        if (backdrop) [view.superview insertSubview:backdrop belowSubview:glass];
    }
    glass.frame = view.frame;
    glass.transform = view.transform;
    glass.layer.cornerRadius = view.layer.cornerRadius;
    backdrop.frame = view.frame;
    backdrop.transform = view.transform;

    CAShapeLayer *newRim = nil;
    if (styleChanged) {
        newRim = [LGGlassEffect rimLayerForBounds:glass.bounds cornerRadius:view.layer.cornerRadius];
        [rim removeFromSuperlayer];
        [glass.layer addSublayer:newRim];
        objc_setAssociatedObject(view, &kLGRimLayerKey, newRim, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        rim = newRim;
    }
    rim.frame = glass.bounds;
    rim.path = [UIBezierPath bezierPathWithRoundedRect:glass.bounds cornerRadius:view.layer.cornerRadius].CGPath;
    rim.lineWidth = config.borderWidth;

    highlight.frame = CGRectMake(0, 0, CGRectGetWidth(glass.bounds), MIN(CGRectGetHeight(glass.bounds), 36.0));
    highlight.cornerRadius = view.layer.cornerRadius;
}

+ (void)removeGlassFromView:(UIView *)view {
    UIVisualEffectView *glass = objc_getAssociatedObject(view, &kLGGlassViewKey);
    [glass removeFromSuperview];
    UIView *backdrop = objc_getAssociatedObject(view, &kLGPrivateBackdropKey);
    [backdrop removeFromSuperview];
    CAShapeLayer *rim = objc_getAssociatedObject(view, &kLGRimLayerKey);
    [rim removeFromSuperlayer];

    UIColor *originalBackground = objc_getAssociatedObject(view, &kLGOriginalBackgroundColorKey);
    if (originalBackground) view.backgroundColor = originalBackground;
    NSValue *layerColorValue = objc_getAssociatedObject(view, &kLGOriginalLayerBackgroundColorKey);
    if (layerColorValue) {
        CGColorRef color = (CGColorRef)layerColorValue.pointerValue;
        view.layer.backgroundColor = color;
        CGColorRelease(color);
    }

    const void *keys[] = {
        &kLGAppliedRoleKey, &kLGGlassViewKey, &kLGPrivateBackdropKey, &kLGRimLayerKey,
        &kLGHighlightLayerKey, &kLGOriginalBackgroundColorKey, &kLGOriginalLayerBackgroundColorKey,
        &kLGAppliedStyleKey,
    };
    for (size_t i = 0; i < sizeof(keys) / sizeof(keys[0]); i++) {
        objc_setAssociatedObject(view, keys[i], nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

+ (void)upgradeVisualEffectView:(UIVisualEffectView *)view {
    LGConfig *config = [LGConfig shared];
    if (![config isRoleEnabled:LGRoleExistingBlur] || [self isInternalView:view]) return;
    if (![view.effect isKindOfClass:[UIBlurEffect class]]) return;
    if (objc_getAssociatedObject(view, &kLGUpgradedEffectKey)) return;
    if (CGRectGetWidth(view.bounds) < 24 || CGRectGetHeight(view.bounds) < 8) return;

    objc_setAssociatedObject(view, &kLGUpgradedEffectKey, view.effect, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    view.effect = [LGGlassEffect effectForRole:LGRoleExistingBlur];

    if (config.borderWidth > 0) {
        CAShapeLayer *rim = [LGGlassEffect rimLayerForBounds:view.bounds cornerRadius:view.layer.cornerRadius];
        [view.layer addSublayer:rim];
        objc_setAssociatedObject(view, &kLGUpgradedRimKey, rim, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

+ (void)removeUpgradeFromVisualEffectView:(UIVisualEffectView *)view {
    UIVisualEffect *original = objc_getAssociatedObject(view, &kLGUpgradedEffectKey);
    if (original) {
        view.effect = original;
        objc_setAssociatedObject(view, &kLGUpgradedEffectKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CAShapeLayer *rim = objc_getAssociatedObject(view, &kLGUpgradedRimKey);
    [rim removeFromSuperlayer];
    objc_setAssociatedObject(view, &kLGUpgradedRimKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

+ (void)removeAll {
    NSArray<UIWindow *> *windows = [UIApplication sharedApplication].windows;
    for (UIWindow *window in windows) {
        NSMutableArray<UIView *> *all = [NSMutableArray array];
        [self collectViewsFrom:window into:all];
        for (UIView *view in all) {
            if (objc_getAssociatedObject(view, &kLGAppliedRoleKey)) [self removeGlassFromView:view];
            if ([view isKindOfClass:[UIVisualEffectView class]]) {
                [self removeUpgradeFromVisualEffectView:(UIVisualEffectView *)view];
            }
        }
    }
}

+ (void)collectViewsFrom:(UIView *)root into:(NSMutableArray<UIView *> *)out {
    if (!root) return;
    [out addObject:root];
    for (UIView *child in root.subviews) {
        [self collectViewsFrom:child into:out];
    }
}

@end
