#!/bin/sh
# Builds Redbad.app and installs it in /Applications.
set -eu
cd "$(dirname "$0")"

swift build -c release
app=.build/Redbad.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Redbad" "$app/Contents/MacOS/"
cp App/Info.plist "$app/Contents/"
cp App/AppIcon.icns App/redbad-config.schema.json "$app/Contents/Resources/"
# "-" means: sign without a certificate. Good enough for an app built on this Mac.
codesign --force --sign - "$app"

# A Redbad that is already running keeps working until you quit it.
rm -rf /Applications/Redbad.app
cp -R "$app" /Applications/
echo "Installed /Applications/Redbad.app. Restart Redbad to use the new version."
