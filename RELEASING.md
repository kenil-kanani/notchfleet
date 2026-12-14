# Releasing NotchFleet

Releases are built on the maintainer's Mac, so the Developer ID certificate and the update
signing key never leave its Keychain. One command builds, notarizes and publishes a release,
and updates the Homebrew cask.

## What a release contains

| File | Where it's used |
| --- | --- |
| `NotchFleet.dmg` | The download on notchfleet.app, the Homebrew cask and Sparkle updates. Signed, notarized and stapled. The app inside is too. |
| `appcast.xml` | Sparkle's update feed. Apps read it from `releases/latest/download/appcast.xml`. |

Both keep the same names in every release, so
`https://github.com/kenil-kanani/notchfleet/releases/latest/download/NotchFleet.dmg` always
serves the newest version.

## One-time setup

1. **Developer ID certificate.** Install the "Developer ID Application" certificate for team
   `6PVRB57WK3` in your login Keychain. `security find-identity -v -p codesigning` lists it.
2. **Notarization.** Save a notarytool profile named `notchfleet`. Use an app-specific
   password from [account.apple.com](https://account.apple.com) → Sign-In and Security:

   ```sh
   xcrun notarytool store-credentials notchfleet --apple-id <your Apple ID> --team-id 6PVRB57WK3
   ```

3. **Update signing key.** The EdDSA key that signs updates lives in your Keychain under the
   account `notchfleet`. Its public half is `SUPublicEDKey` in `scripts/build-app.sh`. Back
   the private key up somewhere safe, like a password manager, because losing it means
   existing installs can't verify new updates:

   ```sh
   .build/artifacts/sparkle/Sparkle/bin/generate_keys --account notchfleet -x notchfleet-sparkle-key
   ```

   On a new Mac, bring it back with `-f notchfleet-sparkle-key` instead of `-x`.
4. **GitHub CLI.** Sign in with `gh auth login`. You need write access to this repo and to
   [kenil-kanani/homebrew-tap](https://github.com/kenil-kanani/homebrew-tap).

## Making a release

1. Open a pull request that adds the version's section to `CHANGELOG.md`, headed
   `## 0.2.0 - YYYY-MM-DD`. Merge it.
2. On an up-to-date `main`, run:

   ```sh
   make release VERSION=0.2.0
   ```

   To check everything up to the appcast without publishing, run
   `DRY_RUN=1 scripts/release.sh 0.2.0`.
3. Check the release page, then install from Homebrew or the website and confirm the app's
   **Check for Updates…** finds nothing newer.

Build numbers come from the commit count on `main`, so they always go up. Sparkle compares
them to decide what's newer.

## If something goes wrong

- **Notarization fails.** `xcrun notarytool log <submission id> --keychain-profile notchfleet`
  shows why. Nothing has been published yet, so fix it and run the release again.
- **The GitHub release exists but the cask didn't update.** Edit `version` and `sha256` in
  the tap's `Casks/notchfleet.rb` by hand. `shasum -a 256 dist/release/NotchFleet.dmg` gives
  the checksum.
- **A release is broken.** Publish a fixed version. Don't delete the release, since installed
  apps may be partway through updating from it.
