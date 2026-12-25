#import "LGTargetResolver.h"
#import "LGBridge.h"
#import "LGGlassEngine.h"
#import "LGGlassEffect.h"
#import "LGConfig.h"
#import <objc/runtime.h>

static void LGAppendOwnIdentifiers(UIView *view, NSMutableString *out) {
    [out appendFormat:@" %@ ", NSStringFromClass([view class])];
    NSString *identifier = view.accessibilityIdentifier;
    if (identifier.length) [out appendFormat:@" %@ ", identifier];
    NSString *label = view.accessibilityLabel;
    if (label.length) [out appendFormat:@" %@ ", label];
    @try {
        id nativeID = [view valueForKey:@"nativeID"] ?: [view valueForKey:@"nativeId"];
        if ([nativeID isKindOfClass:[NSString class]]) [out appendFormat:@" %@ ", nativeID];
        id props = [view valueForKey:@"_props"];
        if ([props isKindOfClass:[NSDictionary class]]) {
            NSString *propNativeID = props[@"nativeID"];
            NSString *propTestID = props[@"testID"];
            if ([propNativeID isKindOfClass:[NSString class]]) [out appendFormat:@" %@ ", propNativeID];
            if ([propTestID isKindOfClass:[NSString class]]) [out appendFormat:@" %@ ", propTestID];
        }
    } @catch (NSException *exception) {
        // Fabric keeps _props as a C++ struct, so KVC fails and we fall back to class/accessibility info.
    }
}

static void LGCollectDescendantIdentifiers(UIView *view, NSUInteger depth, NSUInteger *budget, NSMutableString *out) {
    if (depth == 0 || *budget == 0) return;
    for (UIView *child in view.subviews) {
        if (*budget == 0) break;
        (*budget)--;
        LGAppendOwnIdentifiers(child, out);
        LGCollectDescendantIdentifiers(child, depth - 1, budget, out);
    }
}

static BOOL LGContainsTextInput(UIView *view, NSUInteger depth, NSUInteger *budget) {
    if (depth == 0 || *budget == 0) return NO;
    for (UIView *child in view.subviews) {
        if (*budget == 0) break;
        (*budget)--;
        NSString *name = NSStringFromClass([child class]);
        if ([child isKindOfClass:[UITextView class]] ||
            [child isKindOfClass:[UITextField class]] ||
            [name containsString:@"TextInput"]) {
            return YES;
        }
        if (LGContainsTextInput(child, depth - 1, budget)) return YES;
    }
    return NO;
}

static NSUInteger LGCountLabels(UIView *view, NSUInteger depth, NSUInteger *budget) {
    if (depth == 0 || *budget == 0) return 0;
    NSUInteger count = 0;
    for (UIView *child in view.subviews) {
        if (*budget == 0) break;
        (*budget)--;
        if ([child isKindOfClass:[UILabel class]]) count++;
        count += LGCountLabels(child, depth - 1, budget);
    }
    return count;
}

static void LGCollectAllViews(UIView *root, NSMutableArray<UIView *> *out, NSUInteger *budget) {
    if (!root || *budget == 0) return;
    [out addObject:root];
    (*budget)--;
    for (UIView *child in root.subviews) {
        if (*budget == 0) break;
        LGCollectAllViews(child, out, budget);
    }
}

static BOOL LGHasVisibleOpaqueBackground(UIView *view) {
    UIColor *color = view.backgroundColor;
    BOOL visible = color && CGColorGetAlpha(color.CGColor) >= 0.45;
    CGColorRef layerColor = view.layer.backgroundColor;
    if (!visible && layerColor) visible = CGColorGetAlpha(layerColor) >= 0.45;
    return visible;
}

