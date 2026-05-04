#!/bin/bash
# Bundles the SPM executable into a proper macOS .app so it shows a dock icon
# and can be launched from Finder.
set -euo pipefail

cd "$(dirname "$0")"

CONFIG="${1:-release}"
APP_NAME="PainlessMetals"
APP_DIR="build/${APP_NAME}.app"

echo "Building (${CONFIG})…"
swift build -c "${CONFIG}"

BIN_PATH="$(swift build -c "${CONFIG}" --show-bin-path)/${APP_NAME}"
test -f "${BIN_PATH}" || { echo "Binary not found: ${BIN_PATH}"; exit 1; }

echo "Bundling .app at ${APP_DIR}…"
rm -rf "${APP_DIR}"
mkdir -p "${APP_DIR}/Contents/MacOS" "${APP_DIR}/Contents/Resources"
cp "${BIN_PATH}" "${APP_DIR}/Contents/MacOS/${APP_NAME}"

cat > "${APP_DIR}/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>           <string>Painless Metals</string>
    <key>CFBundleDisplayName</key>    <string>Painless Metals</string>
    <key>CFBundleExecutable</key>     <string>PainlessMetals</string>
    <key>CFBundleIdentifier</key>     <string>com.chengluyu.PainlessMetals</string>
    <key>CFBundleVersion</key>        <string>1</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundlePackageType</key>    <string>APPL</string>
    <key>LSMinimumSystemVersion</key> <string>14.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>LSUIElement</key>            <false/>
</dict>
</plist>
PLIST

# Ad-hoc sign so Gatekeeper lets us run it.
codesign --force --sign - "${APP_DIR}" >/dev/null 2>&1 || true

echo "Done. Open with: open ${APP_DIR}"
