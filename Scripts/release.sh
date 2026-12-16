#!/bin/bash
# Package an Xcode export. Publishing to GitHub is a separate manual step.
set -euo pipefail

die() { echo "Error: $*" >&2; exit 1; }
usage() {
    cat <<'EOF'
Usage: ./Scripts/release.sh [--test] /path/to/Dropdeck.app

  Default   Package a Developer ID export, submit the DMG to Apple for
            notarization, then generate and verify a signed Sparkle feed.
  --test    Accept a development build. Skip notarization and GitHub access.
            Use an invalid download URL and disposable output.

Options: SPARKLE_BIN (Sparkle tools directory), NOTARY_PROFILE (default
Dropdeck-Notary), SIGNING_IDENTITY (override the app signer's fingerprint).
EOF
}

test_mode=false
case ${1:-} in
    -h|--help) usage; exit 0 ;;
    --test) test_mode=true; shift ;;
esac
[[ $# == 1 && $1 != -* ]] || { usage >&2; exit 2; }
[[ -d "$1/Contents" && ${1%/} == *.app ]] || die "Expected an exported Dropdeck.app at $1"
app=$(cd "$1" && pwd -P)
root=$(cd "$(dirname "$0")/.." && pwd -P)
info="$app/Contents/Info.plist"
profile=${NOTARY_PROFILE:-Dropdeck-Notary}
plist() { plutil -extract "$1" raw "${2:-$info}"; }

bundle=$(plist CFBundleIdentifier)
version=$(plist CFBundleShortVersionString)
build=$(plist CFBundleVersion)
[[ $bundle == GPE-Club.Dropdeck ]] || die "Unexpected app identifier: $bundle"
[[ $version =~ ^[0-9]+([.][0-9]+){0,2}$ && $build =~ ^[1-9][0-9]*$ ]] ||
    die "Expected a numeric version and a positive integer build number."
tag="v$version"
feed=$(plist SUFeedURL)
[[ $feed == "$(plist SUFeedURL "$root/Config/Info.plist")" &&
   $feed == https://github.com/*/*/releases/latest/download/appcast.xml ]] ||
    die "The exported update URL does not match the project's GitHub feed."
repo=${feed%/releases/latest/download/appcast.xml}
prefix="$repo/releases/download/$tag/"
output="$root/build/releases/$tag"
echo "Dropdeck $version ($build)"
if $test_mode; then
    prefix="https://example.invalid/$tag/"
    echo "Local test only. No release will be created."
else
    [[ ! -e $output ]] || die "$output already exists. Move it aside before rebuilding."
fi

codesign --verify --deep --strict "$app"
mkdir -p "$root/build"
work=$(mktemp -d "$root/build/.release.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
trap 'exit 1' HUP INT TERM

if ! $test_mode; then
    details=$(codesign -dvv --extract-certificates="$work/signer" "$app" 2>&1)
    authority=$(awk -F= '/^Authority=/{print $2; exit}' <<< "$details")
    team=$(awk -F= '/^TeamIdentifier=/{print $2}' <<< "$details")
    [[ $authority == "Developer ID Application: "* && $team == 3TGZ85KSRW ]] ||
        die "Export Dropdeck with the team's Developer ID Application certificate in Xcode."
    # Renewed certificates can share a name. codesign accepts the leaf certificate's SHA-1 fingerprint.
    identity=${SIGNING_IDENTITY:-}
    if [[ -z $identity ]]; then
        [[ -s "$work/signer0" ]] || die "Could not extract the exported app's signing certificate."
        identity=$(shasum -a 1 < "$work/signer0" | awk '{print toupper($1)}')
        [[ $identity =~ ^[0-9A-F]{40}$ ]] || die "Could not read the signing certificate fingerprint."
    fi
fi

for flag in SURequireSignedFeed SURequireFeedBundleIdentifier SUVerifyUpdateBeforeExtraction; do
    [[ $(plist "$flag") == true ]] || die "$flag must be enabled in the app."
done
sparkle_version=$(plist CFBundleShortVersionString "$app/Contents/Frameworks/Sparkle.framework/Resources/Info.plist")
tools=${SPARKLE_BIN:-}
if [[ -z $tools ]]; then
    for candidate in "$HOME"/Library/Developer/Xcode/DerivedData/Dropdeck-*/SourcePackages/artifacts/sparkle/Sparkle/bin; do
        [[ -x $candidate/generate_appcast ]] || continue
        framework="$candidate/../Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"
        if [[ $(plist CFBundleShortVersionString "$framework/Resources/Info.plist") == "$sparkle_version" ]]; then
            tools=$candidate
            break
        fi
    done
fi
for tool in generate_keys generate_appcast sign_update; do
    [[ -x $tools/$tool ]] || die "Set SPARKLE_BIN to the Sparkle $sparkle_version bin directory."
done
key=$("$tools/generate_keys" -p)
[[ -n $key && $key == "$(plist SUPublicEDKey)" && $key == "$(plist SUPublicEDKey "$root/Config/Info.plist")" ]] ||
    die "The Sparkle Keychain key, exported app and project public keys must match."
echo "Verified the app and Sparkle signing key."

xml() { xmllint --nonet --xpath "$1" "$2"; }
verify_feed() {
    "$tools/sign_update" --verify "$1"
    [[ $(xml 'string(/rss/channel/*[local-name()="bundleIdentifier"])' "$1") == "$bundle" ]] ||
        die "The signed appcast belongs to a different app."
}

if ! $test_mode; then
    previous="$work/previous.xml"
    http=$(curl -sSL --proto '=https' --max-time 30 --max-filesize 5242880 \
        -o "$previous" -w '%{http_code}' "$feed")
    case $http in
        200)
            verify_feed "$previous"
            old=$(xml 'string(/rss/channel/item[1]/*[local-name()="version"])' "$previous")
            [[ $old =~ ^[1-9][0-9]*$ && $build -gt $old ]] ||
                die "Increase the Xcode build number above the published build ($old)."
            [[ $(xml 'string(/rss/channel/item[1]/*[local-name()="shortVersionString"])' "$previous") != "$version" ]] ||
                die "Version $version is already published. Increase the Xcode version for a new tag."
            ;;
        404) echo "No published appcast found (404). Treating this as the first release." ;;
        *) die "Could not check the previous appcast (HTTP $http)." ;;
    esac
fi

stage="$work/installer"
assets="$work/assets"
mkdir "$stage" "$assets"
ditto "$app" "$stage/Dropdeck.app"
ln -s /Applications "$stage/Applications"
dmg="$assets/Dropdeck.dmg"
cast="$assets/appcast.xml"
hdiutil create -quiet -volname Dropdeck -srcfolder "$stage" -format UDZO -fs HFS+ "$dmg"
echo "Created Dropdeck.dmg."

if ! $test_mode; then
    codesign --sign "$identity" --timestamp "$dmg" ||
        die "Check 'security find-identity -v -p codesigning' and set SIGNING_IDENTITY to a valid Developer ID Application fingerprint for team $team."
    codesign --verify --strict "$dmg"
    disk_signature=$(codesign -dvv "$dmg" 2>&1)
    [[ $disk_signature == *"Authority=Developer ID Application: "* &&
       $disk_signature == *"TeamIdentifier=$team"* ]] ||
        die "Use a Developer ID Application identity from the app's team to sign the DMG."
    echo "Submitting the signed disk image to Apple using Keychain profile ${profile}..."
    result="$work/notary.plist"
    xcrun notarytool submit "$dmg" --keychain-profile "$profile" --wait --output-format plist > "$result" ||
        { cat "$result" >&2; die "Notarization failed. Check your Keychain profile and the submission status."; }
    [[ $(plist status "$result") == Accepted ]] ||
        die "Apple did not accept the DMG. See: xcrun notarytool log $(plist id "$result") --keychain-profile '$profile'"
    xcrun stapler staple "$dmg"
    xcrun stapler validate "$dmg"
    codesign --verify --strict "$dmg"
    echo "Notarized and stapled the disk image."
fi
hdiutil verify -quiet "$dmg"

# Stapling changes the DMG bytes. Sparkle must sign the final file.
"$tools/generate_appcast" --maximum-deltas 0 --download-url-prefix "$prefix" "$assets/"
verify_feed "$cast"
item=/rss/channel/item
[[ $(xml "count($item)" "$cast") == 1 &&
   $(xml "string($item/*[local-name()='version'])" "$cast") == "$build" &&
   $(xml "string($item/*[local-name()='shortVersionString'])" "$cast") == "$version" &&
   $(xml "string($item/enclosure/@url)" "$cast") == "${prefix}Dropdeck.dmg" &&
   $(xml "string($item/enclosure/@length)" "$cast") == "$(stat -f %z "$dmg")" ]] ||
    die "Generated appcast metadata does not match the release."
signature=$(xml "string($item/enclosure/@*[local-name()='edSignature'])" "$cast")
[[ -n $signature ]] || die "Missing Sparkle DMG signature."
"$tools/sign_update" --verify "$dmg" "$signature"
echo "Verified disk image, signed appcast and Sparkle update signature."

if $test_mode; then
    echo "Test passed. Temporary files will be removed."
else
    mkdir -p "$root/build/releases"
    mkdir "$output"
    mv "$dmg" "$cast" "$output/"
    echo "Ready for GitHub release $tag. Upload both files from $output"
    echo "$repo/releases/new?tag=$tag"
    if [[ -t 1 ]]; then open "$output" || echo "Could not open Finder."; fi
fi
