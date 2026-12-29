<p align="center">
  <img src="Assets/TSEditor.png" width="128" height="128" alt="TSEditor">
</p>

# TSEditor

LaTeX の論文や Markdown の研究メモを書き、プレビューを確認しながら Julia で計算できる macOS エディタです。日本語の入力には macOS 標準のテキスト編集機能を使い、Esc で Vim の操作に切り替えられます。

**macOS 14 以降 · SwiftUI / AppKit / PDFKit / WebKit · v1.5**

`main` は Mac ネイティブ版です。以前の [Electron 版（0.4）](https://github.com/tetsuosnd/TSEditor/tree/electron-legacy) は別ブランチに保存しています。

## ネイティブ版を起動する

macOS 14 以降と Xcode を使います。次のコマンドは新しく取得する場合の手順です。既に作業中のコピーがある場合は、未保存の変更を保護するため別のディレクトリで実行してください。

```sh
git clone https://github.com/tetsuosnd/TSEditor.git
cd TSEditor
make install
open ~/Applications/TSEditor.app
```

Apple Silicon では `make install` で Release ビルドと署名確認を行い、`~/Applications` にインストールします。sudo は不要です。更新時はアプリを終了し、`git pull --ff-only` の後に再度 `make install` を実行してください。別の場所を指定する場合は `make install INSTALL_DIR="/絶対パス"` を使います。

ビルドのみなら `make build`、テストは `make test` です。Xcode では `TSEditor.xcodeproj` を開き、実行先を **My Mac** にして ⌘R で起動します。

ビルドしたアプリはローカル署名版です。以下の外部ツールは使う機能に合わせて用意してください。

| 機能 | 必要な環境 |
| --- | --- |
| Vim 操作 | Neovim（`nvim`） |
| LaTeX の組版と同期 | `latexmk`、`lualatex`、`synctex`。日本語には LuaTeX-ja、スライドには Beamer |
| Makefile での組版 | `make` と対象の Makefile が使用するツール |
| Julia 単体実行 | `julia` |
| Julia Notebook のセル実行 | Julia、登録済みの IJulia カーネル、`jupyter_client` が入った Python 環境 |
| JupyterLab 連携 | Julia、IJulia カーネル、JupyterLab と `jupyter_client` が入った Python 環境 |

## まず試す

### LaTeX と Julia を補完する

INSERT で入力すると候補が表示されます。↑↓ で選び、Tab またはクリックで確定します。Esc で候補を閉じ、⌃⌥Space で再表示できます。⌘, の「設定」で自動表示をオフにしても、Tab と ⌃⌥Space は使えます。日本語の変換中は候補を出しません。

| 入力例 | 選んだ候補と結果 |
| --- | --- |
| `\fra` | `\frac` で `\frac{}{}` を挿入し、分子へ移動 |
| `\begin{alig` | `align` で開始と終了を挿入し、間の行へ移動 |
| `\ref{`、`\eqref{` | 原稿内の `\label` から選択 |
| `\cite{` | 原稿の `\bibitem` と参照先の BibTeX ファイルから選択 |
| Julia の `\alpha`、`\_1`、`\^2` | `α`、`₁`、`²` に変換 |
| Julia の `funct`、`for` | 関数定義やループを `end` まで挿入 |

補完はオフラインで動作します。LaTeX は原稿で使った自作マクロも候補にします。保存済み原稿の `\bibliography` と `\addbibresource` から、同じフォルダ以下の UTF-8 の `.bib` を最大 20 件、各 8 MiB まで読みます。

Julia は同梱辞書に加えて文書内の名前も候補にします。Julia Notebook では他のコードセルの名前も対象です。実行中のカーネルやパッケージの型情報は参照しません。

### ChatGPT・Claude に相談する

1. 校正・翻訳・解説・修正を頼む箇所を選び、**⌘⇧A** または「実行」→「AI に相談…」を開きます。自由な質問とコード生成は選択なしでも使えます。
2. 送信先と依頼を選びます。追加の指示を書き、「送信内容」を確認して「送信」を押します。選択がないときは原稿の本文を含めません。
3. 回答を確認し、必要なら直接編集します。INSERT では「選択範囲を置換」か「挿入」を押すと反映されます。原稿や対象セルが変わったときは上書きを止めます。

TSEditor は「送信」を押したときだけ、表示した依頼文を CLI の標準入力に渡します。CLI は空の一時フォルダで起動し、各依頼は独立しています。デスクトップアプリの会話履歴は同期しません。送信後のデータには各サービスの利用条件が適用されます。「停止」はローカルの処理を止めます。送信済みの内容は取り消せません。

ターミナルで使いたいサービスにログインしてください。TSEditor への API キーの登録は不要です。CLI が使えない場合も「依頼文をコピー」で別のアプリに渡し、回答欄へ貼り付けられます。

| 送信先 | ログイン | 連携方式 |
| --- | --- | --- |
| ChatGPT | `codex login` で [ChatGPT の認証](https://learn.chatgpt.com/docs/auth) を選択 | [Codex CLI](https://learn.chatgpt.com/docs/non-interactive-mode) の `codex exec` |
| Claude | `claude auth login` | [Claude Code](https://code.claude.com/docs/en/headless) の `claude --print` |

### Markdown を書く・読む

⌘N で「Markdown」を選ぶか、⌘O で [サンプルの計算メモ](examples/Markdown.md) を開きます。`.md` と `.markdown` に対応しています。

1. 上部の「原文」「分割」「プレビュー」で表示を切り替えます。最初は左に原文、右にプレビューが並び、保存前の編集も反映されます。
2. INSERT モードで文字を選択し、「書式」から太字、斜体、コード、リンク、数式を付けられます。見出し、箇条書き、引用は行単位で適用します。
3. 数式は文中なら `$...$` または `\(...\)`、独立した行なら `$$...$$` または `\[...\]` で囲みます。Julia Notebook の Markdown セルでも同じ記法を使えます。

描画には同梱の markdown-it と KaTeX を使い、オフラインで動作します。数式は KaTeX の対応範囲で表示します。TeX 原稿のプリアンブルは適用されません。

保存した文書と同じフォルダかその下にある画像は、`![説明](figures/plot.png)` のように相対パスで指定できます。1 枚 24 MiB 以下の PNG、JPEG、GIF、WebP、AVIF に対応します。相対リンク先の Markdown 文書も同じ範囲で開けます。

外部画像は自動取得せず、HTTP・HTTPS リンクはクリックするとブラウザで開きます。原稿内の HTML は文字として表示し、スクリプトは実行しません。

### 日本語の論文を書く

1. ⌘N で「日本語論文」を選びます。英語論文、Beamer、Julia、Julia Notebook、Markdown、テキストも選べます。
2. タイトルと本文を編集し、⌘S で `main.tex` として保存します。Makefile がない場合は原稿と同じフォルダに PDF が生成され、右側に表示されます。
3. 組版が終わったら原稿または PDF を ⌘クリックして、もう一方の対応箇所に移動します。対応位置は近似です。

⌘, でテンプレートごとのプリアンブルを設定できます。変更は次に作成する原稿から適用されます。

> [!NOTE]
> [日本語のサンプル原稿](examples/日本語.tex) も使えます。同じフォルダに Makefile がない場合は、開いた時と保存時に `latexmk` で自動組版するため、信頼できるメイン原稿を開いてください。

### Makefile で組版する

1. `.tex` と同じフォルダに `Makefile` があると「Makefile で組版」が表示されます。開いた直後は保存しても実行しません。Makefile は任意のコマンドを実行できるため、内容を確認してから組版してください。サイドバーのファイル一覧からも開けます。
2. **⌘Return** または「Makefile で組版」で保存し、原稿のフォルダで `make -f Makefile` を実行します。既定のターゲットで `main.tex` から `main.pdf` ができる場合は設定不要です。
3. 以後はそのタブを保存すると再実行します。自動組版の許可はタブを閉じたり、別のファイル名で保存したりすると解除されます。Makefile 本体の内容やリンク先、組版設定を変更した場合も ⌘Return で再開してください。

別のターゲットを使う場合や PDF の保存先が違う場合は、「Makefile で組版」の隣のスライダーアイコンから「組版設定」を開きます。たとえば `make camera` で `build/report.pdf` ができる場合は次のように指定し、「適用して組版」を押します。

| 設定 | 入力例 | 空欄の場合 |
| --- | --- | --- |
| ターゲット | `camera` | Makefile の既定ターゲット |
| 出力 PDF | `build/report.pdf` | 原稿と同じフォルダの同名 PDF |

設定はタブ単位です。出力 PDF はプレビューで読むファイルを指定します。PDF の生成先自体は Makefile で設定してください。SyncTeX を使うときは、組版コマンドに `-synctex=1` を付け、対応する同期ファイルを PDF と一緒に残してください。組版に失敗した場合は出力欄にログの末尾が表示されます。

### Julia Notebook を編集する

⌘N で「Julia Notebook」を選ぶか、⌘O またはファイル一覧から既存の `.ipynb`（nbformat 4）を開きます。左の一覧からセルを選び、右側で編集します。「追加」でコードと Markdown のセルを挿入でき、矢印で順序を変更できます。⌘S で出力も保存します。開いただけでコードは実行されません。

実行に使う Python の既定パスは `~/.venvs/jupyter/bin/python` です。環境変数 `TSE_PYTHON` で変更できます。JupyterLab サーバーは不要です。信頼できるコードだけを実行してください。

1. [サンプルの Julia.ipynb](examples/Julia.ipynb) を開きます。
2. 2 番目のセル、続いて 3 番目のセルで ⇧Return を押すと、同じカーネルで計算して 55 を表示します。
3. ⌘Return で全コードセルを上から実行します。エラーで中断します。「停止」でカーネルを終了すると変数も消えます。

出力欄はテキスト、エラー、PNG・JPEG に対応します。HTML や JavaScript は実行しません。Julia 以外のカーネルを指定したファイルは編集・保存のみ対応します。

> **ローカル通信が制限されている場合**
>
> `127.0.0.1` での待ち受けが権限エラーになると、専用の Julia プロセスに自動で切り替わり、画面に「Julia ローカル」と表示されます。セル間の変数共有、テキスト、最終結果の PNG 表示に対応します。IJulia 固有の機能や対話入力は利用できません。通常の IJulia 実行に戻すには、ローカル通信が可能な環境で「停止」を押してからセルを再実行します。

### Julia スクリプト（`.jl`）で計算する

[demo.jl](examples/demo.jl) を開き、用途に合わせて実行方法を選びます。

| 操作 | 実行範囲 | 変数の扱い |
| --- | --- | --- |
| ⌘⌥Return | 選択範囲、未選択なら全文 | 毎回新しい Julia を起動 |
| ⇧Return | 選択範囲、未選択なら現在の `# %%` セル | 同じタブの Jupyter カーネルで保持 |
| ⌘Return | 全文 | 同じタブの Jupyter カーネルで保持 |

単体実行で全文を実行すると、最後の式の値は `55` です。JupyterLab では上から順にセルを実行すると、最初のセルで `3.0`、次のセルで `55` が返ります。

JupyterLab 用 Python の既定パスは `~/.venvs/jupyter/bin/python` です。別の環境を使う場合は、起動時に環境変数 `TSE_PYTHON` を指定します。カーネルの登録は `jupyter kernelspec list` で確認できます。

初回実行時にタブ専用のローカルサーバーを起動し、ブラウザで JupyterLab を開きます。結果はエディタにも表示されます。タブを閉じるとサーバーとカーネルが終了するため、ブラウザ側の作業は先に保存してください。

## 編集操作

| キー | 操作 |
| --- | --- |
| ⌘O / ⌘⇧O | ファイル / フォルダを開く |
| ⌘B / ⌘W | サイドバーを切り替える / タブを閉じる |
| ⌘S / ⌘⇧S | 保存 / 別名で保存 |
| Esc | 日本語の変換確定後、NORMAL に移りブロックカーソルを表示 |
| i / a | INSERT に戻り縦線カーソルを表示 |
| ⌃⌥Space / ↑↓ / Tab | 補完候補を表示 / 選択 / 確定 |
| ⌘⇧A | AI に相談 |
| ⌘Return / ⌘⇧J | TeX を保存して組版 / 現在行から PDF へ移動 |

UTF-8 のテキストを扱い、BOM と CRLF を引き継ぎます。外部で変更されたファイルは上書きを中断します。Vim 操作は英数入力で行います。Neovim は個人設定を読み込まず、コマンド欄は `:w`、`:q`、`:wq`、`:行番号` に対応します。

## ソース構成

| 場所 | 内容 |
| --- | --- |
| [Sources](Sources) | SwiftUI の画面、NSTextView の編集処理、PDFKit と外部ツールの連携 |
| [Resources](Resources) | 原稿テンプレート、補完辞書、Markdown プレビュー、Neovim、Notebook、JupyterLab の連携スクリプト |
| [Assets](Assets) | macOS アプリアイコンと README 用画像 |
| [Tests](Tests) | 保存・組版・実行のテスト |

## 開発とテスト

リポジトリ直下で実行します。

- `make test` で日本語の保存、外部変更の検出、補完、組版、PDF 読み込み、SyncTeX の往復、Julia 単体実行、Notebook の編集と再読込を検証します。
- `make test-tex` は一時フォルダで Makefile の初回実行、保存時の再組版、別ターゲット・別出力先、SyncTeX、エラー表示、通常の `latexmk` への切り替えを検証します。
- `make test-assist` で補完のキー操作、変換中の抑止、AI の送信範囲と反映先、模擬 CLI での送受信・停止・タイムアウトを検証します。外部サービスへの送信はありません。
- `make test-markdown` で、画面を開かずに WebKit の描画、3 種類の表示、リアルタイム更新、書式、保存と再読込、Notebook のプレビューを検証します。
- `make test-kernel` で Notebook のセル間の変数共有、日本語出力、エラー後の再実行、PNG の内容を検証します。通常の起動と、ローカル通信の拒否を模擬した起動を試します。実際に使用したカーネル名が表示されます。ブラウザを使う JupyterLab 連携は別途確認してください。
