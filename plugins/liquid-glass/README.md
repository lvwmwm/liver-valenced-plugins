# Liquid Glass (iOS native plugin)

Adds Apple's native `UIGlassEffect` (iOS 26+) to Discord's navigation/page headers, sticky headers and tab strips, floating chat input, You Bar, and the You tab's floating Settings / Store / Nitro / Quests row. On iOS 16-25 it falls back to UIKit's material `UIBlurEffect` with a continuous-corner hairline rim and specular top highlight.

Requires Valenced for iOS with native plugin support (`dist.ios.path` + `ValencedPluginMain`), iOS 16 or newer.

## Build

With Theos installed (Linux toolchain + `iPhoneOS16.5.sdk`, the same setup as `valenced.api.themes`), or on macOS with Xcode:

```sh
cd plugins/liquid-glass
make package
```

`make package` produces `liver.liquid-glass@1.0.0.zip` containing `manifest.json` and `LiquidGlass.dylib` (signed with `ldid -S` if available). Install the ZIP in Valenced's plugin installer, or add this repo to Valenced and install "Liquid Glass" once the release pool contains the artifact.

`./gradlew packageAllPlugins` at the repo root also includes `LiquidGlass.dylib` when it has been built.

## Targets

| Target | Detection |
| --- | --- |
| Page headers | `+[RNSScreenStackHeaderConfig buildAppearance:withConfig:]` clears the opaque `backgroundColor` and lets iOS 26 draw its system Liquid Glass bar (material `UIBlurEffect` on iOS 16-25) |
| Existing blurs | `-[CustomIntensityVisualEffectView setTheEffect:]` upgrades `DCDVisualEffectView`'s `_theEffect` so Discord's own `UIViewPropertyAnimator` renders the glass; spoiler views are excluded |
| Explicit views | `liver.liquid-glass.apply` / `liver.liquid-glass.remove` bridge methods accept a Fabric `reactTag` and role (`pageHeader`, `header`, `sticky`, `chatInput`, `youBar`, `profileTab`) and place a tagged glass sibling behind that view |

There are no global `UIView` swizzles. Hooks use `imp_implementationWithBlock` + `method_setImplementation` on narrow classes, matching `valenced.api.themes`. A main-queue timer (0.5s, deduplicated by associated object) matches targets by identifier and geometry and keeps glass frames synced; `liver.liquid-glass.apply` allows explicit reactTag-driven application. Glass views are inserted as tagged siblings directly behind their target so Fabric's `insertSubview:atIndex:` bookkeeping stays intact, and Discord's original background color is restored on `stop`.

## Configuration

On first start, the plugin creates `liquid-glass.json` in the plugin's Valenced storage directory (logged to syslog on start). Edit it and restart Discord to apply changes.

```json
{
  "enabled": true,
  "roles": {
    "pageHeaders": true,
    "headers": true,
    "sticky": true,
    "chatInput": true,
    "youBar": true,
    "profileTab": true,
    "existingBlurs": true
  },
  "forceMaterial": false,
  "glassStyle": "regular",
  "glassInteractive": true,
  "glassTint": null,
  "backgroundAlpha": 0.0,
  "legacyBackgroundAlpha": 0.15,
  "usePrivateBackdrop": true,
  "blurRadius": 24.0,
  "saturation": 1.8,
  "legacyMaterial": "systemUltraThinMaterial",
  "borderWidth": 0.6,
  "borderOpacityDark": 0.26,
  "borderOpacityLight": 0.16,
  "highlightOpacity": 0.14,
  "continuousCorners": true,
  "scanDebounce": 0.08,
  "debugLog": false
}
```

`forceMaterial` disables `UIGlassEffect` even on iOS 26+. `glassStyle` is `regular` or `clear` on iOS 26+. `legacyMaterial` accepts `systemUltraThinMaterial`, `systemThinMaterial`, `systemMaterial`, `systemChromeMaterial`, `dark`, or `light`. `usePrivateBackdrop` opts into `_UIBackdropView` with adjustable `blurRadius`/`saturation` on iOS 16-25 instead of the public material API.

`backgroundAlpha` controls how much of Discord's original opaque background tint is kept behind the glass. It defaults to `0` on iOS 26 so `UIGlassEffect` refracts the real backdrop rather than a solid color, and `0.32` on older iOS for legibility.

## Verification status

Objective-C++ syntax-checked against stub headers on Linux. Target selectors and class names were verified against the decrypted Discord 358.0 IPA in `decord/` using Kuna. **Not run on a device** for visual tuning. v2 replaces global `UIView` swizzles with block-based IMPs on two narrow classes and builds against the Theos `iPhoneOS16.5.sdk` toolchain to match `valenced.api.themes`.
