# TSEditor の開発

開発対象は `main` 直下の macOS ネイティブ版。旧 Electron 版は `electron-legacy` に保存している。
再開時は [SESSION.md](SESSION.md) と作業ツリーを確認する。環境、ビルド、インストール、テストの手順は [README.md](README.md) を参照。

| ファイル | 担当 |
| --- | --- |
| `Sources/App.swift` | ワークスペース、タブ、通常の文書と Notebook の画面 |
| `Sources/Document.swift` | 保存、組版、セルの切り替え、実行キューとプロセスの管理 |
| `Sources/Core.swift`、`Sources/Notebook.swift` | テキストの保存と外部変更検出、テンプレート、nbformat 4 の読み書き |
| `Sources/Completion.swift`、`Sources/CompletionUI.swift` | LaTeX と Julia の候補生成、カーソル位置に合わせたパネルとキー処理 |
| `Sources/Assistant.swift` | AI パネル、選択範囲の保持、Codex CLI と Claude Code の単発呼び出し |
| `Sources/Editor.swift`、`Resources/bridge.lua` | NSTextView、日本語入力、Vim 操作、PDF 表示 |
| `Sources/Markdown.swift`、`Resources/Markdown/` | 通常文書と Notebook で共有する WebKit プレビュー、相対パスの検査、数式と Markdown の描画 |
| `Sources/TeXBuild.swift` | 組版要求ごとの Makefile の確認、make と latexmk の実行、出力 PDF の読み込み |
| `Sources/TeXProject.swift` | メイン原稿の検出、参照先の探索、目次・BibTeX・組版ログの解析 |
| `Sources/TeXNavigator.swift` | 原稿・文献パネル、ファイル間の移動、引用の挿入、エラーから AI への受け渡し |
| `Sources/PDFPane.swift` | PDFKit のしおり・検索・ズーム・表示位置の保持 |
| `Sources/Services.swift` | 外部プロセスとの通信、SyncTeX、Julia 単体実行 |
| `Resources/kernel.py`、`Resources/lab.py` | 前者は Notebook 専用、後者は `.jl` からの JupyterLab 連携 |

Xcode のソースとリソースは `TSEditor.xcodeproj/project.pbxproj` に明示登録している。
`test.command` は画面を含まない Swift ファイルを個別にコンパイルする。カーネルとの通信は `Tests/test_kernel.py` で別に検証する。
`make test-tex` は `TEX_TESTS` を定義して `Tests/TeXTests.swift` と `Tests/ProjectTests.swift` から一時フォルダ内で実際に組版する。Makefile の自動実行許可は Document ごとにメモリ上だけで保持し、保存操作と明示的な組版を区別する。

組版の作業ディレクトリはメイン原稿のフォルダ。SyncTeX の入力には編集中のファイル、出力には組版設定の PDF を渡す。組版ログや SyncTeX が示したパスを直接開かず、正規化した参照先に含まれる場合だけ移動する。AI のログ連携は送信前のプレビューを必ず通し、原因の説明は原稿への置換対象から除外する。
`make test-markdown` は `MARKDOWN_TESTS` を定義し、アプリの代わりに `Tests/MarkdownTests.swift` を起動する。
`make test-assist` は `ASSIST_TESTS` を定義し、`Tests/AssistTests.swift` で AppKit の編集と模擬 CLI を検証する。通常テストでは外部 AI に送信しない。明示的に接続確認を行う場合のみ、実行ファイルに `--live-codex` を付けると固定文を送る。

補完辞書は Julia 1.13.2 から生成した。`Resources/Completion/julia.tsv` は `REPL.REPLCompletions.latex_symbols` のキーと値の組、`base.txt` は `names(Base)` から抽出した識別子。配布時には [Julia の MIT ライセンス](Resources/Completion/Julia-LICENSE.txt) も同梱する。

Markdown の描画に必要なファイルは Xcode のフォルダ参照で同梱する。`Resources/Markdown/vendor/` の出典は npm の `markdown-it@14.4.1` と `katex@0.16.47`。各パッケージの `dist/` の圧縮済み JS、KaTeX の CSS と WOFF2、および各 LICENSE を使用。CSS から同梱しない WOFF と TTF の参照を除いている。
