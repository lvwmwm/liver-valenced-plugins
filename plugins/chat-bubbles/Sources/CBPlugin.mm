#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "CBBridge.h"
#include <stdio.h>
#include <time.h>
#include <stdlib.h>

#ifndef CHAT_BUBBLES_VERSION
#define CHAT_BUBBLES_VERSION @"dev"
#endif

static void CBLog(const char *stage) {
    const char *tmp = getenv("TMPDIR");
    char path[512];
    snprintf(path, sizeof(path), "%s/valenced-chat-bubbles.log", tmp && *tmp ? tmp : "/tmp");
    FILE *f = fopen(path, "a");
    if (!f) return;
    fprintf(f, "[%lld] %s\n", (long long)time(NULL), stage);
    fclose(f);
}

static void CBClipboard(NSString *text) {
    @try { [UIPasteboard generalPasteboard].string = text; } @catch (NSException *e) {}
}

NS_ASSUME_NONNULL_BEGIN

static const NSInteger CBBubbleTag = 0x0cbb11;
static const NSInteger CBBlurTag = 0x0cbb12;

typedef NS_ENUM(NSInteger, CBLayout) {
    CBLayoutDynamic,
    CBLayoutCard,
};

@interface CBAppearance : NSObject
@property (nonatomic, assign) CGFloat radius;
@property (nonatomic, assign) CGFloat horizontalPadding;
@property (nonatomic, assign) CGFloat verticalPadding;
@property (nonatomic, assign) CGFloat red;
@property (nonatomic, assign) CGFloat green;
@property (nonatomic, assign) CGFloat blue;
@property (nonatomic, assign) CGFloat alpha;
@property (nonatomic, assign) CGFloat blurRadius;
@property (nonatomic, assign) CBLayout layout;
@property (nonatomic, strong, nullable) UIColor *outlineColor;
@property (nonatomic, assign) CGFloat outlineWidth;
@end

@implementation CBAppearance
- (instancetype)init {
    self = [super init];
    if (self) {
        _radius = 16;
        _horizontalPadding = 14;
        _verticalPadding = 10;
        _red = 0;
        _green = 0;
        _blue = 0;
        _alpha = 0.40;
        _blurRadius = 0;
        _layout = CBLayoutDynamic;
        _outlineWidth = 0;
    }
    return self;
}
@end

@interface CBMainScanner : NSObject
+ (instancetype)shared;
- (void)scan;
@end

static CBAppearance *CBConfig = nil;
static NSUInteger CBLaidOutCount = 0;
static NSString *CBLaidOutStatus = @"";
static NSUInteger CBBubbleCount = 0;
static NSUInteger CBCellCount = 0;
static NSArray<NSString *> *CBSeenClasses = nil;
static NSUInteger CBWindowCount = 0;

static UIColor *CBColor(CBAppearance *config) {
    return [UIColor colorWithRed:config.red green:config.green blue:config.blue alpha:config.alpha];
}

static BOOL CBIsAvatar(UIView *view) {
    NSString *name = NSStringFromClass([view class]).lowercaseString;
    return [name containsString:@"avatar"];
}

static BOOL CBIsChrome(UIView *view) {
    NSString *name = NSStringFromClass([view class]).lowercaseString;
    return [name containsString:@"reaction"] ||
           [name containsString:@"spine"] ||
           [name containsString:@"button"] ||
           [name containsString:@"accessory"];
}

static BOOL CBIsContent(UIView *view) {
    NSString *name = NSStringFromClass([view class]).lowercaseString;
    return [name containsString:@"label"] ||
           [name containsString:@"text"] ||
           [name containsString:@"media"] ||
           [name containsString:@"attachment"] ||
           [name containsString:@"embed"] ||
           [name containsString:@"image"] ||
           [name containsString:@"mosaic"] ||
           [name containsString:@"view"];
}

static void CBEnsureBlur(UIView *bubble, CBAppearance *config) {
    UIVisualEffectView *existing = [bubble viewWithTag:CBBlurTag];
    if (config.blurRadius <= 0) {
        [existing removeFromSuperview];
        return;
    }
    UIVisualEffectView *blur = existing;
    if (!blur) {
        blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial]];
        blur.tag = CBBlurTag;
        blur.userInteractionEnabled = NO;
        blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [bubble insertSubview:blur atIndex:0];
    }
    blur.frame = bubble.bounds;
    blur.layer.cornerRadius = bubble.layer.cornerRadius;
}

