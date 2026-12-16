# Releasing Dropdeck

Run these commands from the repository root. The script builds a disk image from an exported app. It never pushes commits, creates tags, or publishes to GitHub.

## One-time setup

Build Dropdeck in Xcode to resolve Sparkle. Use the Mac with your Developer ID Application certificate and Dropdeck's Sparkle signing key. Save Apple notarization credentials in Keychain if you haven't already.

```sh
xcrun notarytool store-credentials "Dropdeck-Notary"
```

To use an existing profile, set `NOTARY_PROFILE` to its name. For custom Xcode build locations, set `SPARKLE_BIN` to the directory containing `generate_appcast`, `generate_keys`, and `sign_update`.

The script signs the DMG with the exact certificate used for the exported app, even when several certificates share a name. If that private key is on another Mac, run `security find-identity -v -p codesigning` and set `SIGNING_IDENTITY` to the 40-character fingerprint of a local Developer ID Application identity for the same team.

## Test locally

```sh
./Scripts/release.sh --test "/path/to/Dropdeck.app"
```

This accepts a development build, creates a temporary DMG with an Applications shortcut, and signs and verifies the update and feed with Sparkle. It skips GitHub access, Developer ID signing of the DMG, and Apple notarization. It discards the files on exit.

## Publish a release

1. In Xcode, set the version and increase the integer build number. Choose **Product → Archive**. From Organizer, export a Developer ID Application–signed `Dropdeck.app`. The script notarizes the final disk image.
2. Run `./Scripts/release.sh "/path/to/Dropdeck.app"`. The script checks the latest signed feed when available, signs the DMG, submits it to Apple, staples the ticket, and verifies the Sparkle signatures. A 404 on the feed is treated as a first release.
3. On GitHub, create a release from the matching source commit with the exact tag printed by the script. For version `1.1`, use `v1.1` and attach both `Dropdeck.dmg` and `appcast.xml` from `build/releases/v1.1/`. Keep the filenames and contents unchanged. Publish it as the latest stable release.
4. Check the [download](https://github.com/BroWo1/Dropdeck/releases/latest/download/Dropdeck.dmg) and [appcast](https://github.com/BroWo1/Dropdeck/releases/latest/download/appcast.xml). For subsequent releases, open **Settings → General → Check for Updates** on the previous version.

The script refuses to overwrite an existing release directory. Move it aside if you need to regenerate the files before publication.
