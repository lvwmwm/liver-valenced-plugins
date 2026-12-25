#import "LGTargetResolver.h"
#import "LGGlassEngine.h"
#import "LGGlassEffect.h"
#import "LGConfig.h"
#import <dlfcn.h>
#import <objc/runtime.h>

static IMP LGSwizzleMethod(Class cls, SEL selector, IMP replacement) {
    Method method = class_getInstanceMethod(cls, selector);
    if (!method) return NULL;
    IMP original = method_getImplementation(method);
    class_replaceMethod(cls, selector, replacement, method_getTypeEncoding(method));
    return original;
}

static IMP LGSwizzleClassMethod(Class cls, SEL selector, IMP replacement) {
    return LGSwizzleMethod(object_getClass(cls), selector, replacement);
}

static char kLGOriginalTheEffectKey;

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
        // Fabric stores _props as a C++ struct; KVC simply fails and we fall back to class/accessibility info.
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

static NSString *LGAncestorIdentifiers(UIView *view, NSUInteger levels) {
    NSMutableString *out = [NSMutableString string];
    UIView *current = view;
    for (NSUInteger i = 0; i < levels && current; i++) {
        LGAppendOwnIdentifiers(current, out);
        current = current.superview;
    }
    return out;
}

static CGFloat LGSafeAreaTop(UIWindow *window) {
    return window.safeAreaInsets.top;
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
    if ([LGGlassEngine isInternalView:view]) return LGRoleNone;
    if ([LGGlassEngine isGlassAppliedToView:view]) return LGRoleNone;
    Class visualEffectViewClass = NSClassFromString(@"CustomIntensityVisualEffectView");
    if ([view isKindOfClass:[UILabel class]] ||
        [view isKindOfClass:[UIImageView class]] ||
        [view isKindOfClass:[UIButton class]] ||
        [view isKindOfClass:[UITextView class]] ||
        [view isKindOfClass:[UITextField class]] ||
        [view isKindOfClass:[UISwitch class]] ||
        [view isKindOfClass:[UISlider class]] ||
        [view isKindOfClass:[UIVisualEffectView class]] ||
        [view isKindOfClass:[UINavigationBar class]] ||
        (visualEffectViewClass && [view isKindOfClass:visualEffectViewClass])) {
        return LGRoleNone;
    }

    CGRect frame = [view convertRect:view.bounds toView:nil];
    UIWindow *window = view.window;
    CGSize win = window.bounds.size;
    if (win.width < 100 || win.height < 200) return LGRoleNone;
    CGFloat safeTop = LGSafeAreaTop(window);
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
        Class chatInputClass = NSClassFromString(@"DCDChatInput");
        Class chatInputComponentClass = NSClassFromString(@"DCDChatInputComponentView");
        BOOL isChatInput = (chatInputClass && [view isKindOfClass:chatInputClass]) ||
                           (chatInputComponentClass && [view isKindOfClass:chatInputComponentClass]);
        if (isChatInput && w >= win.width * 0.30 && maxY <= win.height - 4) {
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
        radius >= 6 && border >= 0.3 &&
        minY <= safeTop + 320) {
        return LGRoleProfileTab;
    }

    if ([config isRoleEnabled:LGRoleChatInput] &&
        ([identifiers containsString:@"chat-input"] || [identifiers containsString:@"chat_input"]) &&
        w >= win.width * 0.45 && w <= win.width + 2 &&
        h >= 36 && h <= 220 &&
        radius >= 10 &&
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

    if ([identifiers containsString:@"header"] &&
        h >= 36 && h <= 124 && w >= win.width * 0.45) {
        if ([config isRoleEnabled:LGRolePageHeader] && minY <= safeTop + 12) {
            return LGRolePageHeader;
        }
        if ([config isRoleEnabled:LGRoleHeader]) {
            return LGRoleHeader;
        }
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

static BOOL LGIsCustomIntensityBlur(id view) {
    Class cls = NSClassFromString(@"CustomIntensityVisualEffectView");
    return cls && [view isKindOfClass:cls];
}

static BOOL LGIsExcludedBlur(UIVisualEffectView *view) {
    NSString *ids = LGAncestorIdentifiers(view, 3);
    if ([ids containsString:@"spoiler"] || [ids containsString:@"Spoiler"]) return YES;
    Class spoilerClass = NSClassFromString(@"DCDSpoilerOverlayView");
    for (UIView *current = view; current; current = current.superview) {
        if (spoilerClass && [current isKindOfClass:spoilerClass]) return YES;
    }
    return NO;
}

static void (*LGOrigUIViewDidMoveToWindow)(id, SEL) = NULL;
static void (*LGOrigUIViewLayoutSubviews)(id, SEL) = NULL;
static void (*LGOrigUIViewSetBackgroundColor)(id, SEL, UIColor *) = NULL;
static void (*LGOrigVEVSetEffect)(id, SEL, UIVisualEffect *) = NULL;
static void (*LGOrigVEVDidMoveToWindow)(id, SEL) = NULL;
static void (*LGOrigSetTheEffect)(id, SEL, UIVisualEffect *) = NULL;
static id (*LGOrigBuildAppearance)(id, SEL, id, id) = NULL;

static void LGUIViewDidMoveToWindow(id self, SEL _cmd) {
    if (LGOrigUIViewDidMoveToWindow) LGOrigUIViewDidMoveToWindow(self, _cmd);
    UIView *view = (UIView *)self;
    if (view.window && ![LGGlassEngine isInternalView:view]) {
        if ([view isKindOfClass:[UIVisualEffectView class]] && !LGIsCustomIntensityBlur(view) &&
            !LGIsExcludedBlur((UIVisualEffectView *)view)) {
            [LGGlassEngine upgradeVisualEffectView:(UIVisualEffectView *)view];
        }
        [[LGTargetResolver shared] scheduleScan];
    }
}

static void LGUIViewLayoutSubviews(id self, SEL _cmd) {
    if (LGOrigUIViewLayoutSubviews) LGOrigUIViewLayoutSubviews(self, _cmd);
    UIView *view = (UIView *)self;
    if (view.window == nil || [LGGlassEngine isInternalView:view]) return;
    if ([LGGlassEngine isGlassAppliedToView:view]) {
        [LGGlassEngine syncView:view];
    }
    [[LGTargetResolver shared] scheduleScan];
}

static void LGUIViewSetBackgroundColor(id self, SEL _cmd, UIColor *color) {
    UIView *view = (UIView *)self;
    if ([LGGlassEngine isGlassAppliedToView:view] && color &&
        CGColorGetAlpha(color.CGColor) > 0.001) {
        LGConfig *config = [LGConfig shared];
        CGFloat factor = [config shouldUseLiquidGlass] ? config.backgroundAlpha : config.legacyBackgroundAlpha;
        [LGGlassEngine updateOriginalBackgroundColorForView:view color:color];
        UIColor *reduced = [color colorWithAlphaComponent:CGColorGetAlpha(color.CGColor) * factor];
        if (LGOrigUIViewSetBackgroundColor) LGOrigUIViewSetBackgroundColor(self, _cmd, reduced);
        return;
    }
    if (LGOrigUIViewSetBackgroundColor) LGOrigUIViewSetBackgroundColor(self, _cmd, color);
}

static void LGVEVSetEffect(id self, SEL _cmd, UIVisualEffect *effect) {
    if (LGOrigVEVSetEffect) LGOrigVEVSetEffect(self, _cmd, effect);
    UIVisualEffectView *view = (UIVisualEffectView *)self;
    if (view.window && !LGIsCustomIntensityBlur(view) && !LGIsExcludedBlur(view)) {
        if ([effect isKindOfClass:[UIBlurEffect class]]) {
            [LGGlassEngine removeUpgradeFromVisualEffectView:view];
        }
        [LGGlassEngine upgradeVisualEffectView:view];
    }
}

static void LGVEVDidMoveToWindow(id self, SEL _cmd) {
    if (LGOrigVEVDidMoveToWindow) LGOrigVEVDidMoveToWindow(self, _cmd);
    UIVisualEffectView *view = (UIVisualEffectView *)self;
    if (view.window && !LGIsCustomIntensityBlur(view) && !LGIsExcludedBlur(view)) {
        [LGGlassEngine upgradeVisualEffectView:view];
    }
}

static void LGSetTheEffect(id self, SEL _cmd, UIVisualEffect *effect) {
    if (!LGOrigSetTheEffect) return;
    if (!LGIsExcludedBlur((UIVisualEffectView *)self) &&
        [effect isKindOfClass:[UIBlurEffect class]] &&
        [[LGConfig shared] isRoleEnabled:LGRoleExistingBlur]) {
        objc_setAssociatedObject(self, &kLGOriginalTheEffectKey, effect, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        effect = [LGGlassEffect effectForRole:LGRoleExistingBlur];
    }
    LGOrigSetTheEffect(self, _cmd, effect);
}

static id LGBuildAppearance(id self, SEL _cmd, id arg1, id arg2) {
    id result = LGOrigBuildAppearance ? LGOrigBuildAppearance(self, _cmd, arg1, arg2) : nil;
    LGConfig *config = [LGConfig shared];
    if (result && [config isRoleEnabled:LGRolePageHeader]) {
        UINavigationBarAppearance *appearance = result;
        appearance.backgroundColor = nil;
        appearance.backgroundEffect = [config shouldUseLiquidGlass]
            ? nil
            : (UIBlurEffect *)[LGGlassEffect effectForRole:LGRolePageHeader];
    }
    return result;
}

@implementation LGTargetResolver {
    BOOL _installed;
    BOOL _scanScheduled;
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
    if (_installed) return;
    // Guest IMPs installed into host UIKit classes recurse through Shelled's host-call bridge.
    if (dlsym(RTLD_DEFAULT, "shelled_default_interpreter") != NULL) {
        NSLog(@"[LiquidGlass] Shelled runtime detected, skipping host UIView swizzles");
        return;
    }
    _installed = YES;
    LGOrigUIViewDidMoveToWindow = (void (*)(id, SEL))LGSwizzleMethod([UIView class], @selector(didMoveToWindow), (IMP)LGUIViewDidMoveToWindow);
    LGOrigUIViewLayoutSubviews = (void (*)(id, SEL))LGSwizzleMethod([UIView class], @selector(layoutSubviews), (IMP)LGUIViewLayoutSubviews);
    LGOrigUIViewSetBackgroundColor = (void (*)(id, SEL, UIColor *))LGSwizzleMethod([UIView class], @selector(setBackgroundColor:), (IMP)LGUIViewSetBackgroundColor);
    LGOrigVEVSetEffect = (void (*)(id, SEL, UIVisualEffect *))LGSwizzleMethod([UIVisualEffectView class], @selector(setEffect:), (IMP)LGVEVSetEffect);
    LGOrigVEVDidMoveToWindow = (void (*)(id, SEL))LGSwizzleMethod([UIVisualEffectView class], @selector(didMoveToWindow), (IMP)LGVEVDidMoveToWindow);
    Class customBlur = NSClassFromString(@"CustomIntensityVisualEffectView");
    if (customBlur) {
        LGOrigSetTheEffect = (void (*)(id, SEL, UIVisualEffect *))LGSwizzleMethod(customBlur, @selector(setTheEffect:), (IMP)LGSetTheEffect);
    }
    Class headerConfig = NSClassFromString(@"RNSScreenStackHeaderConfig");
    if (headerConfig) {
        LGOrigBuildAppearance = (id (*)(id, SEL, id, id))LGSwizzleClassMethod(headerConfig, @selector(buildAppearance:withConfig:), (IMP)LGBuildAppearance);
    }
    [self scheduleScan];
}

- (void)uninstall {
    if (!_installed) return;
    _installed = NO;
    NSUInteger budget = 6000;
    for (UIWindow *window in [UIApplication sharedApplication].windows) {
        NSMutableArray<UIView *> *views = [NSMutableArray array];
        LGCollectAllViews(window, views, &budget);
        for (UIView *view in views) {
            UIVisualEffect *original = objc_getAssociatedObject(view, &kLGOriginalTheEffectKey);
            if (original && LGOrigSetTheEffect) {
                LGOrigSetTheEffect(view, @selector(setTheEffect:), original);
                objc_setAssociatedObject(view, &kLGOriginalTheEffectKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        }
    }
    // Keep swizzles installed for the process lifetime to avoid dangling IMPs in other hooks.
    [LGGlassEngine removeAll];
}

- (void)scheduleScan {
    if (!_installed) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->_scanScheduled) return;
        self->_scanScheduled = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)([LGConfig shared].scanDebounce * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            self->_scanScheduled = NO;
            [self scanNow];
        });
    });
}

- (void)scanNow {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self scanNow];
        });
        return;
    }
    LGConfig *config = [LGConfig shared];
    if (!config.enabled) {
        [LGGlassEngine removeAll];
        return;
    }

    NSUInteger budget = 6000;
    for (UIWindow *window in [UIApplication sharedApplication].windows) {
        NSMutableArray<UIView *> *views = [NSMutableArray array];
        LGCollectAllViews(window, views, &budget);
        if (budget == 0) break;
        for (UIView *view in views) {
            if ([view isKindOfClass:[UIVisualEffectView class]] && !LGIsCustomIntensityBlur(view) &&
                !LGIsExcludedBlur((UIVisualEffectView *)view)) {
                [LGGlassEngine upgradeVisualEffectView:(UIVisualEffectView *)view];
                continue;
            }
            LGRole role = LGClassifyView(view);
            if (role != LGRoleNone) {
                UIView *target = LGResolveTarget(view, role);
                [LGGlassEngine applyGlassToView:target role:role];
                if (config.debugLog) NSLog(@"[LiquidGlass] applied %@ to %@", LGRoleName(role), NSStringFromClass([target class]));
            }
        }
    }
}

@end
