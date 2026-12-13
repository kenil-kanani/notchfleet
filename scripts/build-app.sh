#!/usr/bin/env bash
# Builds dist/NotchFleet.app from the Swift package.
#
#   scripts/build-app.sh                        Release build
#   CONFIGURATION=debug scripts/build-app.sh    Debug build
#   VERSION=0.1.0 BUILD_NUMBER=7 scripts/build-app.sh
#
# SWIFT_FLAGS is passed to `swift build`. `make app` sets it when needed.
set -euo pipefail

cd "$(dirname "$0")/.."

configuration="${CONFIGURATION:-release}"
version="${VERSION:-0.0.0}"
build_number="${BUILD_NUMBER:-1}"
app="dist/NotchFleet.app"

# shellcheck disable=SC2086 # SWIFT_FLAGS holds several flags on purpose.
swift build --configuration "$configuration" --product NotchFleet ${SWIFT_FLAGS:-}
# shellcheck disable=SC2086
bin_dir="$(swift build --configuration "$configuration" --show-bin-path ${SWIFT_FLAGS:-})"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin_dir/NotchFleet" "$app/Contents/MacOS/NotchFleet"
cp Support/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
sed -e "s/@VERSION@/$version/g" -e "s/@BUILD@/$build_number/g" Support/Info.plist >"$app/Contents/Info.plist"
plutil -lint -s "$app/Contents/Info.plist"

# An ad-hoc signature, so the app runs on the Mac that built it.
codesign --force --sign - "$app"

echo "Built $app ($version, build $build_number)"
