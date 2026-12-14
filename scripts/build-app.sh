#!/usr/bin/env bash
# Builds dist/NotchFleet.app from the Swift package.
#
#   scripts/build-app.sh                        Release build for this Mac, signed ad hoc
#   CONFIGURATION=debug scripts/build-app.sh    Debug build
#   VERSION=0.1.0 BUILD_NUMBER=7 scripts/build-app.sh
#   UNIVERSAL=1 scripts/build-app.sh            One app for Apple silicon and Intel
#   UPDATES=1 scripts/build-app.sh              Adds the update feed, so the app updates itself
#   SIGN_IDENTITY="Developer ID Application: …" scripts/build-app.sh
#                                               Signs for distribution, with the hardened runtime
#
# `make release` sets all of these. SWIFT_FLAGS is passed to `swift build`; `make app` sets it
# when needed.
set -euo pipefail

cd "$(dirname "$0")/.."

configuration="${CONFIGURATION:-release}"
version="${VERSION:-0.0.0}"
build_number="${BUILD_NUMBER:-1}"
app="dist/NotchFleet.app"

# Sparkle checks this feed and trusts only updates signed with the matching private key,
# which stays in the maintainer's Keychain. See RELEASING.md. Update checks start on, so
# Sparkle doesn't ask about them; General → Updates turns them off, and that choice wins.
feed_url="https://github.com/kenil-kanani/notchfleet/releases/latest/download/appcast.xml"
public_ed_key="def8KKKNh+7K0miHcRGJmakMGb9R/jkz2+w80urseQY="

arch_flags=()
if [[ "${UNIVERSAL:-0}" == 1 ]]; then arch_flags=(--arch arm64 --arch x86_64); fi

# shellcheck disable=SC2086 # SWIFT_FLAGS holds several flags on purpose.
swift build --configuration "$configuration" --product NotchFleet ${arch_flags[@]+"${arch_flags[@]}"} ${SWIFT_FLAGS:-}
# shellcheck disable=SC2086
bin_dir="$(swift build --configuration "$configuration" ${arch_flags[@]+"${arch_flags[@]}"} --show-bin-path ${SWIFT_FLAGS:-})"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks"
cp "$bin_dir/NotchFleet" "$app/Contents/MacOS/NotchFleet"
ditto "$bin_dir/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"
cp Support/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"

# Load frameworks from inside the app, and drop search paths that point into this checkout.
binary="$app/Contents/MacOS/NotchFleet"
install_name_tool -add_rpath "@executable_path/../Frameworks" "$binary"
otool -l "$binary" | awk '/cmd LC_RPATH/ { getline; getline; print $2 }' | while read -r rpath; do
    if [[ "$rpath" == "$PWD"* ]]; then install_name_tool -delete_rpath "$rpath" "$binary"; fi
done

plist="$app/Contents/Info.plist"
sed -e "s/@VERSION@/$version/g" -e "s/@BUILD@/$build_number/g" Support/Info.plist >"$plist"
if [[ "${UPDATES:-0}" == 1 ]]; then
    /usr/libexec/PlistBuddy \
        -c "Add :SUFeedURL string $feed_url" \
        -c "Add :SUPublicEDKey string $public_ed_key" \
        -c "Add :SUEnableAutomaticChecks bool true" \
        "$plist"
fi
plutil -lint -s "$plist"

if [[ -n "${SIGN_IDENTITY:-}" ]]; then
    # Inside out: Sparkle's helpers, then Sparkle, then the app. See Sparkle's
    # "Distributing your app" guide.
    sign() { codesign --force --timestamp --options runtime --sign "$SIGN_IDENTITY" "$@"; }
    sparkle="$app/Contents/Frameworks/Sparkle.framework/Versions/B"
    sign "$sparkle/XPCServices/Installer.xpc"
    sign --preserve-metadata=entitlements "$sparkle/XPCServices/Downloader.xpc"
    sign "$sparkle/Autoupdate"
    sign "$sparkle/Updater.app"
    sign "$app/Contents/Frameworks/Sparkle.framework"
    sign "$app"
    codesign --verify --deep --strict "$app"
else
    # An ad-hoc signature, so the app runs on the Mac that built it.
    codesign --force --sign - "$app"
fi

echo "Built $app ($version, build $build_number)"
