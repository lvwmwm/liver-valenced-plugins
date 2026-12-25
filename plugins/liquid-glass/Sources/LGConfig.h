#pragma once

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_OPTIONS(NSUInteger, LGRole) {
    LGRoleNone          = 0,
    LGRolePageHeader    = 1 << 0,
    LGRoleHeader        = 1 << 1,
    LGRoleSticky        = 1 << 2,
    LGRoleChatInput     = 1 << 3,
    LGRoleYouBar        = 1 << 4,
    LGRoleProfileTab    = 1 << 5,
    LGRoleExistingBlur  = 1 << 6,
    LGRoleAll           = (1 << 7) - 1,
};

NSString *LGRoleName(LGRole role);

@interface LGConfig : NSObject

@property (nonatomic, copy, readonly) NSString *storageDir;
@property (nonatomic, assign, readonly) BOOL enabled;
@property (nonatomic, assign, readonly) LGRole enabledRoles;
@property (nonatomic, assign, readonly) BOOL forceMaterial;
@property (nonatomic, copy, readonly) NSString *glassStyle;
@property (nonatomic, assign, readonly) BOOL glassInteractive;
@property (nonatomic, strong, readonly, nullable) UIColor *glassTint;
@property (nonatomic, assign, readonly) CGFloat backgroundAlpha;       // iOS 26+ retained RN background alpha
@property (nonatomic, assign, readonly) CGFloat legacyBackgroundAlpha; // iOS 16-25 retained RN background alpha
@property (nonatomic, assign, readonly) BOOL usePrivateBackdrop;
@property (nonatomic, assign, readonly) CGFloat blurRadius;
@property (nonatomic, assign, readonly) CGFloat saturation;
@property (nonatomic, copy, readonly) NSString *legacyMaterial;        // systemUltraThinMaterial | systemThinMaterial | systemMaterial | systemChromeMaterial | dark | light
@property (nonatomic, assign, readonly) CGFloat borderWidth;
@property (nonatomic, assign, readonly) CGFloat borderOpacityDark;
@property (nonatomic, assign, readonly) CGFloat borderOpacityLight;
@property (nonatomic, assign, readonly) CGFloat highlightOpacity;
@property (nonatomic, assign, readonly) BOOL continuousCorners;
@property (nonatomic, assign, readonly) BOOL debugLog;
@property (nonatomic, assign, readonly) BOOL clipboardDiagnostics;
@property (nonatomic, assign, readonly) NSTimeInterval scanDebounce;

+ (instancetype)shared;
- (void)loadFromStorageDir:(NSString *)storageDir;
- (BOOL)isRoleEnabled:(LGRole)role;
- (BOOL)shouldUseLiquidGlass;
- (NSString *)storagePathForFile:(NSString *)name;

@end

NS_ASSUME_NONNULL_END
