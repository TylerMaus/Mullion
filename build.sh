#!/bin/bash
# Build a local Finder-launchable app, or a universal installer with --dmg.
set -euo pipefail
cd "$(dirname "$0")"
export TMPDIR="$PWD/.build/tmp"
mkdir -p "$TMPDIR" .build/Mullion.iconset
make_dmg=false
if [[ "${1:-}" == --dmg ]]; then
    make_dmg=true
    shift
fi

identity="${MULLION_SIGN_IDENTITY:--}"
sign_options=(--force --sign "$identity")
if [[ "$identity" != "-" ]]; then
    sign_options+=(--timestamp)
elif [[ -n "${MULLION_NOTARY_PROFILE:-}" ]]; then
    echo "Notarization requires a Developer ID Application identity." >&2
    exit 1
fi

build_binary() {
    local product="$1" output="$2" arch bin
    shift 2
    local -a slices=()
    if "$make_dmg"; then
        for arch in arm64 x86_64; do
            ./Scripts/swift.sh build -c release --arch "$arch" --product "$product" "$@"
            bin="$(./Scripts/swift.sh build -c release --arch "$arch" --show-bin-path "$@")"
            slices+=("$bin/$product")
        done
        xcrun lipo -create "${slices[@]}" -output "$output"
        xcrun lipo "$output" -verify_arch arm64 x86_64
        chmod 755 "$output"
    else
        ./Scripts/swift.sh build -c release --product "$product" "$@"
        bin="$(./Scripts/swift.sh build -c release --show-bin-path "$@")"
        install -m 755 "$bin/$product" "$output"
    fi
}

app="$PWD/Mullion.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
build_binary Mullion "$app/Contents/MacOS/Mullion" "$@"
cp Resources/Info.plist "$app/Contents/"
cp LICENSE "$app/Contents/Resources/LICENSE.txt"
swiftc -module-cache-path "$PWD/.build/module-cache" Sources/Mullion/BrandArtwork.swift Scripts/Icon.swift -o .build/render-icon
.build/render-icon "$PWD/.build/Mullion.iconset"
iconutil -c icns .build/Mullion.iconset -o "$app/Contents/Resources/Mullion.icns"
codesign "${sign_options[@]}" --options runtime "$app"
codesign --verify --strict --all-architectures "$app"
echo "Built $app"
if ! "$make_dmg"; then exit 0; fi

# Start with an empty directory so only the installer and quick guide are distributed.
stage="$(mktemp -d "$PWD/.build/dmg.XXXXXX")"
installer="$stage/Install Mullion.app"
mkdir -p "$installer/Contents/"{MacOS,Resources,Helpers}
build_binary MullionInstaller "$installer/Contents/MacOS/MullionInstaller" "$@"
cp Resources/Installer.plist "$installer/Contents/Info.plist"
for field in CFBundleShortVersionString CFBundleVersion; do
    version="$(plutil -extract "$field" raw "$app/Contents/Info.plist")"
    plutil -replace "$field" -string "$version" "$installer/Contents/Info.plist"
done
cp "$app/Contents/Resources/"{LICENSE.txt,Mullion.icns} "$installer/Contents/Resources/"
ditto "$app" "$installer/Contents/Helpers/Mullion.app"
cp Resources/StartHere.txt "$stage/Start Here.txt"
codesign "${sign_options[@]}" --options runtime "$installer"
codesign --verify --deep --strict --all-architectures "$installer"
hdiutil create -ov -fs HFS+ -format UDZO -volname "Install Mullion" -srcfolder "$stage" "$PWD/Mullion.dmg"
if [[ "$identity" != "-" ]]; then
    codesign "${sign_options[@]}" "$PWD/Mullion.dmg"
fi
if [[ -n "${MULLION_NOTARY_PROFILE:-}" ]]; then
    xcrun notarytool submit Mullion.dmg --keychain-profile "$MULLION_NOTARY_PROFILE" --wait
    xcrun stapler staple Mullion.dmg
    xcrun stapler validate Mullion.dmg
fi
hdiutil verify Mullion.dmg
shasum -a 256 Mullion.dmg > Mullion.dmg.sha256
echo "Built $PWD/Mullion.dmg for Apple silicon and Intel"
