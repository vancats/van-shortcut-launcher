#!/usr/bin/env bash
set -euo pipefail

REPO="vancats/van-shortcut-launcher"
APP_NAME="ShortcutLauncher"
MANIFEST_URL="https://github.com/${REPO}/releases/latest/download/latest.json"
TARGET_APP="/Applications/${APP_NAME}.app"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "==> Fetching latest release manifest..."
curl -fsSL "$MANIFEST_URL" -o "$TMP_DIR/latest.json"

read -r VERSION ZIP_URL EXPECTED_SHA < <(
  python3 - "$TMP_DIR/latest.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
print(d["version"], d["zipUrl"], d.get("sha256", ""))
PY
)

echo "==> Downloading ${APP_NAME} v${VERSION}..."
curl -fsSL "$ZIP_URL" -o "$TMP_DIR/${APP_NAME}.zip"

if [[ -n "$EXPECTED_SHA" ]]; then
  ACTUAL_SHA="$(shasum -a 256 "$TMP_DIR/${APP_NAME}.zip" | awk '{print $1}')"
  if [[ "$ACTUAL_SHA" != "$EXPECTED_SHA" ]]; then
    echo "ERROR: SHA256 mismatch!" >&2
    exit 1
  fi
fi

echo "==> Installing to ${TARGET_APP}..."
ditto -xk "$TMP_DIR/${APP_NAME}.zip" "$TMP_DIR/extracted"
NEW_APP="$TMP_DIR/extracted/${APP_NAME}.app"
codesign --verify --deep --strict "$NEW_APP"

pkill -x "$APP_NAME" 2>/dev/null || true
sleep 0.5
rm -rf "$TARGET_APP"
mv "$NEW_APP" "$TARGET_APP"
xattr -cr "$TARGET_APP" 2>/dev/null || true
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$TARGET_APP" >/dev/null 2>&1 || true

open "$TARGET_APP"
echo "==> Installed and launched ${APP_NAME} v${VERSION}."
