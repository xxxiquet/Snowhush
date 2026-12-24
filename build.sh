#!/bin/zsh
# Build and update the installed local edition. Use --check to verify without installing.
# Signs ad hoc for local use; set IDENTITY to a "Developer ID Application" identity for a release build.
set -euo pipefail
cd "$(dirname "$0")"

case "$#" in
    0) mode=update ;;
    1) [[ "$1" == --check ]] || { echo "Usage: ./build.sh [--check]" >&2; exit 2; }
       mode=check ;;
    *) echo "Usage: ./build.sh [--check]" >&2; exit 2 ;;
esac
destination="/Applications/Snowhush.app"
bundle_id=local.snowhush.dock

verify_app() {
    local bundle="$1"
    [[ -d "$bundle" && ! -L "$bundle" && ! -L "$bundle/Contents" ]]
    [[ "$(plutil -extract CFBundleIdentifier raw "$bundle/Contents/Info.plist")" == "$bundle_id" ]]
    [[ -x "$bundle/Contents/MacOS/Snowhush" ]]
    codesign --verify --deep --strict "$bundle"
}

if [[ "$mode" == update ]]; then
    # Only update the existing local installation.
    verify_app "$destination"
fi

minimum=$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' Resources/Info.plist)

# Isolate local SwiftPM state from upstream's Sparkle lockfile.
mkdir -p build/local
for entry in Package.swift Sources Tests; do
    [[ -e build/local/$entry ]] || ln -s "../../$entry" "build/local/$entry"
done
flags=(--package-path build/local -c release)
swift build "${flags[@]}"
products="$(swift build "${flags[@]}" --show-bin-path)"

swift test --package-path build/local --scratch-path build/debug

stage=$(mktemp -d "${TMPDIR:-/tmp}/snowhush-update.XXXXXXXX")
trap 'if [[ -f "$stage/keep" ]]; then echo "Recovery files: $stage" >&2; else rm -rf -- "$stage"; fi' EXIT
app="$stage/${destination:t}"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
# Swift Build stamps the binary with the deployment target as its SDK, and macOS then draws the app in its old
# look, without Liquid Glass.
vtool -set-build-version macos "$minimum" "$(xcrun --sdk macosx --show-sdk-version)" -replace \
    -output "$app/Contents/MacOS/Snowhush" "$products/Snowhush"
# Local symbols serve only a debugger; without them the app is several megabytes lighter.
strip -x "$app/Contents/MacOS/Snowhush"
cp Resources/Info.plist "$app/Contents/"
cp Resources/AppIcon.icns core/assets/snow.png "$app/Contents/Resources/"

# The depth network that finds the tops of things in the wallpaper for snow to lie on: Apple's Core ML conversion of
# Depth Anything V2 Small, palettized to 6 bits (Apache-2.0). Fetched once at a fixed revision, checked, compiled.
model=DepthAnythingV2SmallF16P6
models=build/models
installed="$destination/Contents/Resources"
if [[ ! -d "$models/$model.mlmodelc" && -d "$installed/$model.mlmodelc" ]]; then
    mkdir -p "$models"
    ditto "$installed/$model.mlmodelc" "$models/$model.mlmodelc"
fi
if [[ ! -d "$models/$model.mlmodelc" ]]; then
    revision=cfef6f6f2a70783dedc0bfae40cecbc2052285d3
    base="https://huggingface.co/apple/coreml-depth-anything-v2-small/resolve/$revision/$model.mlpackage"
    package="$models/$model.mlpackage"
    while read -r sum file; do
        mkdir -p "$package/${file:h}"
        curl -sfL -o "$package/$file" "$base/$file"
        echo "$sum  $package/$file" | shasum -a 256 -c --quiet
    done <<'FILES'
