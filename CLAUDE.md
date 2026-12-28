# TSEditor の開発

開発対象は `main` 直下の macOS ネイティブ版。旧 Electron 版は `electron-legacy` に保存している。
再開時は [SESSION.md](SESSION.md) と作業ツリーを確認する。環境、ビルド、インストール、テストの手順は [README.md](README.md) を参照。

| ファイル | 担当 |
| --- | --- |
| `Sources/App.swift` | ワークスペース、タブ、通常の文書と Notebook の画面 |
| `Sources/Document.swift` | 保存、組版、セルの切り替え、実行キューとプロセスの管理 |
| `Sources/Core.swift`、`Sources/Notebook.swift` | テキストの保存と外部変更検出、テンプレート、補完、nbformat 4 の読み書き |
| `Sources/Editor.swift`、`Resources/bridge.lua` | NSTextView、日本語入力、Vim 操作、PDF 表示 |
| `Sources/Services.swift` | 外部プロセスとの通信、組版、SyncTeX、Julia 単体実行 |
| `Resources/kernel.py`、`Resources/lab.py` | 前者は Notebook 専用、後者は `.jl` からの JupyterLab 連携 |

Xcode のソースとリソースは `TSEditor.xcodeproj/project.pbxproj` に明示登録している。
`test.command` は画面を含まない Swift ファイルを個別にコンパイルする。カーネルとの通信は `Tests/test_kernel.py` で別に検証する。