static LGRole LGClassifyView(UIView *view) {
    if (!view || view.window == nil) return LGRoleNone;
    if ([LGGlassEngine isInternalView:view] || [LGGlassEngine isGlassAppliedToView:view]) return LGRoleNone;
    Class customBlur = NSClassFromString(@"CustomIntensityVisualEffectView");
    if ([view isKindOfClass:[UILabel class]] ||
        [view isKindOfClass:[UIImageView class]] ||
        [view isKindOfClass:[UIButton class]] ||
        [view isKindOfClass:[UITextView class]] ||
        [view isKindOfClass:[UITextField class]] ||
        [view isKindOfClass:[UISwitch class]] ||
        [view isKindOfClass:[UISlider class]] ||
        [view isKindOfClass:[UIVisualEffectView class]] ||
        [view isKindOfClass:[UINavigationBar class]] ||
        (customBlur && [view isKindOfClass:customBlur])) {
        return LGRoleNone;
    }

    CGRect frame = [view convertRect:view.bounds toView:nil];
    UIWindow *window = view.window;
    CGSize win = window.bounds.size;
    if (win.width < 100 || win.height < 200) return LGRoleNone;
    CGFloat safeTop = window.safeAreaInsets.top;
    CGFloat w = CGRectGetWidth(frame);
    CGFloat h = CGRectGetHeight(frame);
    CGFloat minY = CGRectGetMinY(frame);
    CGFloat maxY = CGRectGetMaxY(frame);
    CGFloat radius = view.layer.cornerRadius;
    CGFloat border = view.layer.borderWidth;
    if (w < 32 || h < 20 || h > 240) return LGRoleNone;
    if (minY > win.height - 4 || maxY < 0) return LGRoleNone;

    NSMutableString *ids = [NSMutableString string];
    LGAppendOwnIdentifiers(view, ids);
    NSUInteger budget = 90;
    LGCollectDescendantIdentifiers(view, 5, &budget, ids);
    NSString *identifiers = ids;
    LGConfig *config = [LGConfig shared];

    if ([config isRoleEnabled:LGRoleChatInput]) {
        Class chatInput = NSClassFromString(@"DCDChatInput");
        Class chatComponent = NSClassFromString(@"DCDChatInputComponentView");
        if (((chatInput && [view isKindOfClass:chatInput]) ||
             (chatComponent && [view isKindOfClass:chatComponent])) &&
            w >= win.width * 0.30 && maxY <= win.height - 4) {
            return LGRoleChatInput;
        }
    }

    if ([config isRoleEnabled:LGRoleYouBar] &&
        [identifiers containsString:@"you_bar"] &&
        w >= 60 && w <= 340 && h >= 36 && h <= 84 &&
        radius >= 12 && border >= 0.3 &&
        maxY >= win.height - 130 && maxY <= win.height - 6) {
        return LGRoleYouBar;
    }

    if ([config isRoleEnabled:LGRoleProfileTab] &&
        [identifiers containsString:@"you_tab"] &&
        w >= 160 && h >= 40 && h <= 132 &&
        radius >= 6 && border >= 0.3 && minY <= safeTop + 320) {
        return LGRoleProfileTab;
    }

    if ([config isRoleEnabled:LGRoleChatInput] &&
        ([identifiers containsString:@"chat-input"] || [identifiers containsString:@"chat_input"]) &&
        w >= win.width * 0.45 && w <= win.width + 2 &&
        h >= 36 && h <= 220 && radius >= 10 &&
        minY >= win.height * 0.30 && maxY <= win.height - 4) {
        return LGRoleChatInput;
    }

    if ([config isRoleEnabled:LGRoleSticky] &&
        ([identifiers containsString:@"sticky"] ||
         [identifiers containsString:@"quest-dock"] ||
         [identifiers containsString:@"tab-bar"] ||
         [identifiers containsString:@"tabs-anchor"]) &&
        h >= 24 && h <= 140 && w >= win.width * 0.4 &&
        LGHasVisibleOpaqueBackground(view)) {
        return LGRoleSticky;
    }

    if ([identifiers containsString:@"header"] && h >= 36 && h <= 124 && w >= win.width * 0.45) {
        if ([config isRoleEnabled:LGRolePageHeader] && minY <= safeTop + 12) return LGRolePageHeader;
        if ([config isRoleEnabled:LGRoleHeader]) return LGRoleHeader;
    }

    if (!LGHasVisibleOpaqueBackground(view)) return LGRoleNone;

    BOOL chatGeometry = [config isRoleEnabled:LGRoleChatInput] &&
        w >= win.width * 0.45 && h >= 36 && h <= 220 &&
        radius >= 12 && minY >= win.height * 0.30 && maxY <= win.height - 4;
    BOOL youBarGeometry = [config isRoleEnabled:LGRoleYouBar] &&
        w >= 60 && w <= 340 && h >= 38 && h <= 76 &&
        radius >= 14 && border >= 0.3 &&
        maxY >= win.height - 130 && maxY <= win.height - 6;
    BOOL profileTabGeometry = [config isRoleEnabled:LGRoleProfileTab] &&
        w >= 180 && h >= 44 && h <= 128 &&
        radius >= 6 && border >= 0.3 && minY <= safeTop + 280;
    BOOL headerGeometry = [config isRoleEnabled:LGRolePageHeader] &&
        minY <= safeTop + 8 && h >= 40 && h <= 116 && w >= win.width * 0.62;

    UIScrollView *parentScroll = [view.superview isKindOfClass:[UIScrollView class]] ? (UIScrollView *)view.superview : nil;
    BOOL stickyGeometry = NO;
    if (parentScroll && [config isRoleEnabled:LGRoleSticky]) {
        CGFloat topVisible = parentScroll.contentOffset.y + parentScroll.adjustedContentInset.top;
        CGFloat bottomVisible = parentScroll.contentOffset.y + CGRectGetHeight(parentScroll.bounds) - parentScroll.adjustedContentInset.bottom;
        BOOL pinnedTop = fabs(CGRectGetMinY(view.frame) - topVisible) <= 6.0;
        BOOL pinnedBottom = fabs(CGRectGetMaxY(view.frame) - bottomVisible) <= 6.0;
        stickyGeometry = (pinnedTop || pinnedBottom) &&
            w >= CGRectGetWidth(parentScroll.bounds) * 0.65 && h >= 24 && h <= 140;
    }

    if (!chatGeometry && !youBarGeometry && !profileTabGeometry && !headerGeometry && !stickyGeometry) {
        return LGRoleNone;
    }
    NSUInteger inputBudget = 90;
    BOOL containsTextInput = (chatGeometry || youBarGeometry || profileTabGeometry || headerGeometry)
        ? LGContainsTextInput(view, 5, &inputBudget) : NO;
    NSUInteger labelBudget = 80;
    NSUInteger labels = (profileTabGeometry || headerGeometry || stickyGeometry)
        ? LGCountLabels(view, 5, &labelBudget) : 0;

    if (chatGeometry && containsTextInput) return LGRoleChatInput;
    if (youBarGeometry && !containsTextInput) return LGRoleYouBar;
    if (profileTabGeometry && !containsTextInput && labels >= 3) return LGRoleProfileTab;
    if (headerGeometry && labels >= 1 && !containsTextInput) return LGRolePageHeader;
    if (stickyGeometry && labels >= 1) return LGRoleSticky;
    return LGRoleNone;
}

