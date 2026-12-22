# Publishing HomeSignal

Run commands from the HomeSignal repository root on macOS with Xcode and Swift 6.2 or later. Each version uses a single ZIP for Apple silicon and Intel Macs running macOS 26 or later.

## Prepare

Set `CFBundleShortVersionString` in `Info.plist.in` to a new three-part version. Run `./tools/package-release.sh --preview` for a local ad hoc build. The preview cask references the future release URL and has a preview checksum. Keep preview files private.

## Sign and notarize

Install your Developer ID Application certificate with its private key in Keychain. Use an existing notarytool keychain profile or create one interactively with `xcrun notarytool store-credentials HomeSignal`. Keep credentials outside the repository.

```sh
security find-identity -v -p codesigning
export SIGN_IDENTITY='Developer ID Application: Your Name (TEAMID)'
export NOTARY_PROFILE=HomeSignal
./tools/package-release.sh --release
```

The script signs with hardened runtime and a timestamp, submits the app to Apple, staples the ticket, checks Gatekeeper and repacks the result. It verifies the extracted signature and generates a cask from the final ZIP digest. Only use outputs from a successful release run.

## Publish both channels

For version 0.1.0, publish the matching source revision as tag `v0.1.0` in the public `dhileepdev/HomeSignal` repository. Attach `HomeSignal-0.1.0-universal.zip` and `SHA256SUMS` from `dist/release/0.1.0/` to that GitHub release. Keep published artifacts immutable.

Once the download is live, add the generated cask to the default branch of the same repository, which doubles as the tap.

```sh
mkdir -p Casks
cp dist/release/0.1.0/Casks/homesignal.rb Casks/homesignal.rb
```

Publish that cask change. For future versions, update the version and tag throughout these steps. Each rebuild needs its own matching checksum.

## Install after publication

Quit any running copy first. Choose one installation method.

- **Direct download** — Download the universal ZIP from [GitHub Releases](https://github.com/dhileepdev/HomeSignal/releases), extract it and drag HomeSignal into Applications.
- **Homebrew** — Register the custom tap once and install the cask.

```sh
brew tap dhileepdev/homesignal https://github.com/dhileepdev/HomeSignal.git
brew install --cask dhileepdev/homesignal/homesignal
```

For updates, run `brew update` followed by `brew upgrade --cask homesignal`. The cask leaves local network history in Application Support when uninstalled.
