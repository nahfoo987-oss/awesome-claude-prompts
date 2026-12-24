#!/bin/bash
# Builds "dist/Hive Terminal.app", or the path in HIVE_APP. Signed for this Mac only (ad hoc), so it isn't for distribution.
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG="${1:-release}"
swift build -c "$CONFIG" --product HiveTerminal
swift build -c "$CONFIG" --product hive
BIN="$(swift build -c "$CONFIG" --show-bin-path)"
APP="${HIVE_APP:-dist/Hive Terminal.app}"  # set HIVE_APP to build a candidate without touching the installed app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/HiveTerminal" "$APP/Contents/MacOS/HiveTerminal"
mkdir -p "$APP/Contents/Helpers"; cp "$BIN/hive" "$APP/Contents/Helpers/hive"
cp -R Sources/HiveTerminal/Resources/Fonts "$APP/Contents/Resources/Fonts"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Hive Terminal</string>
<key>CFBundleDisplayName</key><string>Hive Terminal</string>
<key>CFBundleIdentifier</key><string>dev.hive.terminal</string>
<key>CFBundleExecutable</key><string>HiveTerminal</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSDesktopFolderUsageDescription</key><string>A program running in Hive Terminal wants to use files on your Desktop.</string>
<key>NSDocumentsFolderUsageDescription</key><string>A program running in Hive Terminal wants to use files in Documents.</string>
<key>NSDownloadsFolderUsageDescription</key><string>A program running in Hive Terminal wants to use files in Downloads.</string>
</dict></plist>
P
codesign --force --sign - "$APP/Contents/Helpers/hive"
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
echo "Built $APP"
