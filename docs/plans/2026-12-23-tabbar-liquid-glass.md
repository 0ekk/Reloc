# Liquid Glass tab bar lost in the Codemagic build

## Symptom

On an iOS 27.3.1 device, the bottom tab bar is transparent on the Location tab and looks fine
on the Settings and Logs tabs. The released builds (v1.0.0-v1.0.7) show the iOS 26 Liquid Glass
floating tab bar on all three tabs.

## Root cause

iOS 26 Liquid Glass is SDK-gated: an app adopts it only when built against the iOS 26 SDK or
later (Xcode 26+). An app built against an older SDK keeps the pre-Liquid-Glass appearance on
iOS 26/27.

The first Codemagic workflow pinned `xcode: 16.2` (iOS 18 SDK), so the build did not adopt
Liquid Glass. On that older tab bar, `MapPickerView`'s `.toolbarBackground(.hidden, for: .tabBar)`
removes the bar background entirely, leaving it transparent over the map; the other two tabs keep
the default opaque bar, which is why only the Location tab looked wrong.

`.toolbarBackground(.hidden, for: .tabBar)` has been present since the initial commit (v1.0.0)
and every good-looking release shipped with it. Under the iOS 26+ SDK it is harmless: the floating
glass capsule stays. So the line is not the defect; the build SDK was.

## Decision

- Keep `.toolbarBackground(.hidden, for: .tabBar)` (it makes the map edge-to-edge under the older
  tab bar and is harmless under Liquid Glass).
- Build on Codemagic with `xcode: latest` (iOS 26+ SDK) so the app adopts Liquid Glass, matching
  the iOS 27.3.1 target device and the earlier releases.

## Impact

- One line in `codemagic.yaml` (`xcode: 16.2` -> `xcode: latest`). No source change.
- A reverted, no-op change to `Reloc/UI/MapPickerView.swift` (the line is restored).

## Implementation record

- 2026-12-23: restored the `.toolbarBackground` line; set Codemagic `xcode: latest`.
- Verification: device-verified on iOS 27.3.1 (2026-12-23) — the Codemagic `xcode: latest` build shows
  the Liquid Glass tab bar on all three tabs.
- Open risk: the project builds in Swift 5 language mode; if it fails to compile under the latest
  Xcode, pin `xcode` to a Xcode 26 version instead (still iOS 26 SDK, still Liquid Glass).
