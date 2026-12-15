#!/bin/zsh
set -eu
cd "${0:A:h}"
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
repo=tetsuosnd/TSEditor
if ! gh api user --jq .login >/dev/null; then
  echo "GitHub に接続できません。ネットワークと gh auth status を確認してください。"
  exit 1
fi
[[ "$(gh api user --jq .login)" == tetsuosnd ]] || { echo "GitHub アカウントが異なります。"; exit 1; }
url="https://github.com/$repo.git"
if git remote get-url origin >/dev/null 2>&1; then
  [[ "$(git remote get-url --push origin)" == "$url" ]] || { echo "origin が異なります。"; exit 1; }
else
  git remote add origin "$url"
fi
if ! gh repo view "$repo" --json name >/dev/null 2>&1; then
  gh repo create "$repo" --private --description "Personal Electron editor for LaTeX, Julia and Japanese text"
fi
[[ "$(gh repo view "$repo" --json visibility --jq .visibility)" == PRIVATE ]] || { echo "非公開リポジトリではありません。"; exit 1; }
git -c credential.helper= -c 'credential.helper=!gh auth git-credential' push -u origin main
[[ "$(gh api "repos/$repo/commits/main" --jq .sha)" == "$(git rev-parse main)" ]]
echo "Push 完了  https://github.com/$repo"
