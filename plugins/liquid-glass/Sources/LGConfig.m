#import "LGConfig.h"

NSString *LGRoleName(LGRole role) {
    switch (role) {
        case LGRolePageHeader:   return @"pageHeader";
        case LGRoleHeader:       return @"header";
        case LGRoleSticky:       return @"sticky";
        case LGRoleChatInput:    return @"chatInput";
        case LGRoleYouBar:       return @"youBar";
        case LGRoleProfileTab:   return @"profileTab";
        case LGRoleExistingBlur: return @"existingBlur";
        default:                 return @"none";
    }
}

static NSDictionary *LGDefaultConfig(void) {
    return @{
        @"enabled": @YES,
        @"roles": @{
            @"pageHeaders": @YES,
            @"headers": @YES,
            @"sticky": @YES,
            @"chatInput": @YES,
            @"youBar": @YES,
            @"profileTab": @YES,
            @"existingBlurs": @YES,
        },
        @"forceMaterial": @NO,
        @"glassStyle": @"regular",
        @"glassInteractive": @YES,
        @"glassTint": [NSNull null],
        @"backgroundAlpha": @0.0,
        @"legacyBackgroundAlpha": @0.08,
        @"usePrivateBackdrop": @YES,
        @"blurRadius": @28.0,
        @"saturation": @2.0,
        @"legacyMaterial": @"systemUltraThinMaterial",
        @"borderWidth": @0.8,
        @"borderOpacityDark": @0.35,
        @"borderOpacityLight": @0.20,
        @"highlightOpacity": @0.20,
        @"continuousCorners": @YES,
        @"scanDebounce": @0.08,
        @"debugLog": @NO,
        @"clipboardDiagnostics": @YES,
    };
}

static BOOL LGBool(NSDictionary *dict, NSString *key, BOOL fallback) {
    id value = dict[key];
    return [value isKindOfClass:[NSNumber class]] ? [value boolValue] : fallback;
}

static CGFloat LGCGFloatValue(NSDictionary *dict, NSString *key, CGFloat fallback) {
    id value = dict[key];
    return [value isKindOfClass:[NSNumber class]] ? [value doubleValue] : fallback;
}

static NSString *LGString(NSDictionary *dict, NSString *key, NSString *fallback) {
    id value = dict[key];
    return [value isKindOfClass:[NSString class]] ? value : fallback;
}

static UIColor * _Nullable LGColorFromHex(NSString *hex) {
    NSString *clean = [hex stringByReplacingOccurrencesOfString:@"#" withString:@""];
    if (clean.length != 6 && clean.length != 8) return nil;
    unsigned int value = 0;
    if (![[NSScanner scannerWithString:clean] scanHexInt:&value]) return nil;
    CGFloat a = 1.0;
    if (clean.length == 8) {
        a = ((value & 0xFF) / 255.0);
        value >>= 8;
    }
    CGFloat r = ((value >> 16) & 0xFF) / 255.0;
    CGFloat g = ((value >> 8) & 0xFF) / 255.0;
    CGFloat b = (value & 0xFF) / 255.0;
    return [UIColor colorWithRed:r green:g blue:b alpha:a];
}

@implementation LGConfig {
    NSString *_storageDir;
    BOOL _enabled;
    LGRole _enabledRoles;
    BOOL _forceMaterial;
    NSString *_glassStyle;
    BOOL _glassInteractive;
    UIColor *_glassTint;
    CGFloat _backgroundAlpha;
    CGFloat _legacyBackgroundAlpha;
    BOOL _usePrivateBackdrop;
    CGFloat _blurRadius;
    CGFloat _saturation;
    NSString *_legacyMaterial;
    CGFloat _borderWidth;
    CGFloat _borderOpacityDark;
    CGFloat _borderOpacityLight;
    CGFloat _highlightOpacity;
    BOOL _continuousCorners;
    BOOL _debugLog;
    BOOL _clipboardDiagnostics;
    NSTimeInterval _scanDebounce;
}

+ (instancetype)shared {
    static LGConfig *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[self alloc] initDefaults];
    });
    return instance;
}

- (instancetype)initDefaults {
    self = [super init];
    if (self) [self applyDictionary:LGDefaultConfig()];
    return self;
}

