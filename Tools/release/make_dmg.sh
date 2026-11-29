#!/bin/zsh
# Build Zenith.dmg for release: Release build → Developer ID signature (hardened runtime, secure
# timestamp) → notarize + staple the app → DMG with an Applications shortcut → sign, notarize and
# staple the DMG → Gatekeeper check.
#
#   Tools/release/make_dmg.sh                      # signs + notarizes if it can, else an unsigned test DMG
#   Tools/release/make_dmg.sh --skip-notarize      # signed but not notarized (local testing)
#
# Without a Developer ID (no paid account) it makes a "friends" build instead: signed with your
# stable local identity from Config/Local.xcconfig when there is one (else ad-hoc), not notarized.
# macOS then blocks the first open once (Privacy & Security › Open Anyway, see README), but a
# stable identity keeps people's Accessibility grant across updates; ad-hoc loses it every time.
#
# Notarized setup (needs a paid Apple Developer account):
#   1. Xcode › Settings › Accounts › Manage Certificates › + › Developer ID Application
#   2. Store notary credentials in your keychain (you type the app-specific password yourself):
#        xcrun notarytool store-credentials zenith-notary --apple-id <you> --team-id <TEAM>
#   Override the names with ZENITH_SIGN_IDENTITY / ZENITH_NOTARY_PROFILE.
set -euo pipefail
cd "$(dirname "$0")/../.."

PROFILE=${ZENITH_NOTARY_PROFILE:-zenith-notary}
SKIP_NOTARIZE=0
[[ "${1:-}" == "--skip-notarize" ]] && SKIP_NOTARIZE=1

VERSION=$(awk -F'"' '/CFBundleShortVersionString/ {print $2; exit}' project.yml)
OUT=build/release
DD=build/release/dd
APP=$DD/Build/Products/Release/Zenith.app
DMG=$OUT/Zenith-$VERSION.dmg
rm -rf "$OUT"; mkdir -p "$OUT"

IDENTITY=${ZENITH_SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/ {print $2; exit}')}
LOCAL_ID=$(awk -F'= *' '/^CODE_SIGN_IDENTITY/ {print $2; exit}' Config/Local.xcconfig 2>/dev/null || true)
if [[ -z "$IDENTITY" && -n "$LOCAL_ID" ]]; then
  echo "▸ No Developer ID: friends build signed with \"$LOCAL_ID\" (stable, not notarized)."
  SIGN_ARGS=()   # Config/Local.xcconfig supplies the identity and its designated requirement
  SKIP_NOTARIZE=1
elif [[ -z "$IDENTITY" ]]; then
  echo "⚠︎  No Developer ID and no Config/Local.xcconfig: ad-hoc signed DMG."
  echo "   People must allow it once in Privacy & Security, and again after every update for Accessibility."
  SIGN_ARGS=(CODE_SIGN_IDENTITY=- ZENITH_APP_SIGN_FLAGS= OTHER_CODE_SIGN_FLAGS=)
  SKIP_NOTARIZE=1
else
  echo "▸ Signing as: $IDENTITY"
  SIGN_ARGS=(CODE_SIGN_IDENTITY="$IDENTITY" ZENITH_APP_SIGN_FLAGS= "OTHER_CODE_SIGN_FLAGS=--timestamp --options runtime")
fi

if (( ! SKIP_NOTARIZE )) && ! xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1; then
  echo "✗ No notary credentials in the keychain profile '$PROFILE'. See the setup steps at the top of this script,"
  echo "  or pass --skip-notarize for a signed-only build."
  exit 1
fi

echo "▸ Building Release $VERSION"
xcodegen generate --quiet
xcodebuild -project Zenith.xcodeproj -scheme Zenith -configuration Release -derivedDataPath "$DD" \
  "${SIGN_ARGS[@]}" build -quiet 2>&1 | grep -E "error:|warning: .*signing" || true
[[ -d "$APP" ]] || { echo "✗ Build failed"; exit 1; }

echo "▸ Verifying the signature"
codesign --verify --deep --strict --verbose=2 "$APP" 2>&1 | tail -2
codesign -d --entitlements - --xml "$APP" 2>/dev/null | grep -q get-task-allow && { echo "✗ get-task-allow is set (debug entitlement)"; exit 1; }

notarize() { # path
  echo "▸ Notarizing $(basename "$1") (usually 1–5 minutes)"
  xcrun notarytool submit "$1" --keychain-profile "$PROFILE" --wait --timeout 30m | tee "$OUT/notary.log"
  grep -q "status: Accepted" "$OUT/notary.log" || {
    id=$(awk '/  id:/ {print $2; exit}' "$OUT/notary.log")
    echo "✗ Notarization failed. Apple's log:"; xcrun notarytool log "$id" --keychain-profile "$PROFILE"; exit 1; }
}

if (( ! SKIP_NOTARIZE )); then
  ditto -c -k --keepParent "$APP" "$OUT/Zenith.zip"
  notarize "$OUT/Zenith.zip"
  xcrun stapler staple "$APP"
  rm "$OUT/Zenith.zip"
fi

echo "▸ Making the disk image"
VENV=build/tools/venv
if [[ ! -x $VENV/bin/dmgbuild ]]; then
  # dmgbuild writes Finder's window layout (background, icon positions) without scripting Finder.
  python3 -m venv $VENV && $VENV/bin/pip install -q dmgbuild==2.0.0
fi
swift Tools/release/dmg_background.swift "$OUT" >/dev/null
tiffutil -cathidpicheck "$OUT/background.png" "$OUT/background@2x.png" -out "$OUT/background.tiff" >/dev/null 2>&1
$VENV/bin/dmgbuild -s Tools/release/dmg_settings.py -D app="$APP" -D bg="$OUT/background.tiff" "Zenith $VERSION" "$DMG" >/dev/null
rm -f "$OUT"/background*.png "$OUT/background.tiff"

if [[ -n "$IDENTITY" ]]; then
  codesign --sign "$IDENTITY" --timestamp "$DMG"
  if (( ! SKIP_NOTARIZE )); then
    notarize "$DMG"
    xcrun stapler staple "$DMG"
    echo "▸ Gatekeeper check"
    spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
    spctl --assess --type execute --verbose=2 "$APP"
  fi
fi

shasum -a 256 "$DMG" | tee "$DMG.sha256"
echo "✓ $DMG"
