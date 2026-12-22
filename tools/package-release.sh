#!/bin/zsh
set -euo pipefail
root=${0:A:h:h}
cd "$root"
version=$(plutil -extract CFBundleShortVersionString raw Info.plist.in)
[[ "$version" =~ '^[0-9]+\.[0-9]+\.[0-9]+$' ]] || exit 1
case "${1:-}" in
  --preview)
    channel=preview
    export SIGN_IDENTITY=-
    ;;
  --release)
    channel=release
    [[ "${SIGN_IDENTITY:-}" == "Developer ID Application:"* ]] || {
      echo "Set SIGN_IDENTITY to your Developer ID Application certificate name." >&2
      exit 1
    }
    : "${NOTARY_PROFILE:?Set NOTARY_PROFILE to a notarytool keychain profile}"
    ;;
  *) echo "Usage: tools/package-release.sh --preview | --release" >&2; exit 2 ;;
esac

mkdir -p "$root/dist"
work=$(mktemp -d "$root/dist/.package.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
export HOMESIGNAL_UNIVERSAL=1 HOMESIGNAL_BUILD_DIR="$root/.build/package"
export HOMESIGNAL_APP_DEST="$work/stage"
./build.sh
app="$HOMESIGNAL_APP_DEST/HomeSignal.app"
archive() {
  ditto -c -k --keepParent --sequesterRsrc "$app" "$1"
}
if [[ "$channel" == release ]]; then
  archive "$work/submission.zip"
  xcrun notarytool submit "$work/submission.zip" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$app"
  xcrun stapler validate "$app"
  spctl --assess --type execute --verbose "$app"
fi

out="$work/output"
mkdir -p "$out/Casks"
filename="HomeSignal-$version-universal.zip"
archive "$out/$filename"
cd "$out"
shasum -a 256 "$filename" > SHA256SUMS
read -r digest _filename < SHA256SUMS
cat > Casks/homesignal.rb <<CASK
cask "homesignal" do
  version "$version"
  sha256 "$digest"

  url "https://github.com/dhileepdev/HomeSignal/releases/download/v#{version}/HomeSignal-#{version}-universal.zip"
  name "HomeSignal"
  desc "Local network latency and internet speed monitor"
  homepage "https://github.com/dhileepdev/HomeSignal/"

  depends_on macos: ">= :tahoe"

  app "HomeSignal.app"
end
CASK
ditto -x -k "$filename" "$work/unpacked"
codesign --verify --strict --all-architectures "$work/unpacked/HomeSignal.app"
lipo -archs "$work/unpacked/HomeSignal.app/Contents/MacOS/HomeSignal"
destination="$root/dist/$channel/$version"
mkdir -p "$destination/Casks"
mv "$filename" SHA256SUMS "$destination/"
mv Casks/homesignal.rb "$destination/Casks/"
echo "$channel package: $destination/$filename"
echo "SHA-256: $digest"
if [[ "$channel" == preview ]]; then
  echo "Local preview only. Do not publish this archive or its cask."
fi