static void CBLayoutCell(id cell) {
    @try {
    if (![cell isKindOfClass:[UITableViewCell class]]) return;
    UIView *content = ((UITableViewCell *)cell).contentView;
    if (!content || content.bounds.size.width < 80 || content.bounds.size.height < 20) return;

    CBAppearance *config = CBConfig;
    if (!config) return;

    CGFloat leftInset = config.horizontalPadding + 48.0;
    CGRect contentUnion = CGRectNull;
    for (UIView *child in content.subviews) {
        if (child.tag == CBBubbleTag) continue;
        if (CBIsAvatar(child)) {
            CGRect avatar = child.frame;
            if (CGRectGetMaxX(avatar) + 8.0 > leftInset && CGRectGetMinX(avatar) < 80) {
                leftInset = CGRectGetMaxX(avatar) + 8.0 + config.horizontalPadding;
            }
            continue;
        }
        if (CBIsChrome(child) || !CBIsContent(child)) continue;
        if (CGRectGetWidth(child.frame) < 8 || CGRectGetHeight(child.frame) < 8) continue;
        contentUnion = CGRectIsNull(contentUnion) ? child.frame : CGRectUnion(contentUnion, child.frame);
    }

    CGRect rect;
    rect = CGRectMake(leftInset - 8,
                      config.verticalPadding + 2,
                      content.bounds.size.width - leftInset - config.horizontalPadding + 8,
                      content.bounds.size.height - 2 * config.verticalPadding - 4);
    if (config.layout == CBLayoutDynamic && !CGRectIsNull(contentUnion) && CGRectGetWidth(contentUnion) >= 40) {
        CGRect fitted = CGRectMake(CGRectGetMinX(contentUnion) - config.horizontalPadding,
                                   CGRectGetMinY(contentUnion) - config.verticalPadding,
                                   CGRectGetWidth(contentUnion) + 2 * config.horizontalPadding,
                                   CGRectGetHeight(contentUnion) + 2 * config.verticalPadding);
        if (fitted.origin.x >= leftInset - 8 && fitted.size.width >= 80) rect = fitted;
    }
    if (CGRectGetWidth(rect) < 20 || CGRectGetHeight(rect) < 16) return;
    if (CGRectGetMaxX(rect) > content.bounds.size.width) rect.size.width = content.bounds.size.width - CGRectGetMinX(rect);

    UIView *bubble = [content viewWithTag:CBBubbleTag];
    if (!bubble) {
        bubble = [[UIView alloc] initWithFrame:rect];
        bubble.tag = CBBubbleTag;
        bubble.userInteractionEnabled = NO;
        [content insertSubview:bubble atIndex:0];
    }
    bubble.frame = rect;
    bubble.backgroundColor = CBColor(config);
    bubble.layer.cornerRadius = config.radius;
    if (config.outlineColor && config.outlineWidth > 0) {
        bubble.layer.borderColor = config.outlineColor.CGColor;
        bubble.layer.borderWidth = config.outlineWidth;
    } else {
        bubble.layer.borderWidth = 0;
    }
    CBEnsureBlur(bubble, config);
        CBLaidOutCount++;
        if (CBLaidOutCount <= 5) {
            CBLaidOutStatus = [NSString stringWithFormat:@"[ChatBubbles] laidOut=%lu rect=%.0fx%.0f@%.0f,%.0f color=(%.2f,%.2f,%.2f,%.2f)",
                               (unsigned long)CBLaidOutCount, rect.size.width, rect.size.height,
                               rect.origin.x, rect.origin.y, config.red, config.green, config.blue, config.alpha];
            CBLog(CBLaidOutStatus.UTF8String);
            CBClipboard(CBLaidOutStatus);
        }
    } @catch (NSException *exception) {
        CBLog("layout exception");
        NSLog(@"[ChatBubbles] layout exception: %@: %@", exception.name, exception.reason);
    }
}

