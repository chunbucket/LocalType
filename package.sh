#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"

model="${MODEL_DIR:-$HOME/Library/Application Support/FluidAudio/Models/parakeet-tdt-0.6b-v3}"
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
NOTARY_PROFILE="${NOTARY_PROFILE:-}"

mkdir -p dist
stage=$(mktemp -d "$PWD/dist/stage.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT

app="$stage/LocalType.app"
resources="$app/Contents/Resources"
mkdir -p "$app/Contents/MacOS" "$resources/Parakeet" "$resources/Licenses"

for component in Decoder.mlmodelc Encoder.mlmodelc JointDecisionv3.mlmodelc Preprocessor.mlmodelc config.json parakeet_v3_vocab.json parakeet_vocab.json; do
  cp -R "$model/$component" "$resources/Parakeet/"
done

swift build -c release --disable-automatic-resolution -Xswiftc -file-prefix-map -Xswiftc "$PWD=LocalType"
lipo -info .build/release/LocalType | grep -q arm64 || { echo "expected an arm64 build" >&2; exit 1; }

cp .build/release/LocalType "$app/Contents/MacOS/"
strip -S "$app/Contents/MacOS/LocalType"
cp Info.plist "$app/Contents/"
cp THIRD_PARTY.md "$resources/Licenses/"
cp .build/checkouts/FluidAudio/LICENSE "$resources/Licenses/FluidAudio.txt"
cp -R .build/checkouts/FluidAudio/ThirdPartyLicenses "$resources/Licenses/"
xattr -cr "$app"

if [ "$SIGN_IDENTITY" = "-" ]; then
  codesign --force --sign - "$app"
else
  codesign --force --options runtime --timestamp --entitlements entitlements.plist --sign "$SIGN_IDENTITY" "$app"
fi
codesign --verify --strict --verbose=2 "$app"

dmg_stage="$stage/dmg"
dmg="$stage/LocalType.dmg"
mkdir -p "$dmg_stage"
cp -R "$app" "$dmg_stage/"
ln -s /Applications "$dmg_stage/Applications"
hdiutil create -quiet -volname "LocalType" -srcfolder "$dmg_stage" -ov -format UDZO "$dmg"

if [ "$SIGN_IDENTITY" != "-" ]; then
  codesign --force --timestamp --sign "$SIGN_IDENTITY" "$dmg"
fi

if [ -n "$NOTARY_PROFILE" ] && [ "$SIGN_IDENTITY" != "-" ]; then
  xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$dmg"
  spctl --assess --type open --context context:primary-signature -v "$dmg"
fi

mv "$dmg" dist/LocalType.dmg
(cd dist && shasum -a 256 LocalType.dmg > LocalType.dmg.sha256)
echo "Packaged dist/LocalType.dmg ($(du -sh dist/LocalType.dmg | cut -f1)) · LocalType $version · signed as '$SIGN_IDENTITY'"
