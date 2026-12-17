#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
model="$HOME/Library/Application Support/FluidAudio/Models/parakeet-tdt-0.6b-v3"
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
name="LocalType-$version-arm64.zip"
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
cp .build/release/LocalType "$app/Contents/MacOS/"
strip -S "$app/Contents/MacOS/LocalType"
cp Info.plist "$app/Contents/"
cp THIRD_PARTY.md "$resources/Licenses/"
cp .build/checkouts/FluidAudio/LICENSE "$resources/Licenses/FluidAudio.txt"
cp -R .build/checkouts/FluidAudio/ThirdPartyLicenses "$resources/Licenses/"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
ditto -c -k --noextattr --norsrc --keepParent "$app" "$stage/$name"
mv "$stage/$name" dist/
(cd dist && shasum -a 256 "$name" > "$name.sha256")