- (void)loadFromStorageDir:(NSString *)storageDir {
    _storageDir = [storageDir copy];
    NSDictionary *defaults = LGDefaultConfig();
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:storageDir]) {
        [fm createDirectoryAtPath:storageDir withIntermediateDirectories:YES attributes:nil error:nil];
    }
    NSString *path = [storageDir stringByAppendingPathComponent:@"liquid-glass.json"];
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (data.length == 0) {
        [defaults writeToFile:path atomically:YES];
        [self applyDictionary:defaults];
        return;
    }
    NSDictionary *user = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![user isKindOfClass:[NSDictionary class]]) {
        [self applyDictionary:defaults];
        return;
    }
    NSMutableDictionary *merged = [defaults mutableCopy];
    [merged addEntriesFromDictionary:user];
    NSMutableDictionary *roles = [(NSDictionary *)defaults[@"roles"] mutableCopy];
    NSDictionary *userRoles = user[@"roles"];
    if ([userRoles isKindOfClass:[NSDictionary class]]) [roles addEntriesFromDictionary:userRoles];
    merged[@"roles"] = roles;
    [merged writeToFile:path atomically:YES];
    [self applyDictionary:merged];
}

- (void)applyDictionary:(NSDictionary *)dict {
    _enabled = LGBool(dict, @"enabled", YES);
    NSDictionary *roles = [dict[@"roles"] isKindOfClass:[NSDictionary class]] ? dict[@"roles"] : @{};
    LGRole mask = LGRoleNone;
    if (LGBool(roles, @"pageHeaders", YES))    mask |= LGRolePageHeader;
    if (LGBool(roles, @"headers", YES))        mask |= LGRoleHeader;
    if (LGBool(roles, @"sticky", YES))         mask |= LGRoleSticky;
    if (LGBool(roles, @"chatInput", YES))      mask |= LGRoleChatInput;
    if (LGBool(roles, @"youBar", YES))         mask |= LGRoleYouBar;
    if (LGBool(roles, @"profileTab", YES))     mask |= LGRoleProfileTab;
    if (LGBool(roles, @"existingBlurs", YES))  mask |= LGRoleExistingBlur;
    _enabledRoles = mask;

    _forceMaterial = LGBool(dict, @"forceMaterial", NO);
    _glassStyle = LGString(dict, @"glassStyle", @"regular");
    _glassInteractive = LGBool(dict, @"glassInteractive", YES);
    id tint = dict[@"glassTint"];
    _glassTint = [tint isKindOfClass:[NSString class]] ? LGColorFromHex(tint) : nil;
    _backgroundAlpha = MIN(MAX(LGCGFloatValue(dict, @"backgroundAlpha", 0.0), 0.0), 1.0);
    _legacyBackgroundAlpha = MIN(MAX(LGCGFloatValue(dict, @"legacyBackgroundAlpha", 0.08), 0.0), 1.0);
    _usePrivateBackdrop = LGBool(dict, @"usePrivateBackdrop", YES);
    _blurRadius = LGCGFloatValue(dict, @"blurRadius", 28.0);
    _saturation = LGCGFloatValue(dict, @"saturation", 2.0);
    _legacyMaterial = LGString(dict, @"legacyMaterial", @"systemUltraThinMaterial");
    _borderWidth = LGCGFloatValue(dict, @"borderWidth", 0.8);
    _borderOpacityDark = LGCGFloatValue(dict, @"borderOpacityDark", 0.35);
    _borderOpacityLight = LGCGFloatValue(dict, @"borderOpacityLight", 0.20);
    _highlightOpacity = LGCGFloatValue(dict, @"highlightOpacity", 0.20);
    _continuousCorners = LGBool(dict, @"continuousCorners", YES);
    _debugLog = LGBool(dict, @"debugLog", NO);
    _clipboardDiagnostics = LGBool(dict, @"clipboardDiagnostics", YES);
    _scanDebounce = MAX(LGCGFloatValue(dict, @"scanDebounce", 0.08), 0.01);
}

- (BOOL)isRoleEnabled:(LGRole)role {
    return _enabled && (_enabledRoles & role) != 0;
}

- (BOOL)shouldUseLiquidGlass {
    return !_forceMaterial && NSClassFromString(@"UIGlassEffect") != nil;
}

- (NSString *)storagePathForFile:(NSString *)name {
    return [_storageDir stringByAppendingPathComponent:name];
}

@end
