# Jump to Location Services from the in-app refresh button

## Problem

"1-Tap Refresh Location Services (PiP Guide)" lands on Settings → Apps instead of
Settings → Privacy & Security → Location Services.

`RelocViewModel.openLocationServicesSettings()` tried `App-Prefs:`, then `prefs:`, then
`UIApplication.openSettingsURLString`. Since iOS 18 the first two no longer reach a sub-page when an app
opens them. The last one opens Reloc's own page, which lives under Settings → Apps.

## Decisions

- On iOS 18+, launch `com.apple.Preferences` by bundle identifier through the private
  `LSApplicationWorkspace` API and attach
  `settings-navigation://com.apple.Settings.PrivacyAndSecurity/LOCATION` as `__PayloadURL`.
- If that is refused, repeat without the link. Settings then reopens on the page it was last left on.
- If that is refused too, or the private classes are missing, use the previous URL list unchanged.
- iOS 16 and 17 keep the previous URL list as the only path.
- Every attempt is logged as `location_settings_launch` with `with_link` and `success`.

Rationale: public URLs cannot reach the page. The private API is acceptable here because Reloc is
sideloaded and already depends on the private `CoreAccessories` framework.

Rejected: `shortcuts://run-shortcut` needs each user to install a shortcut first.

## Impact

- The fix is in the one function every in-app entry point uses: live refresh, restore refresh, and
  `reloc://` links. App Intents on iOS 18.2+ still use `OpenURLIntent` and are unchanged.
- Known limit: `success` means the system launched Settings. It does not prove that Settings followed the
  link. The API is private and can stop working in any iOS release.

## Implementation record

- 2026-12-23: implemented in `Reloc/Core/Swift/RelocViewModel.swift`
  (`openLocationServicesSettings`, `launchSettingsApp`).
- Verification: device-verified on iOS 27.3.1 (2026-12-23) — the refresh button lands on Privacy & Security -> Location Services.
- README FAQ 9 updated in all four languages (zh, en, ja, ar) to reflect the fix.
- Version bumped to 1.0.8 (build 9).
