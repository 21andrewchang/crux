#!/usr/bin/env bash
# Archive and upload a build to App Store Connect, with no Xcode window open.
#
# Needs an App Store Connect API key, once:
#   App Store Connect -> Users and Access -> Integrations -> App Store Connect API
#   Generate a key with the App Manager role, download the .p8 (one chance only), and
#   put it where the toolchain looks for it:
#
#     mkdir -p ~/.appstoreconnect/private_keys
#     mv ~/Downloads/AuthKey_XXXXXXXXXX.p8 ~/.appstoreconnect/private_keys/
#
# Then export the two ids the page shows next to the key, or pass them in:
#   ASC_KEY_ID=XXXXXXXXXX ASC_ISSUER_ID=aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee scripts/upload.sh
set -euo pipefail

cd "$(dirname "$0")/.."

: "${ASC_KEY_ID:?set ASC_KEY_ID to the App Store Connect API key id}"
: "${ASC_ISSUER_ID:?set ASC_ISSUER_ID to the issuer id shown above the key list}"

KEY_PATH="${ASC_KEY_PATH:-$HOME/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8}"
[ -f "$KEY_PATH" ] || { echo "No key at $KEY_PATH"; exit 1; }

OUT="${TMPDIR:-/tmp}/crux-upload"
ARCHIVE="${ASC_ARCHIVE:-$OUT/Crux.xcarchive}"
mkdir -p "$OUT"

# A failed export should not cost another archive. Point ASC_ARCHIVE at one that already
# built and the upload runs straight off it.
if [ -n "${ASC_ARCHIVE:-}" ]; then
  [ -d "$ARCHIVE" ] || { echo "No archive at $ARCHIVE"; exit 1; }
  echo "==> Reusing archive $ARCHIVE"
  BUILD="${ASC_BUILD:-reused}"
else
  rm -rf "$OUT"; mkdir -p "$OUT"

# Build numbers are per-version and must always go up. Read what is there, add one, and
# pass it in rather than editing the project — a rejected upload should not leave a
# bumped number committed behind it.
CURRENT=$(xcodebuild -project Climb.xcodeproj -scheme Climb -showBuildSettings 2>/dev/null \
          | awk -F' = ' '/ CURRENT_PROJECT_VERSION/ {print $2; exit}')
BUILD="${ASC_BUILD:-$((CURRENT + 1))}"
[ -n "${ASC_ARCHIVE:-}" ] || echo "==> Archiving build $BUILD"

xcodebuild -project Climb.xcodeproj -scheme Climb -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$ARCHIVE" \
  CURRENT_PROJECT_VERSION="$BUILD" \
  -allowProvisioningUpdates \
  -authenticationKeyPath "$KEY_PATH" \
  -authenticationKeyID "$ASC_KEY_ID" \
  -authenticationKeyIssuerID "$ASC_ISSUER_ID" \
  -quiet archive
fi

cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>uploadSymbols</key><true/>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
PLIST

echo "==> Uploading"
xcodebuild -exportArchive -archivePath "$ARCHIVE" \
  -exportOptionsPlist "$OUT/ExportOptions.plist" \
  -exportPath "$OUT/export" \
  -allowProvisioningUpdates \
  -authenticationKeyPath "$KEY_PATH" \
  -authenticationKeyID "$ASC_KEY_ID" \
  -authenticationKeyIssuerID "$ASC_ISSUER_ID"

echo "==> Uploaded build $BUILD. Processing takes 5-30 minutes before it can be selected."
