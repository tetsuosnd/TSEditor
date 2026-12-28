# TSEditor の開発

開発対象は `main` 直下の macOS ネイティブ版。旧 Electron 版は `electron-legacy` に保存している。
再開時は [SESSION.md](SESSION.md) と作業ツリーを確認する。環境、ビルド、インストール、テストの手順は [README.md](README.md) を参照。

| ファイル | 担当 |
| --- | --- |
| `Sources/App.swift` | ワークスペース、タブ、通常の文書と Notebook の画面 |
| `Sources/Document.swift` | 保存、組版、セルの切り替え、実行キューとプロセスの管理 |
| `Sources/Core.swift`、`Sources/Notebook.swift` | テキストの保存と外部変更検出、テンプレート、補完、nbformat 4 の読み書き |
| `Sources/Editor.swift`、`Resources/bridge.lua` | NSTextView、日本語入力、Vim 操作、PDF 表示 |
| `Sources/Markdown.swift`、`Resources/Markdown/` | 通常文書と Notebook で共有する WebKit プレビュー、相対パスの検査、数式と Markdown の描画 |
| `Sources/Services.swift` | 外部プロセスとの通信、組版、SyncTeX、Julia 単体実行 |
| `Resources/kernel.py`、`Resources/lab.py` | 前者は Notebook 専用、後者は `.jl` からの JupyterLab 連携 |

Xcode のソースとリソースは `TSEditor.xcodeproj/project.pbxproj` に明示登録している。
`test.command` は画面を含まない Swift ファイルを個別にコンパイルする。カーネルとの通信は `Tests/test_kernel.py` で別に検証する。
`make test-markdown` は `MARKDOWN_TESTS` を定義し、アプリの代わりに `Tests/MarkdownTests.swift` を起動する。

Markdown の描画に必要なファイルは Xcode のフォルダ参照で同梱する。`Resources/Markdown/vendor/` の出典は npm の `markdown-it@14.4.1` と `katex@0.16.47`。各パッケージの `dist/` の圧縮済み JS、KaTeX の CSS と WOFF2、および各 LICENSE を使用。CSS から同梱しない WOFF と TTF の参照を除いている。
