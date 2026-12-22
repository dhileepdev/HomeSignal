#!/bin/zsh
# Builds HomeSignal and installs it to ~/Applications/HomeSignal.app.
# Build products live in ~/Library/Developer/HomeSignal, outside the repo
# (and outside Dropbox or iCloud, which would try to sync them).
#
# Usage: ./build.sh            release build, install
#        ./build.sh --debug    debug build, install
#        ./build.sh --open     install, then quit the running copy and open the new one
set -euo pipefail
here=${0:A:h}
name="HomeSignal"
scratch="${HOMESIGNAL_BUILD_DIR:-$HOME/Library/Developer/$name/build}"
install_dir="${HOMESIGNAL_APP_DEST:-$HOME/Applications}"
config=release
[[ " $* " == *" --debug "* ]] && config=debug

# Sign with your Apple Development certificate when you have one (Xcode >
# Settings > Accounts). Otherwise sign ad hoc, which is fine for your own Mac.
identity="${SIGN_IDENTITY:-}"
if [[ -z "$identity" ]]; then
  identity=$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 -o '"Apple Development: [^"]*"' | tr -d '"' || true)
fi
[[ -n "$identity" ]] || identity=-

if [[ "${HOMESIGNAL_UNIVERSAL:-0}" == 1 ]]; then
  slices=()
  for cpu in arm64 x86_64; do
    swift build --build-system native -c "$config" --package-path "$here" \
      --triple "$cpu-apple-macosx26.0" --scratch-path "$scratch/$cpu" \
      --disable-sandbox -Xswiftc -gnone
    slices+=("$scratch/$cpu/$config/$name")
  done
  bin="$scratch/$name-universal"
  lipo -create "${slices[@]}" -output "$bin"
  architectures=$(lipo -archs "$bin")
  [[ "$architectures" == "x86_64 arm64" || "$architectures" == "arm64 x86_64" ]] || {
    echo "Unexpected architectures: $architectures" >&2
    exit 1
  }
else
  build_log=$(mktemp)
  build_ok=1
  swift build -c "$config" --package-path "$here" --scratch-path "$scratch" --disable-sandbox > "$build_log" 2>&1 || build_ok=0
  grep -E "error|warning|Build complete" "$build_log" | grep -v "^\[" || true
  rm -f "$build_log"
  [[ "$build_ok" == 1 ]] || { echo "build failed"; exit 1; }
  bin="$scratch/$config/$name"
  [[ -x "$bin" ]] || { echo "build failed"; exit 1; }
  # swift build can report success while an edited file failed to compile. Catch that.
  stale=$(find "$here/Sources" -name '*.swift' -newer "$bin" | head -1)
  if [[ -n "$stale" ]]; then
    echo "build failed: binary is older than $stale"
    swift build -c "$config" --package-path "$here" --scratch-path "$scratch" --disable-sandbox 2>&1 | grep -E "error" | head -20
    exit 1
  fi
fi

app="$install_dir/$name.app"
mkdir -p "$install_dir"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/$name"
sed -e "s/__BUILD__/$(date +%Y%m%d%H%M)/" "$here/Info.plist.in" > "$app/Contents/Info.plist"
# Always ship the branded ICNS fallback. Full Xcode can also compile the
# layered Icon Composer source to Assets.car; Command Line Tools cannot.
"$here/tools/make_icns.sh"
if xcrun --find actool >/dev/null 2>&1; then
  if "$here/tools/make_icon.sh"; then
    cp -X "$here/Resources/Assets.car" "$app/Contents/Resources/"
  else
    echo "warning: layered icon compilation failed; using the branded ICNS fallback"
  fi
else
  echo "note: actool is unavailable; using the branded ICNS icon (install full Xcode for layered appearance variants)"
fi
cp -X "$here/Resources/AppIcon.icns" "$app/Contents/Resources/"
cp -X "$here/Brand/Exports/HomeSignal-Mark-1024.png" "$app/Contents/Resources/HomeSignalMark.png"
cp -X "$here/Resources/PrivacyInfo.xcprivacy" "$app/Contents/Resources/"
xattr -cr "$app"
sign_options=()
if [[ "$identity" == "Developer ID Application:"* ]]; then
  sign_options+=(--options runtime --timestamp)
fi
codesign --force --sign "$identity" "${sign_options[@]}" "$app"
codesign --verify --strict --all-architectures "$app"
echo "installed $app (signed: ${identity})"

if [[ " $* " == *" --open "* ]]; then
  osascript -e "quit app \"$name\"" 2>/dev/null || true
  sleep 0.5
  open "$app"
fi
