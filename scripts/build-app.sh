#!/usr/bin/env bash
# Builds a release binary and wraps it in build/Cribbage.app
#
# usage: scripts/build-app.sh [--install]
#   --install   also copy the app into /Applications (override with INSTALL_DIR=...),
#               quitting a running copy first.
set -euo pipefail
cd "$(dirname "$0")/.."

INSTALL=false
for arg in "$@"; do
    case "$arg" in
        --install) INSTALL=true ;;
        -h|--help) sed -n '2,6p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "Unknown option: $arg (try --help)" >&2; exit 1 ;;
    esac
done
INSTALL_DIR="${INSTALL_DIR:-/Applications}"
BUNDLE_ID="local.cribbage.game"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/Cribbage"
APP="build/Cribbage.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Cribbage"

if [[ -f icon.png ]]; then
    swift scripts/make-icon.swift icon.png "$APP/Contents/Resources/AppIcon.icns"
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Cribbage</string>
    <key>CFBundleDisplayName</key><string>Cribbage</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleExecutable</key><string>Cribbage</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.card-games</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP" >/dev/null 2>&1 || true
echo "Built $APP"

if $INSTALL; then
    DEST="$INSTALL_DIR/Cribbage.app"
    if [[ ! -w "$INSTALL_DIR" ]]; then
        echo "Can't write to $INSTALL_DIR. Try: INSTALL_DIR=~/Applications $0 --install" >&2
        exit 1
    fi
    # Quit a running copy so it can be replaced cleanly.
    if pgrep -xq Cribbage; then
        echo "Quitting running Cribbage…"
        osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
        for _ in {1..50}; do pgrep -xq Cribbage || break; sleep 0.1; done
        if pgrep -xq Cribbage; then
            echo "Cribbage is still running; quit it and re-run with --install." >&2
            exit 1
        fi
    fi
    rm -rf "$DEST"
    ditto "$APP" "$DEST"
    # Nudge Launch Services so Spotlight/Dock pick up the new build and icon.
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST" >/dev/null 2>&1 || true
    echo "Installed $DEST"
fi