static NSUInteger CBRefreshVisibleCells(void) {
    if (![NSThread isMainThread]) {
        [[CBMainScanner shared] performSelectorOnMainThread:@selector(scan) withObject:nil waitUntilDone:NO];
        return 0;
    }
    NSUInteger count = 0;
    NSUInteger bubbles = 0;
    Class cellClass = NSClassFromString(@"DCDMessageTableViewCell");
    NSMutableSet<NSString *> *seenClasses = [NSMutableSet set];
    CBWindowCount = [UIApplication sharedApplication].windows.count;
    @try {
        NSMutableArray<UIView *> *stack = [NSMutableArray array];
        for (UIWindow *window in [UIApplication sharedApplication].windows) [stack addObject:window];
        while (stack.count) {
            UIView *view = stack.lastObject;
            [stack removeLastObject];
            NSString *name = NSStringFromClass([view class]);
            NSString *lower = name.lowercaseString;
            BOOL interesting = [lower containsString:@"dcd"] || [lower containsString:@"message"] ||
                               [lower containsString:@"cell"] || [lower containsString:@"table"];
            if (interesting || seenClasses.count < 60) [seenClasses addObject:name];
            BOOL isCell = (cellClass && [view isKindOfClass:cellClass]) ||
                          [lower containsString:@"messagetableviewcell"] ||
                          [lower containsString:@"messagecell"] ||
                          [lower containsString:@"basemessagecomponentview"];
            if (isCell && [view isKindOfClass:[UIView class]]) {
                CBLayoutCell(view);
                count++;
                UIView *content = [view respondsToSelector:@selector(contentView)] ? [view performSelector:@selector(contentView)] : nil;
                if ((content && [content viewWithTag:CBBubbleTag]) || [view viewWithTag:CBBubbleTag]) bubbles++;
            }
            [stack addObjectsFromArray:view.subviews];
        }
        CBSeenClasses = [[seenClasses allObjects] sortedArrayUsingSelector:@selector(compare:)];
    } @catch (NSException *exception) {
        NSLog(@"[ChatBubbles] refresh exception: %@: %@", exception.name, exception.reason);
    }
    CBBubbleCount = bubbles;
    CBCellCount = count;
    return count;
}

static void CBCopyStatus(BOOL onlyWhenCells) {
    static NSTimeInterval lastCopy = 0;
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (onlyWhenCells && CBCellCount == 0) return;
    if (now - lastCopy < 8.0) return;
    lastCopy = now;
    NSUInteger cells = CBRefreshVisibleCells();
    NSString *summary = [NSString stringWithFormat:@"[ChatBubbles] status windows=%lu cells=%lu bubbles=%lu laidOut=%lu classes=%@ %@",
                         (unsigned long)CBWindowCount, (unsigned long)cells,
                         (unsigned long)CBBubbleCount, (unsigned long)CBLaidOutCount,
                         CBSeenClasses ?: @[], CBLaidOutStatus];
    CBClipboard(summary);
    CBLog(summary.UTF8String);
}

static CGFloat CBNum(NSDictionary *dict, NSString *key, CGFloat fallback) {
    id value = dict[key];
    return [value isKindOfClass:[NSNumber class]] ? [value doubleValue] : fallback;
}

static void CBApplyAppearance(NSDictionary *dict) {
    CBAppearance *config = CBConfig;
    NSString *hex = [dict[@"color"] isKindOfClass:[NSString class]] ? dict[@"color"] : nil;
    if (hex.length >= 6) {
        NSString *clean = [[hex lowercaseString] stringByReplacingOccurrencesOfString:@"#" withString:@""];
        unsigned int rgb = 0;
        if (clean.length >= 6 && [[NSScanner scannerWithString:[clean substringToIndex:6]] scanHexInt:&rgb]) {
            config.red = ((rgb >> 16) & 0xFF) / 255.0;
            config.green = ((rgb >> 8) & 0xFF) / 255.0;
            config.blue = (rgb & 0xFF) / 255.0;
        }
        if (clean.length >= 8) {
            unsigned int alpha = 0;
            if ([[NSScanner scannerWithString:[clean substringWithRange:NSMakeRange(6, 2)]] scanHexInt:&alpha]) {
                config.alpha = alpha / 255.0;
            }
        }
    }
    if (dict[@"opacity"]) config.alpha = MIN(MAX(CBNum(dict, @"opacity", config.alpha), 0), 1);
    if (dict[@"radius"]) config.radius = MIN(MAX(CBNum(dict, @"radius", config.radius), 0), 40);
    if (dict[@"horizontalPadding"]) config.horizontalPadding = MIN(MAX(CBNum(dict, @"horizontalPadding", config.horizontalPadding), 0), 40);
    if (dict[@"verticalPadding"]) config.verticalPadding = MIN(MAX(CBNum(dict, @"verticalPadding", config.verticalPadding), 0), 40);
    if (dict[@"blur"]) config.blurRadius = MIN(MAX(CBNum(dict, @"blur", config.blurRadius), 0), 40);
    if (dict[@"layout"]) config.layout = [dict[@"layout"] isEqualToString:@"card"] ? CBLayoutCard : CBLayoutDynamic;
    if (dict[@"outlineWidth"]) config.outlineWidth = MIN(MAX(CBNum(dict, @"outlineWidth", 0), 0), 6);
    if ([dict[@"outlineColor"] isKindOfClass:[NSString class]]) {
        NSString *clean = [dict[@"outlineColor"] stringByReplacingOccurrencesOfString:@"#" withString:@""];
        unsigned int rgb = 0;
        if (clean.length >= 6 && [[NSScanner scannerWithString:[clean substringToIndex:6]] scanHexInt:&rgb]) {
            config.outlineColor = [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
                                                  green:((rgb >> 8) & 0xFF) / 255.0
                                                   blue:(rgb & 0xFF) / 255.0
                                                  alpha:1.0];
        }
    }
}

