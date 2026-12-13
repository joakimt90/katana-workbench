#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-run}"
APP_NAME="KatanaWorkbench"
BUNDLE_ID="com.joakimthomter.katanaworkbench"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_BUNDLE="$ROOT_DIR/dist/$APP_NAME.app"
CONFIGURATION="debug"
if [[ "$MODE" == "--install" ]]; then
    CONFIGURATION="release"
    APP_BUNDLE="$ROOT_DIR/dist/release/$APP_NAME.app"
fi
case "$MODE" in
    run|--verify|verify|--debug|debug|--logs|logs|--telemetry|telemetry|--install) ;;
    *) echo "usage: $0 [run|--verify|--debug|--logs|--telemetry|--install]" >&2; exit 2 ;;
esac
APP_BINARY="$APP_BUNDLE/Contents/MacOS/$APP_NAME"
export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"

cd "$ROOT_DIR"
ps -axo pid=,comm= | awk -v binary="$APP_BINARY" '$2 == binary { print $1 }' | while read -r pid; do
    kill "$pid"
done
swift build -c "$CONFIGURATION"
BUILD_BINARY="$(swift build -c "$CONFIGURATION" --show-bin-path)/$APP_NAME"
BUILD_ASSETS="$(swift build -c "$CONFIGURATION" --show-bin-path)/${APP_NAME}_${APP_NAME}.bundle/Contents/Resources/Assets.car"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
ICON_SET="$ROOT_DIR/.build/katana-app-icon.iconset"
ICON_FILE="$APP_BUNDLE/Contents/Resources/KatanaWorkbench.icns"
ICON_SOURCE="$ROOT_DIR/assets/branding/production-kit/app-icon.png"
if [[ ! -f "$ICON_FILE" || "$ROOT_DIR/script/generate_app_icon.swift" -nt "$ICON_FILE" || "$ICON_SOURCE" -nt "$ICON_FILE" ]]; then
    swift "$ROOT_DIR/script/generate_app_icon.swift" "$ICON_SET" "$ICON_SOURCE"
    /usr/bin/iconutil --convert icns "$ICON_SET" --output "$ICON_FILE"
fi
cp "$BUILD_BINARY" "$APP_BINARY"
chmod +x "$APP_BINARY"
cp "$BUILD_ASSETS" "$APP_BUNDLE/Contents/Resources/Assets.car"
VERSION="$(sed -n 's/.*static let version = "\([0-9.]*\)".*/\1/p' "$ROOT_DIR/Sources/KatanaWorkbench/KatanaWorkbenchApp.swift")"
cat > "$APP_BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>$APP_NAME</string>
<key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
<key>CFBundleName</key><string>KatanaWorkbench</string>
<key>CFBundleIconFile</key><string>KatanaWorkbench.icns</string>
<key>NSAccentColorName</key><string>AccentColor</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>56</string>
<key>NSMicrophoneUsageDescription</key><string>Use the Katana USB guitar signal while the tuner is open.</string>
<key>KatanaSourceRevision</key><string>$(git rev-parse HEAD)</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
/usr/bin/codesign --force --deep --sign - "$APP_BUNDLE"
/usr/bin/codesign --verify --deep --strict "$APP_BUNDLE"

open_app() {
    /usr/bin/open -n "$APP_BUNDLE"
}

case "$MODE" in
    run)
        open_app
        ;;
    --install)
        INSTALL_ROOT="/Applications/HOMEDEV"
        INSTALLED_APP="$INSTALL_ROOT/$APP_NAME.app"
        mkdir -p "$INSTALL_ROOT"
        if [[ -e "$INSTALLED_APP" ]]; then
            if [[ -L "$INSTALLED_APP" || ! -d "$INSTALLED_APP/Contents" ]]; then
                echo "Install target is not a regular app bundle: $INSTALLED_APP" >&2
                exit 1
            fi
            BACKUP_ROOT="/Applications/.HOMEDEV_BACKUPS"
            mkdir -p "$BACKUP_ROOT"
            /usr/bin/tar -czf "$BACKUP_ROOT/$APP_NAME-$(date +%Y%m%dT%H%M%S)-$$.tar.gz" -C "$INSTALL_ROOT" "$APP_NAME.app"
        fi
        ps -axo pid=,comm= | awk -v debug="$ROOT_DIR/dist/$APP_NAME.app/Contents/MacOS/$APP_NAME" -v installed="$INSTALLED_APP/Contents/MacOS/$APP_NAME" '$2 == debug || $2 == installed { print $1 }' | while read -r pid; do
            kill "$pid"
        done
        /usr/bin/ditto "$APP_BUNDLE" "$INSTALLED_APP"
        /usr/bin/codesign --verify --deep --strict "$INSTALLED_APP"
        cmp "$APP_BINARY" "$INSTALLED_APP/Contents/MacOS/$APP_NAME"
        /usr/bin/open "$INSTALLED_APP"
        echo "Installed $INSTALLED_APP"
        ;;
    --verify|verify)
        open_app
        sleep 2
        /usr/bin/pgrep -x "$APP_NAME" >/dev/null
        ;;
    --debug|debug)
        /usr/bin/lldb -- "$APP_BINARY"
        ;;
    --logs|logs)
        open_app
        /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\""
        ;;
    --telemetry|telemetry)
        open_app
        /usr/bin/log stream --info --style compact --predicate "subsystem == \"$BUNDLE_ID\""
        ;;
    *)
        echo "usage: $0 [run|--verify|--debug|--logs|--telemetry|--install]" >&2
        exit 2
        ;;
esac