70e469c0359c89851bde4cdc1d89bf13fa06d4fccd8907b9b5f744e548ecaadf Manifest.json
ee53b8f7e1682a66857b5a3d54cf04a97d89a98cf7b5979b5d726aaf9c24ad70 Data/com.apple.CoreML/model.mlmodel
3e9bcccc9e35ae6f9759551f481a3b77226510bd74536e059ee9780dda618381 Data/com.apple.CoreML/weights/weight.bin
FILES
    xcrun coremlcompiler compile "$package" "$models" >/dev/null
fi
ditto "$models/$model.mlmodelc" "$app/Contents/Resources/$model.mlmodelc"
cp Resources/ThirdParty/DepthAnything-LICENSE.txt "$app/Contents/Resources/"
cp Resources/ThirdParty/Sugrob-LICENSE.txt "$app/Contents/Resources/"
# Include the original license and its required notice in every application bundle.
cp LICENSE "$app/Contents/Resources/"
for strings in locales/*.strings; do
    lproj="$app/Contents/Resources/$(basename "$strings" .strings).lproj"
    mkdir -p "$lproj"
    output="$lproj/Localizable.strings"
    plutil -convert xml1 -o "$output" "$strings"
    # Other platforms still use the sponsorship entry in the shared translations.
    plutil -remove support "$output"
    # Preserve the exact bytes of unchanged binary translations. Their key order
    # can vary across builds and would otherwise trigger unnecessary restarts.
    previous="$installed/${lproj:t}/Localizable.strings"
    if [[ -f "$previous" ]] && plutil -convert xml1 -o - "$previous" | cmp -s - "$output"; then
        cp "$previous" "$output"
    fi
done

codesign --force --sign "${IDENTITY:--}" "$app"
verify_app "$app"
if [[ "$mode" == check ]]; then
    echo "Verified build without installation."
    exit 0
fi
verify_app "$destination"
if diff -qr "$app" "$destination" >/dev/null; then
    echo "Already up to date: $destination"
    exit 0
fi

# Swap only Contents so the app folder tracked by login items keeps its identity.
swift - "$app" "$destination" "$bundle_id" <<'SWIFT'
import AppKit
import Darwin

let staged = URL(fileURLWithPath: CommandLine.arguments[1])
let installed = URL(fileURLWithPath: CommandLine.arguments[2])
let id = CommandLine.arguments[3]
let marker = staged.deletingLastPathComponent().appendingPathComponent("keep")
let fm = FileManager.default
_ = NSApplication.shared

func running() -> [NSRunningApplication] {
    NSRunningApplication.runningApplications(withBundleIdentifier: id)
}

func waitFor(_ condition: () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(8)
    while !condition() {
        if Date() >= deadline { return false }
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    }
    return true
}

func stop() -> Bool {
    let apps = running()
    guard apps.allSatisfy({ $0.bundleURL?.path == installed.path }) else { return false }
    return apps.allSatisfy { $0.terminate() } && waitFor { running().isEmpty }
}

func launch() -> Bool {
    guard NSWorkspace.shared.open(installed) else { return false }
    return waitFor {
        running().contains { $0.bundleURL?.path == installed.path && $0.isFinishedLaunching }
    }
}

func swap() -> Bool {
    renamex_np(staged.appendingPathComponent("Contents").path,
               installed.appendingPathComponent("Contents").path, UInt32(RENAME_SWAP)) == 0
}

let restart = !running().isEmpty
guard fm.createFile(atPath: marker.path, contents: nil) else { exit(1) }
guard !restart || stop() else {
    try fm.removeItem(at: marker)
    print("Could not stop the installed app safely.")
    exit(1)
}
guard swap() else {
    perror("Updating Snowhush")
    if restart { _ = launch() }
    try fm.removeItem(at: marker)
    exit(1)
}
if restart && !launch() {
    print("Update failed to start. Restoring previous version.")
    guard stop(), swap() else { exit(1) }
    try fm.removeItem(at: marker)
    if !launch() { print("Previous version restored but could not be opened.") }
    exit(1)
}
try fm.removeItem(at: marker)
SWIFT
echo "Updated $destination"