@interface CBPlugin : NSObject
- (void)start:(id)scope;
- (void)stop:(id)scope;
@end

@implementation CBMainScanner
+ (instancetype)shared {
    static CBMainScanner *instance = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [[self alloc] init]; });
    return instance;
}
- (void)scan {
    CBRefreshVisibleCells();
    CBCopyStatus(YES);
}
@end

@implementation CBPlugin {
    dispatch_source_t _timer;
    CBMainScanner *_scanner;
}

- (void)start:(id)scope {
    CBLog("start entered");
    CBClipboard([NSString stringWithFormat:@"[ChatBubbles] native start %@", CHAT_BUBBLES_VERSION]);
    CBConfig = [[CBAppearance alloc] init];
    CBCopyStatus(NO);
    _timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(_timer, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), NSEC_PER_SEC, NSEC_PER_SEC / 10);
    _scanner = [CBMainScanner shared];
    dispatch_source_set_event_handler(_timer, ^{
        [_scanner performSelectorOnMainThread:@selector(scan) withObject:nil waitUntilDone:NO];
    });
    dispatch_resume(_timer);

    RegisterNativeMethod(@"liver.chat-bubbles.setAppearance", ^id(NSArray *args) {
        if (args.count < 1) return @{@"ok": @NO};
        NSDictionary *dict = [args[0] isKindOfClass:[NSDictionary class]] ? args[0] : nil;
        if (!dict && [args[0] isKindOfClass:[NSString class]]) {
            NSData *data = [(NSString *)args[0] dataUsingEncoding:NSUTF8StringEncoding];
            dict = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        }
        if (![dict isKindOfClass:[NSDictionary class]]) return @{@"ok": @NO};
        CBApplyAppearance(dict);
        NSUInteger refreshed = CBRefreshVisibleCells();
        return @{@"ok": @YES, @"refreshed": @(refreshed)};
    });
    RegisterNativeMethod(@"liver.chat-bubbles.refresh", ^id(NSArray *args) {
        [[CBMainScanner shared] performSelectorOnMainThread:@selector(scan) withObject:nil waitUntilDone:NO];
        return @{@"refreshed": @(CBCellCount), @"bubbles": @(CBBubbleCount)};
    });
    RegisterNativeMethod(@"liver.chat-bubbles.status", ^id(NSArray *args) {
        CBAppearance *c = CBConfig;
        return @{
            @"installed": @(NSClassFromString(@"DCDMessageTableViewCell") != nil),
            @"radius": @(c.radius),
            @"alpha": @(c.alpha),
            @"layout": c.layout == CBLayoutCard ? @"card" : @"dynamic",
            @"windows": @(CBWindowCount),
            @"visibleCells": @(CBRefreshVisibleCells()),
            @"classes": CBSeenClasses ?: @[],
        };
    });

    NSLog(@"[ChatBubbles] started, cell=%@",
          NSClassFromString(@"DCDMessageTableViewCell") ? @"found" : @"missing");
}

- (void)stop:(id)scope {
    if (_timer) { dispatch_source_cancel(_timer); _timer = nil; }
    UnregisterNativeMethod(@"liver.chat-bubbles.setAppearance");
    UnregisterNativeMethod(@"liver.chat-bubbles.refresh");
    UnregisterNativeMethod(@"liver.chat-bubbles.status");
}

@end

extern "C" __attribute__((visibility("default"))) id ValencedPluginMain(void) {
    CBLog("ValencedPluginMain");
    return [[CBPlugin alloc] init];
}

NS_ASSUME_NONNULL_END
