#!/bin/zsh
set -eu
cd "${0:A:h}"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
export CLANG_MODULE_CACHE_PATH="$PWD/build/Modules"
xcodebuild -project TSEditor.xcodeproj -scheme TSEditor -configuration Release -derivedDataPath "$PWD/build" -destination 'platform=macOS,arch=arm64' CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual build
codesign --verify --deep build/Build/Products/Release/TSEditor.app
