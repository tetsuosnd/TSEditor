#!/bin/zsh
set -eu
cd "${0:A:h}"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
export TEXMFVAR="${TEXMFVAR:-$PWD/build/texcache}"
mkdir -p build/modules "$TEXMFVAR"
xcrun swiftc -module-cache-path build/modules Sources/Core.swift Sources/Notebook.swift Sources/Services.swift Tests/main.swift -o build/tests
build/tests
