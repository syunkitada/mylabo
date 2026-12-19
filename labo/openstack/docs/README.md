# OpenStackの仕組み

このディレクトリでは、OpenStackのサービス構成やリクエスト処理など、特定の構築環境に依存しない概念を説明します。リリースごとの構築方法・設定は各リリースのディレクトリを参照してください。

## 読む順番

1. [overview.md](./overview.md) — OpenStackの役割と主要サービス
2. [architecture.md](./architecture.md) — API、サービス間通信、共有コンポーネント
3. [request-flow.md](./request-flow.md) — 仮想マシン作成時の処理の流れ
4. [hv/README.md](./hv/README.md) — HV視点で見る仮想化とOpenStackのホスト側構成

## Index

| パス | 役割 |
| --- | --- |
| [overview.md](./overview.md) | OpenStackと主要サービスの概要 |
| [architecture.md](./architecture.md) | サービス間の関係と共通基盤 |
| [request-flow.md](./request-flow.md) | Novaでサーバーを作成する際の処理概要 |
| [keystone/](./keystone/) | Keystoneの役割とこのリポジトリでの構成。詳細は[README.md](./keystone/README.md)を参照してください。 |
| [glance/](./glance/) | Glanceの役割とこのリポジトリでの構成。詳細は[README.md](./glance/README.md)を参照してください。 |
| [cinder/](./cinder/) | Cinderの役割とこのリポジトリでの構成。詳細は[README.md](./cinder/README.md)を参照してください。 |
| [nova/](./nova/) | Novaの役割とこのリポジトリでの構成。詳細は[README.md](./nova/README.md)を参照してください。 |
| [neutron/](./neutron/) | Neutronの役割とこのリポジトリでの構成。詳細は[README.md](./neutron/README.md)を参照してください。 |
| [placement/](./placement/) | Placementの役割とこのリポジトリでの構成。詳細は[README.md](./placement/README.md)を参照してください。 |
| [hv/](./hv/) | QEMU/KVM、virtio、libvirt、Neutron agentなどホスト側の仕組み。詳細は[hv/README.md](./hv/README.md)を参照してください。 |

概念や処理の説明は、OpenStackのリリースによって変わり得る箇所を明記します。設定値やコマンドを扱う場合は、対象リリースも記録してください。
