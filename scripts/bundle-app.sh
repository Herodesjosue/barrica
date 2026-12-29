#!/bin/bash
# Compila la app y la CLI en release y arma build/Barrica.app con firma ad-hoc.
# La firma ad-hoc basta para usarla en tu Mac; para distribuirla haría falta notarizar.
#
# Uso: scripts/bundle-app.sh [carpeta-de-salida]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$ROOT/build}"
VERSION="0.1.0"
cd "$ROOT"

SDK_VERSION="$(xcrun --show-sdk-version)"

# Enlazar contra el SDK instalado (p. ej. 26/27) habilita Liquid Glass nativo en macOS Tahoe+,
# manteniendo compatibilidad de ejecución desde macOS 14.
swift build -c release --product BarricaApp \
    -Xlinker -platform_version -Xlinker macos -Xlinker 14.0 -Xlinker "$SDK_VERSION"
swift build -c release --product barrica
swift build -c release --product BarricaGameHost
BIN="$(swift build -c release --show-bin-path)"

APP="$OUT/Barrica.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Helpers"
cp "$BIN/BarricaApp" "$APP/Contents/MacOS/Barrica"
cp "$BIN/barrica" "$APP/Contents/Resources/barrica"
if [[ -f "$ROOT/assets/AppIcon.icns" ]]; then
    cp "$ROOT/assets/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

# Bundle auxiliar para activar Game Mode de macOS al lanzar juegos con Wine.
HOST_APP="$APP/Contents/Helpers/BarricaGameHost.app"
mkdir -p "$HOST_APP/Contents/MacOS"
cp "$BIN/BarricaGameHost" "$HOST_APP/Contents/MacOS/BarricaGameHost"
cat > "$HOST_APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>BarricaGameHost</string>
    <key>CFBundleIdentifier</key><string>com.herodesjosue.barrica.gamehost</string>
    <key>CFBundleExecutable</key><string>BarricaGameHost</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.games</string>
    <key>LSSupportsGameMode</key><true/>
    <key>NSAppSleepDisabled</key><true/>
    <key>LSBackgroundOnly</key><true/>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
EOF

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Barrica</string>
    <key>CFBundleDisplayName</key><string>Barrica</string>
    <key>CFBundleIdentifier</key><string>com.herodesjosue.barrica</string>
    <key>CFBundleExecutable</key><string>Barrica</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>CFBundleDevelopmentRegion</key><string>es</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.games</string>
    <key>LSSupportsGameMode</key><true/>
    <key>NSAppSleepDisabled</key><true/>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
EOF

# Sin App Sandbox: la app lanza el Wine del motor como subproceso, y eso el sandbox no lo permite.
codesign --force --sign - "$HOST_APP"
codesign --force --sign - "$APP/Contents/Resources/barrica"
codesign --force --sign - "$APP"
echo "$APP"
