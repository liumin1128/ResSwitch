#!/bin/zsh
# Build, sign and package ResSwitch for the Mac App Store.
#
#   ./scripts/build-appstore.sh
#
# Requires:
#   - "3rd Party Mac Developer Application/Installer: min liu (5JJTMSTZVG)"
#     in the signing keychain (KC below)
#   - build/ResSwitch_Mac_App_Store.provisionprofile
#
# Produces build/ResSwitch.app and dist/ResSwitch-<version>-appstore.pkg.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP_NAME="ResSwitch"
TEAM="5JJTMSTZVG"
BUNDLE_ID="com.liumin.resswitch"
KC="${KC:-/tmp/asc/signing.keychain-db}"
APP_SIGN="3rd Party Mac Developer Application: min liu ($TEAM)"
INSTALLER_SIGN="3rd Party Mac Developer Installer: min liu ($TEAM)"
PROFILE="${PROFILE:-$ROOT/build/ResSwitch_Mac_App_Store.provisionprofile}"

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
BUILD=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" Resources/Info.plist)
STAGE="$ROOT/build/$APP_NAME.app"
PKG="$ROOT/dist/$APP_NAME-$VERSION-appstore.pkg"

echo "== Building release for App Store (APP_STORE flag)"
swift build -c release -Xswiftc -DAPP_STORE --product "$APP_NAME"

echo "== Assembling bundle"
rm -rf "$STAGE"
mkdir -p "$STAGE/Contents/MacOS" "$STAGE/Contents/Resources"
cp ".build/release/$APP_NAME" "$STAGE/Contents/MacOS/$APP_NAME"
cp Resources/Info.plist "$STAGE/Contents/Info.plist"
cp Resources/AppIcon.icns "$STAGE/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$STAGE/Contents/PkgInfo"
chmod +x "$STAGE/Contents/MacOS/$APP_NAME"

/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD" "$STAGE/Contents/Info.plist"

echo "== Embedding provisioning profile"
cp "$PROFILE" "$STAGE/Contents/embedded.provisionprofile"
chmod 644 "$STAGE/Contents/embedded.provisionprofile"
xattr -cr "$STAGE"

echo "== Writing entitlements"
ENT="$(mktemp -t resswitch-ent).plist"
cat > "$ENT" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>com.apple.application-identifier</key>
  <string>$TEAM.$BUNDLE_ID</string>
  <key>com.apple.developer.team-identifier</key>
  <string>$TEAM</string>
  <key>com.apple.security.app-sandbox</key>
  <true/>
</dict>
</plist>
PLIST

if [[ -n "${KC_PASS:-}" ]]; then
    security unlock-keychain -p "$KC_PASS" "$KC"
else
    security unlock-keychain "$KC"
fi

echo "== Signing app"
codesign --keychain "$KC" --force --options runtime \
  --entitlements "$ENT" \
  --sign "$APP_SIGN" \
  --timestamp "$STAGE"
codesign --verify --deep --strict --verbose=2 "$STAGE"
rm -f "$ENT"

echo "== Checking entitlements"
codesign -d --entitlements :- "$STAGE" 2>/dev/null | plutil -p - | grep -E "application-identifier|team-identifier|app-sandbox"

echo "== Building unsigned pkg"
mkdir -p "$(dirname "$PKG")" build/pkg
rm -f build/pkg/unsigned.pkg "$PKG"
productbuild --component "$STAGE" /Applications build/pkg/unsigned.pkg

echo "== Signing pkg (needs the keychain in the search list)"
ORIGINAL_KEYCHAINS=$(security list-keychains -d user | sed -e 's/^[[:space:]]*//' -e 's/"//g' | tr '\n' ' ')
security list-keychains -d user -s "$KC" $ORIGINAL_KEYCHAINS
trap 'security list-keychains -d user -s $ORIGINAL_KEYCHAINS' EXIT

productsign --sign "$INSTALLER_SIGN" build/pkg/unsigned.pkg "$PKG"
pkgutil --check-signature "$PKG"

echo ""
echo "✅ $STAGE"
echo "✅ $PKG  ($(stat -f %z "$PKG") bytes)"
