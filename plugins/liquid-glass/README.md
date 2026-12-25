# Liquid Glass (iOS native plugin)

Adds Apple's native `UIGlassEffect` (iOS 26+) to Discord's navigation/page headers, sticky headers and tab strips, floating chat input, You Bar, and the You tab's floating Settings / Store / Nitro / Quests row. On iOS 16-25 it falls back to UIKit's material `UIBlurEffect` with a continuous-corner hairline rim and specular top highlight.

Requires Valenced for iOS with native plugin support (`dist.ios.path` + `ValencedPluginMain`), iOS 16 or newer.

## Build

On macOS with Xcode command line tools:

```sh
cd plugins/liquid-glass
make package
```

`make package` produces `liver.liquid-glass@1.0.0.zip` containing `manifest.json` and `LiquidGlass.dylib` (signed with `ldid -S` if available). Install the ZIP in Valenced's plugin installer, or add this repo to Valenced and install "Liquid Glass" once the release pool contains the artifact.

`./gradlew packageAllPlugins` at the repo root also includes `LiquidGlass.dylib` when it has been built.

## Targets

| Target | Detection |
| --- | --- |
| Page headers / headers | `+[RNSScreenStackHeaderConfig buildAppearance:withConfig:]` sets `UINavigationBarAppearance.backgroundEffect` to glass and clears the opaque `backgroundColor`; top-anchored `header` views are also matched |
| Sticky components | Views with `sticky` / `quest-dock` / `tab-bar` identifiers, plus headers/footers pinned to the visible edges of a `UIScrollView` |
| Chat input | `DCDChatInput` / `DCDChatInputComponentView`, resolved up to the rounded floating input container; geometric text-input fallback |
| You Bar | Rounded bottom floating pill with `you_bar_profile_button` descendant, matched to `YouBarBackground` |
| Profile / You tab row | Rounded bordered nav row with `you_tab_settings_button` descendant, holding Settings, Shop, Nitro and Quests |
| Existing blurs | `-[CustomIntensityVisualEffectView setTheEffect:]` upgrades `DCDVisualEffectView`'s `_theEffect` (so Discord's own intensity animator renders the glass); other `UIVisualEffectView` blurs are upgraded via `setEffect:`; `DCDSpoilerOverlayView` is excluded |

Discord's iOS binary uses React Native Fabric (`RCTViewComponentView`), which mounts children with `insertSubview:atIndex:` relative to its React subviews. Glass views are therefore inserted as tagged siblings directly behind their target instead of as subviews, so Fabric's subview indices stay intact. Discord's original background color and `_theEffect` are saved and restored on `stop`.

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
  "legacyBackgroundAlpha": 0.32,
  "usePrivateBackdrop": false,
  "blurRadius": 24.0,
  "saturation": 1.6,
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

Objective-C++ syntax-checked against stub headers on Linux. Target selectors and class names were verified against the decrypted Discord 358.0 IPA in `decord/` using Kuna: `DCDVisualEffectView`, `CustomIntensityVisualEffectView`, `DCDChatInputComponentView`, `RCTViewComponentView`, `RNSScreenStackHeaderConfig`, and `DCDSpoilerOverlayView`. **Not run on a device** for visual tuning. On devices running Valenced's Shelled guest runtime, host `UIView`/`UIVisualEffectView` swizzles are skipped because guest IMPs installed into host classes recurse through Shelled's host-call bridge; native glass effects require a native (non-Shelled) load.
