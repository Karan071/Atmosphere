#!/bin/bash
# Builds dist/Atmosphere.app. Signs ad hoc; see README for distribution.
set -euo pipefail
cd "$(dirname "$0")/.."
flags=(-c release --arch arm64 --arch x86_64)
swift build "${flags[@]}"
bin="$(swift build "${flags[@]}" --show-bin-path)"
app=dist/Atmosphere.app
version="$(cat VERSION)"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/Atmosphere" "$app/Contents/MacOS/"
cp Sources/AtmosphereCore/Resources/templates.json "$app/Contents/Resources/"
cp Assets/AppIcon.icns "$app/Contents/Resources/"
cp -R Sources/AtmosphereCore/Resources/Scenes Sources/AtmosphereCore/Resources/Sounds "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Atmosphere</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIdentifier</key><string>io.github.atmosphere-app.Atmosphere</string>
  <key>CFBundleExecutable</key><string>Atmosphere</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.lifestyle</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>UTExportedTypeDeclarations</key><array><dict>
    <key>UTTypeIdentifier</key><string>io.github.atmosphere-app.mix</string>
    <key>UTTypeDescription</key><string>Atmosphere Mix</string>
    <key>UTTypeConformsTo</key><array><string>public.json</string></array>
    <key>UTTypeTagSpecification</key><dict>
      <key>public.filename-extension</key><array><string>atmosphere</string></array>
    </dict>
  </dict></array>
  <key>CFBundleDocumentTypes</key><array><dict>
    <key>CFBundleTypeName</key><string>Atmosphere Mix</string>
    <key>CFBundleTypeRole</key><string>Editor</string>
    <key>LSHandlerRank</key><string>Owner</string>
    <key>LSItemContentTypes</key><array><string>io.github.atmosphere-app.mix</string></array>
  </dict></array>
</dict></plist>
PLIST
codesign --force --sign - "$app"
echo "Built $app"
