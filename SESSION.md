# TSEditor の引き継ぎ（2026-12-29）

開発対象は macOS 版 v1.3。サンプルは [Markdown](examples/Markdown.md) と [Julia Notebook](examples/Julia.ipynb)。
使い方と実行環境は [README](README.md)、実装箇所は [CLAUDE.md](CLAUDE.md) を参照。

## Markdown の検証状況

- `make test-markdown` で SwiftUI の原文・分割・プレビューを切り替え、保存前の編集が WebKit に届くこと、保存後に原文を再読込できることを確認した。
- 日本語、表、数式とフォント、コード、ローカル画像、別の Markdown 文書へのリンク、Notebook の Markdown セルを画面を表示せずに検証した。
- 画像と Markdown 文書への相対リンクは保存先のフォルダ以下に限定する。未保存時は参照先がない。HTML は文字として表示し、外部画像は取得しない。

## Notebook の検証状況

- IJulia（`julia-1.13`）と、ローカルポートを開けない環境の Julia の両方で、Swift の文書処理から全セルを実行。保存後に再読込して結果が `55` のまま残ることを確認した。
- 実行エラーで後続セルが止まり、再試行では変数が残る。停止後の再起動で変数が消えることも確認した。
- `make test-kernel` は実際に選ばれたカーネル名を出す。通信制限下では両テストともローカル実行になるため、IJulia の確認にはローカルポートを開ける環境が要る。

## 未確認の操作

日本語変換中のセル切り替え、Vim 操作、外部リンクのブラウザ起動、画面の見た目は手動では確認していない。既存の `.jl` 用 JupyterLab のブラウザ連携は今回のテストの対象外。
