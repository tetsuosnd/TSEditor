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

## 1.1 の追加操作

- 論理行の番号を左に表示します。折り返し部分には番号を付けません。
- LaTeX と Julia の INSERT でコマンドや識別子の先頭を入力して Tab で候補を表示します。標準候補と編集中のファイルの語を使います。候補がなければ通常の Tab です。
- 原稿を保存して組版を終えてから、原稿または PDF を ⌘クリックすると対応位置に移動します。⌘⇧J でも現在行から PDF に移動できます。SyncTeX の対応は近似です。別のソースファイルに対応する場合はファイル名と行番号を表示します。
- Julia の「単体実行」（⌘⌥Return）は選択範囲または全文を新しい Julia で実行します。保存前でも使用可能です。変数の引き継ぎや JupyterLab との共有はありません。「停止」で実行中のプロセスに終了を要求できます。JupyterLab を使う場合は従来どおり ⇧Return でセル、⌘Return で全文を実行します。
