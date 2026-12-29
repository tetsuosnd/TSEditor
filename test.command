#!/bin/zsh
set -eu
cd "${0:A:h}"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
export TEXMFVAR="${TEXMFVAR:-$PWD/build/texcache}"
mkdir -p build/modules "$TEXMFVAR"
ditto Resources/Completion build/Completion
xcrun swiftc -module-cache-path build/modules Sources/Completion.swift Sources/Core.swift Sources/Notebook.swift Sources/Services.swift Sources/TeXBuild.swift Tests/main.swift -o build/tests
build/tests
