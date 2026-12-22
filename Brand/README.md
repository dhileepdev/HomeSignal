# HomeSignal Brand Assets

HomeSignal uses a connected hub as its mark: one monitored home network, with three reachable endpoints and a quiet cyan signal pulse. The wordmark uses the system-friendly rounded sans-serif stack so it stays crisp across macOS, Windows, and web previews.

## Files

- `HomeSignal-Mark.svg` — square symbol for app tiles and compact placements.
- `HomeSignal-Logo-Light.svg` — horizontal wordmark for light backgrounds.
- `HomeSignal-Logo-Dark.svg` — horizontal wordmark for dark backgrounds.
- `Exports/` — transparent PNG exports (1024 px mark and 1760×440 wordmarks), a multi-resolution macOS ICNS, and a six-size Windows ICO.
- `HomeSignal-Logo-Concept.png` — generated visual exploration that informed the final vector direction; do not use this as the production master.
- `../Icon/AppIcon.icon` — macOS Icon Composer source.
- `Exports/HomeSignal.icns` — custom fallback icon copied into every local macOS app bundle; regenerate with `node tools/package_icns.mjs Brand/Exports/HomeSignal-Mark-1024.png Brand/Exports/HomeSignal.icns`.
- `../windows/HomeSignal.Windows/Assets/HomeSignalMark.png` — Windows project mark.
- `../windows/HomeSignal.Windows/Assets/HomeSignal.ico` — Windows title bar and taskbar icon.

## Usage

Use the square mark when the available space is smaller than the wordmark height. Keep clear space around the mark equal to one satellite-node diameter. Do not stretch, recolor, add outlines, or place the light wordmark on a light background. The dark-background lockup is for dark UI and promotional artwork.

## Colors

- Signal blue: `#2149D8`
- Deep indigo: `#102781`
- Signal cyan: `#1AD8E5`
- Light cyan: `#6BF0E8`
- Wordmark ink: `#14204F`

The logo is a brand asset, not a network status indicator. Use accessible text and the app's health label wherever current status is shown.
