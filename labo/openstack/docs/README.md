# OpenStackの仕組み

このディレクトリでは、OpenStackのサービス構成やリクエスト処理など、特定の構築環境に依存しない概念を説明します。リリースごとの構築方法・設定は各リリースのディレクトリを参照してください。

## 読む順番

1. [overview.md](./overview.md) — OpenStackの役割と主要サービス
2. [architecture.md](./architecture.md) — API、サービス間通信、共有コンポーネント
3. [request-flow.md](./request-flow.md) — 仮想マシン作成時の処理の流れ

## Index

| パス | 役割 |
| --- | --- |
| [overview.md](./overview.md) | OpenStackと主要サービスの概要 |
| [architecture.md](./architecture.md) | サービス間の関係と共通基盤 |
| [request-flow.md](./request-flow.md) | Novaでサーバーを作成する際の処理概要 |

概念や処理の説明は、OpenStackのリリースによって変わり得る箇所を明記します。設定値やコマンドを扱う場合は、対象リリースも記録してください。
