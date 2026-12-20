#!/bin/bash
set -euo pipefail

APP_NAME="Klipski"
BUNDLE_ID="com.klipski.app"
# In CI usa la versione dal tag (es. v1.0.6 → 1.0.6); in locale il default.
if [[ "${GITHUB_REF_NAME:-}" == v* ]]; then
    VERSION="${GITHUB_REF_NAME#v}"
else
    VERSION="1.2.3"
fi
APP="$APP_NAME.app"
DEST="/Applications/$APP"

echo "▶ Compilo $APP_NAME in release..."
swift build -c release

BIN=".build/release/$APP_NAME"
if [ ! -f "$BIN" ]; then
    echo "✗ Binario non trovato in $BIN" >&2
    exit 1
fi

echo "▶ Assemblo il bundle $APP..."
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"

if [ -f "Resources/$APP_NAME.icns" ]; then
    cp "Resources/$APP_NAME.icns" "$APP/Contents/Resources/$APP_NAME.icns"
fi

# Localizzazioni: copia tutte le cartelle <lingua>.lproj nel bundle.
for lproj in Resources/*.lproj; do
    [ -d "$lproj" ] && cp -R "$lproj" "$APP/Contents/Resources/"
done
cp Resources/changelog.json "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundleDisplayName</key>
    <string>$APP_NAME</string>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleDevelopmentRegion</key>
    <string>it</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>it</string>
        <string>en</string>
        <string>es</string>
        <string>fr</string>
        <string>de</string>
        <string>pt</string>
        <string>ru</string>
        <string>ja</string>
        <string>zh-Hans</string>
        <string>ar</string>
    </array>
    <key>CFBundleVersion</key>
    <string>$VERSION</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleIconFile</key>
    <string>$APP_NAME</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSHumanReadableCopyright</key>
    <string>Klipski</string>
</dict>
</plist>
EOF

# Firma Developer ID se il certificato è nel portachiavi (o in SIGN_IDENTITY), altrimenti ad-hoc.
SIGN_IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | grep "Developer ID Application" | head -1 | awk '{print $2}')}"
if [ -n "$SIGN_IDENTITY" ]; then
    echo "▶ Firma Developer ID (hardened runtime)..."
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
    codesign --verify --strict --verbose=2 "$APP"
else
    echo "▶ Firma ad-hoc (nessun certificato Developer ID trovato)..."
    codesign --force --deep --sign - "$APP"
    ADHOC=1
fi

# In CI (INSTALL=0) ci si ferma al bundle firmato, senza installare né avviare.
if [ "${INSTALL:-1}" != "1" ]; then
    echo "✓ Bundle pronto: $APP (INSTALL=0, nessuna installazione)."
    exit 0
fi

echo "▶ Installo in /Applications..."
if [ -d "$DEST" ]; then
    # Chiudo eventuale istanza in esecuzione
    pkill -x "$APP_NAME" 2>/dev/null || true
    sleep 1
    rm -rf "$DEST"
fi
cp -R "$APP" /Applications/

# Con la firma ad-hoc ogni build ha un'identità nuova: la voce in Accessibilità resta accesa ma non vale più.
# La si azzera così all'avvio macOS richiede il permesso da capo. Con Developer ID il permesso resta valido.
if [ "${ADHOC:-0}" = "1" ]; then
    echo "▶ Azzero il permesso Accessibilità (firma ad-hoc)..."
    tccutil reset Accessibility "$BUNDLE_ID" || true
fi

echo "▶ Avvio $APP_NAME..."
open "$DEST"

echo "✓ Fatto! $APP_NAME è installata in /Applications e in esecuzione (icona nella barra di stato)."
