# Restore the tab bar Liquid Glass material on the Location tab

## Problem

On iOS 26+ (reported on iOS 27.3.1) the bottom tab bar turns transparent while the
Location tab is selected and looks correct on the Settings and Logs tabs. The Liquid Glass
material is lost only on that one tab.

## Root cause

`MapPickerView` (the Location tab, tag 0) was the only tab that applied
`.toolbarBackground(.hidden, for: .tabBar)`. Hiding the tab bar background removed its
material. Before Liquid Glass this let the edge-to-edge map show through; since iOS 26 it
leaves the bar fully transparent, with no glass. The Settings and Logs tabs never set this,
which is why they render correctly.

## Decision

Remove `.toolbarBackground(.hidden, for: .tabBar)` so the Location tab uses the default tab
bar material, matching the other two tabs. The map still renders edge to edge; the glass bar
now floats over it as intended.

## Impact

- One line removed in `Reloc/UI/MapPickerView.swift`. No change to the Settings or Logs tabs.
- On iOS 16-17 the tab bar keeps its standard translucent material (unchanged from the default).

## Implementation record

- 2026-12-23: removed the line in `Reloc/UI/MapPickerView.swift`.
- Verification: pending Codemagic build + device check on iOS 27 (confirm the tab bar shows the
  Liquid Glass material on the Location tab).
