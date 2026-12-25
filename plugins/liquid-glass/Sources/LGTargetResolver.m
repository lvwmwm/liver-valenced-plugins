#import "LGTargetResolver.h"
#import "LGBridge.h"
#import "LGGlassEngine.h"
#import "LGGlassEffect.h"
#import "LGConfig.h"
#import <objc/runtime.h>

static UIVisualEffect *LGUpgradedEffect(UIVisualEffect *effect, id owner) {
    LGConfig *config = [LGConfig shared];
    if (![config isRoleEnabled:LGRoleExistingBlur]) return effect;
    if (![effect isKindOfClass:[UIBlurEffect class]]) return effect;
    for (UIView *view = owner; [view isKindOfClass:[UIView class]]; view = view.superview) {
        NSString *identifier = view.accessibilityIdentifier.lowercaseString;
        if ([identifier containsString:@"spoiler"]) return effect;
        NSString *className = NSStringFromClass([view class]).lowercaseString;
        if ([className containsString:@"spoiler"]) return effect;
    }
    return [LGGlassEffect effectForRole:LGRoleExistingBlur];
}

static LGRole LGRoleFromName(NSString *name) {
    if ([name isEqualToString:@"pageHeader"]) return LGRolePageHeader;
    if ([name isEqualToString:@"header"]) return LGRoleHeader;
    if ([name isEqualToString:@"sticky"]) return LGRoleSticky;
    if ([name isEqualToString:@"chatInput"]) return LGRoleChatInput;
    if ([name isEqualToString:@"youBar"]) return LGRoleYouBar;
    if ([name isEqualToString:@"profileTab"]) return LGRoleProfileTab;
    return LGRoleNone;
}

static UIView *LGViewWithReactTag(NSNumber *tag) {
    if (![tag isKindOfClass:[NSNumber class]]) return nil;
    NSMutableArray<UIView *> *stack = [NSMutableArray array];
    for (UIWindow *window in [UIApplication sharedApplication].windows) {
        [stack addObject:window];
        while (stack.count) {
            UIView *view = stack.lastObject;
            [stack removeLastObject];
            NSNumber *reactTag = nil;
            if ([view respondsToSelector:@selector(reactTag)]) {
                reactTag = [view performSelector:@selector(reactTag)];
            } else {
                @try {
                    reactTag = [view valueForKey:@"reactTag"];
                } @catch (NSException *exception) {
                    reactTag = nil;
                }
            }
            if ([reactTag isKindOfClass:[NSNumber class]] && [reactTag isEqualToNumber:tag]) return view;
            [stack addObjectsFromArray:view.subviews];
        }
    }
    return nil;
}

static void LGInstallBlockHooks(void) {
    static BOOL installed = NO;
    if (installed) return;
    installed = YES;

    // Discord's DCDVisualEffectView owns a CustomIntensityVisualEffectView whose
    // layoutSubviews re-applies _theEffect through a UIViewPropertyAnimator.
    Class customBlur = NSClassFromString(@"CustomIntensityVisualEffectView");
    if (customBlur) {
        Method method = class_getInstanceMethod(customBlur, @selector(setTheEffect:));
        if (method) {
            IMP original = method_getImplementation(method);
            IMP replacement = imp_implementationWithBlock(^(id self, UIVisualEffect *effect) {
                ((void (*)(id, SEL, id))original)(self, @selector(setTheEffect:), LGUpgradedEffect(effect, self));
            });
            method_setImplementation(method, replacement);
        }
    }

    // react-native-screens builds UINavigationBarAppearance for native page headers.
    Class headerConfig = NSClassFromString(@"RNSScreenStackHeaderConfig");
    if (headerConfig) {
        Method method = class_getClassMethod(headerConfig, @selector(buildAppearance:withConfig:));
        if (method) {
            IMP original = method_getImplementation(method);
            IMP replacement = imp_implementationWithBlock(^id(id self, id arg1, id arg2) {
                id result = ((id (*)(id, SEL, id, id))original)(self, @selector(buildAppearance:withConfig:), arg1, arg2);
                LGConfig *config = [LGConfig shared];
                if (result && [config isRoleEnabled:LGRolePageHeader]) {
                    UINavigationBarAppearance *appearance = result;
                    appearance.backgroundColor = nil;
                    appearance.backgroundEffect = [config shouldUseLiquidGlass]
                        ? nil
                        : (UIBlurEffect *)[LGGlassEffect effectForRole:LGRolePageHeader];
                }
                return result;
            });
            method_setImplementation(method, replacement);
        }
    }
}

@implementation LGTargetResolver

+ (instancetype)shared {
    static LGTargetResolver *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[self alloc] init];
    });
    return instance;
}

- (void)install {
    LGInstallBlockHooks();
    RegisterNativeMethod(@"liver.liquid-glass.apply", ^id(NSArray *args) {
        if (args.count < 2) return @{@"applied": @NO};
        UIView *view = LGViewWithReactTag(args[0]);
        LGRole role = [args[1] isKindOfClass:[NSString class]] ? LGRoleFromName(args[1]) : LGRoleNone;
        if (view && role != LGRoleNone) {
            [LGGlassEngine applyGlassToView:view role:role];
            return @{@"applied": @YES};
        }
        return @{@"applied": @NO};
    });
    RegisterNativeMethod(@"liver.liquid-glass.remove", ^id(NSArray *args) {
        if (args.count < 1) return @{@"removed": @NO};
        UIView *view = LGViewWithReactTag(args[0]);
        if (view) {
            [LGGlassEngine removeGlassFromView:view];
            return @{@"removed": @YES};
        }
        return @{@"removed": @NO};
    });
}

- (void)uninstall {
    UnregisterNativeMethod(@"liver.liquid-glass.apply");
    UnregisterNativeMethod(@"liver.liquid-glass.remove");
    [LGGlassEngine removeAll];
}

- (void)scheduleScan {}

- (void)scanNow {}

@end
