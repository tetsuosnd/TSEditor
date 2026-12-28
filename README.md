<p align="center">
  <img src="Assets/TSEditor.png" width="128" height="128" alt="TSEditor">
</p>

# TSEditor

日本語で論文を書き、数式の組版を確認しながら Julia で計算するための macOS エディタです。日本語の入力には macOS 標準のテキスト編集機能を使い、Esc で Vim の操作に切り替えられます。

**Mac ネイティブ版を使う場合は [native-macos ブランチ](https://github.com/tetsuosnd/TSEditor/tree/native-macos) を選んでください。** 既定の `main` には Electron 版が入っています。

| 版 | ソース | 主な機能 |
| --- | --- | --- |
| Native 1.1 | [native-macos / Native](https://github.com/tetsuosnd/TSEditor/tree/native-macos/Native) | SwiftUI・AppKit・PDFKit、SyncTeX、コード補完、Julia 単体実行 |
| Electron 0.4 | [main](https://github.com/tetsuosnd/TSEditor/tree/main) | ファイルツリー、タブ編集、LaTeX プレビュー、JupyterLab 連携 |

## ネイティブ版を起動する

macOS 14 以降と Xcode を使います。次のコマンドは新しく取得する場合の手順です。

```sh
git clone --branch native-macos https://github.com/tetsuosnd/TSEditor.git
cd TSEditor
open Native/TSEditor.xcodeproj
```

Xcode で実行先を **My Mac** にして ⌘R を押します。Apple Silicon でアプリをビルドする場合は、リポジトリ直下で次を実行します。

```sh
./Native/build.command
open Native/build/Build/Products/Release/TSEditor.app
```

ビルドしたアプリはローカル署名版です。以下の外部ツールは使う機能に合わせて用意してください。

| 機能 | 必要な環境 |
| --- | --- |
| Vim 操作 | Neovim（`nvim`） |
| LaTeX の組版と同期 | `latexmk`、`lualatex`、`synctex`。日本語には LuaTeX-ja、スライドには Beamer |
| Julia 単体実行 | `julia` |
| JupyterLab 連携 | Julia、IJulia カーネル、JupyterLab と `jupyter_client` が入った Python 環境 |

## まず試す

### 日本語の論文を書く

1. ⌘N で「日本語論文」を選びます。英語論文、Beamer、Julia、テキストも選べます。
2. タイトルと本文を編集し、⌘S で `main.tex` として保存します。原稿と同じフォルダに PDF が生成され、右側に表示されます。
3. 組版が終わったら原稿または PDF を ⌘クリックして、もう一方の対応箇所に移動します。対応位置は近似です。

⌘, でテンプレートごとのプリアンブルを設定できます。変更は次に作成する原稿から適用されます。

> [!NOTE]
> [日本語のサンプル原稿](examples/日本語.tex) も使えます。TeX ファイルは開いた時と保存時に自動で組版するため、信頼できるメイン原稿を開いてください。

### Julia で計算する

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
| Tab | INSERT で LaTeX コマンドや Julia の識別子を補完 |
| ⌘Return / ⌘⇧J | TeX を保存して組版 / 現在行から PDF へ移動 |

UTF-8 のテキストを扱い、BOM と CRLF を引き継ぎます。外部で変更されたファイルは上書きを中断します。Vim 操作は英数入力で行います。Neovim は個人設定を読み込まず、コマンド欄は `:w`、`:q`、`:wq`、`:行番号` に対応します。

## 開発とテスト

ネイティブ版はリポジトリ直下から `./Native/test.command` を実行します。日本語の保存、外部変更の検出、コード補完、LaTeX の組版、PDF 読み込み、SyncTeX の往復、Julia 単体実行を検証します。JupyterLab との接続は別途確認してください。

### Electron 版を使う場合

`main` ブランチで Node.js、npm、Neovim を用意し、リポジトリ直下で実行します。PDF プレビューには `pdftoppm`、アプリのビルドには Xcode Command Line Tools が必要です。

```sh
npm install
npm test
npm start
```

`npm run build:mac` で `dist/TSEditor.app` を生成できます。ネイティブ版とアプリ名が同じため、両方を使う場合は別々のフォルダに置いてください。
