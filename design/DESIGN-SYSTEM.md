# Design System

HomeSignal uses native macOS controls and follows the system appearance and accent. Tokens cover only app-owned layout and chart geometry.

## Theme

`Sources/HomeSignal/UI/Theme.swift` applies the system accent. Use `.tint` or system semantic colors; never add fixed light/dark palettes without a user need.

## Layout

`Sources/HomeSignal/UI/DesignTokens.swift` holds `Space` and `Layout`. Use 4-point spacing tokens for app-owned padding and the layout tokens for the sidebar, window, sheet, and chart. Let forms, lists, and text grow naturally.

## Surfaces and color

Place metrics directly on the window background with aligned digits and short labels. Use native list rows for targets and a grouped form for settings. Do not draw custom glass behind content. Reachability state always includes text and an SF Symbol; system green, orange, and red carry the corresponding state.

## Motion

Prefer SwiftUI's standard feedback and value transitions. Do not add custom motion until an interaction needs it, and respect Reduce Motion.

## Chart

Use the system accent for successful latency segments and system red for failed-probe marks. Break the line across failures and missing time. Leave gaps over 25 seconds blank. Label the axes with local time and milliseconds. Round the 95th percentile up to a multiple of four milliseconds and mark values above that limit in orange. Show the actual range alongside the history chart.