static UIView *LGResolveTarget(UIView *view, LGRole role) {
    if (role != LGRoleChatInput) return view;
    CGFloat minWidth = view.window.bounds.size.width * 0.45;
    UIView *target = view;
    for (NSUInteger i = 0; i < 5 && target.superview; i++) {
        UIView *parent = target.superview;
        if (parent.layer.cornerRadius >= 10 &&
            CGRectGetWidth(parent.frame) >= minWidth &&
            CGRectGetHeight(parent.frame) >= 36 && CGRectGetHeight(parent.frame) <= 220) {
            return parent;
        }
        target = parent;
    }
    return view;
}

static BOOL LGIsExcludedBlur(UIVisualEffectView *view) {
    Class spoiler = NSClassFromString(@"DCDSpoilerOverlayView");
    for (UIView *current = view; current; current = current.superview) {
        if (spoiler && [current isKindOfClass:spoiler]) return YES;
        NSString *identifier = current.accessibilityIdentifier.lowercaseString;
        if ([identifier containsString:@"spoiler"]) return YES;
        NSString *className = NSStringFromClass([current class]).lowercaseString;
        if ([className containsString:@"spoiler"]) return YES;
    }
    return NO;
}

static UIVisualEffect *LGUpgradedEffect(UIVisualEffect *effect, id owner) {
    if (![[LGConfig shared] isRoleEnabled:LGRoleExistingBlur]) return effect;
    if (![effect isKindOfClass:[UIBlurEffect class]]) return effect;
    if ([owner isKindOfClass:[UIVisualEffectView class]] && LGIsExcludedBlur(owner)) return effect;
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

static NSString *LGLastStatus = @"";

static void LGCopyStatusToClipboard(void) {
    if (![[LGConfig shared] clipboardDiagnostics]) return;
    NSString *text = LGLastStatus.length ? LGLastStatus : @"[LiquidGlass] no scan status yet";
    UIPasteboard.generalPasteboard.string = text;
    NSLog(@"[LiquidGlass] copied diagnostics to clipboard");
}

static void LGScanOnce(void) {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ LGScanOnce(); });
        return;
    }
    LGConfig *config = [LGConfig shared];
    if (!config.enabled) return;

    static NSUInteger lastStatusTick = 0;
    NSUInteger tick = (NSUInteger)([NSDate timeIntervalSinceReferenceDate] / 2.0);
    BOOL writeStatus = tick != lastStatusTick || config.debugLog;
    if (writeStatus) lastStatusTick = tick;

    NSUInteger budget = 6000;
    NSUInteger scanned = 0;
    NSUInteger applied = 0;
    NSMutableString *status = [NSMutableString string];
    [status appendFormat:@"LiquidGlass | glass=%@ | privateBackdrop=%@ | enabledRoles=0x%lx\n",
     [LGGlassEffect liquidGlassAvailable] ? @"UIGlassEffect" : @"material",
     config.usePrivateBackdrop ? @"YES" : @"NO", (unsigned long)config.enabledRoles];

    for (UIWindow *window in [UIApplication sharedApplication].windows) {
        NSMutableArray<UIView *> *views = [NSMutableArray array];
        LGCollectAllViews(window, views, &budget);
        if (budget == 0) break;
        for (UIView *view in views) {
            scanned++;
            if ([LGGlassEngine isGlassAppliedToView:view]) {
                applied++;
                [LGGlassEngine syncView:view];
                continue;
            }
            if ([view isKindOfClass:[UIVisualEffectView class]]) continue;
            LGRole role = LGClassifyView(view);
            if (role != LGRoleNone) {
                UIView *target = LGResolveTarget(view, role);
                [LGGlassEngine applyGlassToView:target role:role];
                applied++;
                NSString *line = [NSString stringWithFormat:@"[LiquidGlass] applied %@ to %@ frame=%.0fx%.0f@%.0f,%.0f bg=%@",
                                  LGRoleName(role), NSStringFromClass([target class]),
                                  CGRectGetWidth(target.frame), CGRectGetHeight(target.frame),
                                  CGRectGetMinX(target.frame), CGRectGetMinY(target.frame),
                                  target.backgroundColor ?: @"nil"];
                if (config.debugLog) NSLog(@"%@", line);
                [status appendFormat:@"%@\n", line];
            }
        }
    }
    if (writeStatus) {
        [status insertString:[NSString stringWithFormat:@"scanned=%lu applied=%lu\n",
                              (unsigned long)scanned, (unsigned long)applied] atIndex:0];
        LGLastStatus = [status copy];
        if (config.storageDir.length) {
            [status writeToFile:[config storagePathForFile:@"liquid-glass-status.txt"]
                     atomically:YES encoding:NSUTF8StringEncoding error:nil];
        }
    }
}

@implementation LGTargetResolver {
    dispatch_source_t _timer;
}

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
    RegisterNativeMethod(@"liver.liquid-glass.status", ^id(NSArray *args) {
        NSString *path = [[LGConfig shared] storagePathForFile:@"liquid-glass-status.txt"];
        return [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil] ?: @"";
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

    if (_timer) return;
    _timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(_timer, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), NSEC_PER_SEC / 2, NSEC_PER_SEC / 10);
    dispatch_source_set_event_handler(_timer, ^{ LGScanOnce(); });
    dispatch_resume(_timer);
    LGScanOnce();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        LGScanOnce();
        LGCopyStatusToClipboard();
    });
}

- (void)uninstall {
    if (_timer) {
        dispatch_source_cancel(_timer);
        _timer = nil;
    }
    UnregisterNativeMethod(@"liver.liquid-glass.apply");
    UnregisterNativeMethod(@"liver.liquid-glass.remove");
    UnregisterNativeMethod(@"liver.liquid-glass.status");
    [LGGlassEngine removeAll];
}

- (void)scheduleScan {}

- (void)scanNow {
    LGScanOnce();
}

@end
