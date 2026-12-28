# TSEditor Native

macOS 14 以降向けの SwiftUI・AppKit・PDFKit 製エディタです。TSEditor.xcodeproj を開き、My Mac を選択して ⌘R で起動します。Apple Silicon 用のローカル署名版は build.command でも作成できます。出力先は build/Build/Products/Release/TSEditor.app です。Electron版とは別のアプリIDを使用します。

## 編集

- ⌘N で日本語論文、英語論文、Beamer、Julia、テキストを選択します。⌘O でファイル、⌘⇧O でフォルダを開き、⌘B でサイドバーを切り替えます。
- 入力時は縦線です。日本語の変換を確定して Esc でブロックカーソルに切り替えます。英数入力で Vim 操作を行い、i や a で挿入に戻ります。Vim には PATH 上の nvim が必要です。設定ファイルは読み込みません。検索は /、コマンド欄は :w、:q、:wq、:行番号 に対応します。全ての Vim 機能やマクロの再現は対象外です。
- ⌘S で保存、⌘⇧S で別名保存。UTF-8 専用です。BOM と CRLF を引き継ぎます。外部変更があると保存を中断します。

## LaTeX と Julia

- ⌘, でテンプレートごとのプリアンブルを変更します。旧版の Application Support/TSEditor/preambles.json があれば初期値として読み込みます。設定保存後はネイティブ版の UserDefaults を使います。
- 信頼できる TeX のメイン原稿を開いてください。開く時と保存時に latexmk と LuaLaTeX で組版し、隣に PDF を生成します。日本語原稿には LuaTeX-ja が必要です。⌘Return でも保存・組版します。
- Julia は ⇧Return で選択範囲または # %% セル、⌘Return で全文を実行します。必要な環境は ~/.venvs/jupyter/bin/python、JupyterLab、jupyter_client、IJulia です。環境変数 TSE_PYTHON で Python を指定できます。専用のローカルサーバーをタブごとに起動します。タブを閉じる前にブラウザ側の作業を保存してください。
- test.command で日本語保存、外部変更検出、セル抽出、プリアンブル、3種類の組版と PDF 読み込みを検証します。
