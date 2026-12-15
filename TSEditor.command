#!/bin/zsh
cd "${0:A:h}"
export PATH="$HOME/bin:/opt/homebrew/bin:/Library/TeX/texbin:$PATH"
bin=.runtime/Electron.app/Contents/MacOS/Electron
if [[ ! -x "$bin" ]]; then
  bin=node_modules/.bin/electron
  [[ -x "$bin" ]] || npm install || exit 1
fi
exec "$bin" .
