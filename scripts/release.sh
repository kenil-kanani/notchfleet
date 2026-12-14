#!/usr/bin/env bash
# Builds, signs, notarizes and publishes a NotchFleet release. See RELEASING.md.
#
#   scripts/release.sh 0.2.0
#
# Run it on main, after the release's CHANGELOG.md section is merged. It:
#   1. builds a universal app with the update feed, signed with Developer ID
#   2. notarizes and staples the app, then puts it in a disk image
#   3. signs, notarizes and staples the disk image
#   4. signs the update and writes the Sparkle appcast
#   5. publishes a GitHub release with NotchFleet.dmg and appcast.xml
#   6. points the Homebrew cask at the new version
#
# DRY_RUN=1 stops after step 4 and publishes nothing.
set -euo pipefail

cd "$(dirname "$0")/.."

version="${1:?Usage: scripts/release.sh <version>, like 0.2.0}"
tag="v$version"
repo="kenil-kanani/notchfleet"
tap="kenil-kanani/homebrew-tap"
identity="${SIGN_IDENTITY:-Developer ID Application: Kenil Kanani (6PVRB57WK3)}"
notary_profile="${NOTARY_PROFILE:-notchfleet}"
sparkle_account="${SPARKLE_ACCOUNT:-notchfleet}"
sparkle_bin=".build/artifacts/sparkle/Sparkle/bin"
out="dist/release"

step() { printf '\n==> %s\n' "$*"; }
fail() {
    echo "error: $*" >&2
    exit 1
}

step "Checking the checkout"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "use a version like 0.2.0"
[[ "$(git branch --show-current)" == main ]] || fail "release from main"
[[ -z "$(git status --porcelain)" ]] || fail "commit or stash your changes first"
git fetch --quiet --tags origin
[[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] || fail "main isn't in sync with origin/main"
if git rev-parse --quiet --verify "refs/tags/$tag" >/dev/null; then fail "$tag already exists"; fi
grep -q "^## $version " CHANGELOG.md || fail "CHANGELOG.md has no '## $version' section"
command -v gh >/dev/null || fail "install the GitHub CLI"

# Sparkle compares build numbers, so each release needs a higher one than the last.
build_number="$(git rev-list --count HEAD)"
rm -rf "$out"
mkdir -p "$out/updates"

step "Building NotchFleet $version (build $build_number)"
swift package resolve
UNIVERSAL=1 UPDATES=1 VERSION="$version" BUILD_NUMBER="$build_number" SIGN_IDENTITY="$identity" make app
app="dist/NotchFleet.app"

step "Notarizing the app"
ditto -c -k --keepParent "$app" "$out/NotchFleet.zip"
xcrun notarytool submit "$out/NotchFleet.zip" --keychain-profile "$notary_profile" --wait
xcrun stapler staple "$app"
rm "$out/NotchFleet.zip"

step "Making the disk image"
staging="$(mktemp -d)"
trap 'rm -rf "$staging"' EXIT
ditto "$app" "$staging/NotchFleet.app"
ln -s /Applications "$staging/Applications"
dmg="$out/NotchFleet.dmg"
hdiutil create -quiet -volname "NotchFleet" -srcfolder "$staging" -fs HFS+ -format UDZO -ov "$dmg"
codesign --force --timestamp --sign "$identity" "$dmg"

step "Notarizing the disk image"
xcrun notarytool submit "$dmg" --keychain-profile "$notary_profile" --wait
xcrun stapler staple "$dmg"
spctl --assess --type open --context context:primary-signature --verbose "$dmg"

step "Writing the appcast"
# The release notes are this version's CHANGELOG.md section.
notes="$out/notes.md"
awk -v heading="## $version " '
    index($0, heading) == 1 { found = 1; next }
    found && /^## / { exit }
    found { print }
' CHANGELOG.md | sed -e '/./,$!d' >"$notes"
# Every release ends by asking for a star, in the GitHub release and in Sparkle's window.
printf '\nLike NotchFleet? [Star it on GitHub](https://github.com/%s) so more T3 Code users find it.\n' \
    "$repo" >>"$notes"
cp "$dmg" "$out/updates/NotchFleet.dmg"
python3 - "$notes" "$out/updates/NotchFleet.html" <<'PY'
import html, re, sys
lines, out = open(sys.argv[1]).read().splitlines(), []
def inline(text):
    text = html.escape(text)
    text = re.sub(r"`([^`]+)`", r"<code>\1</code>", text)
    text = re.sub(r"\[([^\]]+)\]\(([^)\s]+)\)", r'<a href="\2">\1</a>', text)
    return re.sub(r"\*\*([^*]+)\*\*", r"<strong>\1</strong>", text)
# Blocks are ["h3" | "li" | "p", text]. A list item's wrapped lines are indented, and a
# paragraph's wrapped lines follow it directly, so both join the block before them.
blocks = []
for line in lines:
    if not line.strip():
        blocks.append(None)
    elif line.startswith("### "):
        blocks.append(["h3", line[4:].strip()])
    elif line.startswith("- "):
        blocks.append(["li", line[2:].strip()])
    elif blocks and blocks[-1] and (line.startswith(" ") and blocks[-1][0] == "li" or blocks[-1][0] == "p"):
        blocks[-1][1] += " " + line.strip()
    else:
        blocks.append(["p", line.strip()])
in_list = False
for block in filter(None, blocks):
    kind, text = block
    if in_list and kind != "li":
        out.append("</ul>")
    elif not in_list and kind == "li":
        out.append("<ul>")
    in_list = kind == "li"
    out.append(f"<{kind}>{inline(text)}</{kind}>")
if in_list:
    out.append("</ul>")
open(sys.argv[2], "w").write("\n".join(out) + "\n")
PY
"$sparkle_bin/generate_appcast" \
    --account "$sparkle_account" \
    --download-url-prefix "https://github.com/$repo/releases/download/$tag/" \
    --embed-release-notes \
    --link "https://notchfleet.app" \
    --full-release-notes-url "https://github.com/$repo/releases" \
    -o "$out/appcast.xml" \
    "$out/updates"

if [[ "${DRY_RUN:-0}" == 1 ]]; then
    step "Dry run: built $dmg and $out/appcast.xml, published nothing"
    exit 0
fi

step "Publishing $tag on GitHub"
gh release create "$tag" "$dmg" "$out/appcast.xml" \
    --repo "$repo" --target "$(git rev-parse HEAD)" --title "NotchFleet $version" --notes-file "$notes"

step "Updating the Homebrew cask"
sha256="$(shasum -a 256 "$dmg" | awk '{ print $1 }')"
tap_dir="$(mktemp -d)"
gh repo clone "$tap" "$tap_dir" -- --quiet
cask="$tap_dir/Casks/notchfleet.rb"
sed -i '' -e "s/^  version \".*\"/  version \"$version\"/" -e "s/^  sha256 \".*\"/  sha256 \"$sha256\"/" "$cask"
# Same author as this repo's commits, so the tap never picks up a different email.
git -C "$tap_dir" -c user.name="$(git config user.name)" -c user.email="$(git config user.email)" \
    commit --quiet --all --message "notchfleet $version"
git -C "$tap_dir" push --quiet
rm -rf "$tap_dir"

step "Released NotchFleet $version: https://github.com/$repo/releases/tag/$tag"
