#!/bin/zsh
# Builds DeckPlanner.app next to this script. Same scheme as Emerson: VERSION is set here,
# and the build number is the git commit count (so commit first, then build).
set -e
cd "$(dirname "$0")"
VERSION="0.1.0"
BUILD=$(git rev-list --count HEAD 2>/dev/null || echo 1)
swift build -c release
BIN=$(swift build -c release --show-bin-path)/DeckPlanner
APP=DeckPlanner.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/DeckPlanner"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>DeckPlanner</string>
  <key>CFBundleDisplayName</key><string>DeckPlanner</string>
  <key>CFBundleExecutable</key><string>DeckPlanner</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIdentifier</key><string>com.brandonhull.deckplanner</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.0.0</string>
  <key>CFBundleVersion</key><string>0</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
</dict></plist>
PLIST
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" -c "Set :CFBundleVersion $BUILD" "$APP/Contents/Info.plist"
# Signed with the first "Apple Development" certificate (like Emerson); ad-hoc if there isn't one.
IDENTITY="${DECKPLANNER_SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')}"
IDENTITY="${IDENTITY:--}"
codesign --force --sign "$IDENTITY" "$APP"
touch "$APP" # so Finder and the Dock notice a changed icon
echo "Built $PWD/$APP  (version $VERSION, build $BUILD)"
