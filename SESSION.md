# TSEditor の引き継ぎ（2026-12-28）

開発対象は macOS 版 v1.2。Notebook のサンプルは [examples/Julia.ipynb](examples/Julia.ipynb)。
使い方と実行環境は [README](README.md)、実装箇所は [CLAUDE.md](CLAUDE.md) を参照。

## Notebook の検証状況

- IJulia（`julia-1.13`）と、ローカルポートを開けない環境の Julia の両方で、Swift の文書処理から全セルを実行。保存後に再読込して結果が `55` のまま残ることを確認した。
- 実行エラーで後続セルが止まり、再試行では変数が残る。停止後の再起動で変数が消えることも確認した。
- `make test-kernel` は実際に選ばれたカーネル名を出す。通信制限下では両テストともローカル実行になるため、IJulia の確認にはローカルポートを開ける環境が要る。

## 未確認の操作

画面上での日本語変換中のセル切り替え、Vim 操作、Markdown と画像の表示は目視未確認。既存の `.jl` 用 JupyterLab のブラウザ連携は今回の Notebook テストの対象外。
