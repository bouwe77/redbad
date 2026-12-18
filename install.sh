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

# The version comes from the latest git tag, such as v0.3.0. Between tags it also names the
# commit, such as 0.3.0-2-g1a2b3c4, and "-dirty" means there were uncommitted changes.
version=$(git describe --tags --dirty 2>/dev/null || echo "0.0.0-$(git describe --always --dirty)")
version=${version#v}
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $version" -c "Set :CFBundleVersion $version" "$app/Contents/Info.plist"
# "-" means: sign without a certificate. Good enough for an app built on this Mac.
codesign --force --sign - "$app"

# A Redbad that is already running keeps working until you quit it.
rm -rf /Applications/Redbad.app
cp -R "$app" /Applications/
echo "Installed Redbad $version in /Applications. Restart Redbad to use the new version."
