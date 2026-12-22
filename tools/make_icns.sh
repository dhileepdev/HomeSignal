#!/bin/zsh
# Packages a standard multi-resolution macOS icon from the checked-in brand mark.
set -euo pipefail
here=${0:A:h}
repo=${here:h}
source="$repo/Brand/Exports/HomeSignal.icns"
mkdir -p "$repo/Resources"
[[ -s "$source" ]] || { echo "missing branded ICNS: $source"; exit 1; }
cp "$source" "$repo/Resources/AppIcon.icns"
echo "copied branded Resources/AppIcon.icns"
