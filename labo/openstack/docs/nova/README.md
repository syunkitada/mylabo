# Nova（Compute）

Novaは、仮想マシン（インスタンス）の作成、配置、状態管理など、コンピュートのライフサイクルを制御するOpenStackサービスです。このページではNovaの役割と、このリポジトリの2026.2構成で使っているプロセス、設定、他サービスとの連携をまとめます。要求処理やCells、Placement・Neutronなどとの連携は[アーキテクチャ](./architecture.md)、配置先を決める手順は[スケジューリング](./scheduling.md)を参照してください。

## Index

| Path | Description |
| --- | --- |
| [architecture.md](./architecture.md) | NovaのAPI、配置、Cell、Computeと他サービスの連携を説明します。 |
| [scheduling.md](./scheduling.md) | Placement候補の検索からNovaのfilter・weigher、allocation確保、代替hostまでの配置判断を説明します。 |

## サービスの役割

NovaはAPIへの要求を受け付け、インスタンスをどのコンピュートホストで動かすか決め、選択したホストで構築・操作する処理を調整します。代表的なプロセスは次のとおりです。

| プロセス | 役割 |
| --- | --- |
| `nova-api` | インスタンスなどを操作するCompute APIを提供します。 |
| `nova-scheduler` | 要求とホストの情報をもとに、配置先を選びます。 |
| `nova-conductor` | APIやschedulerとcompute間の処理を仲介します。 |
| `nova-compute` | 個々のコンピュートホストでインスタンスを起動・管理します。 |

Novaは配置判断に[Placement](../placement/README.md)を利用します。Schedulerが配置先を決める詳しい手順は[スケジューリング](./scheduling.md)、仮想ネットワークやポートの用意に[Neutron](../neutron/README.md)、起動イメージの参照に[Glance](../glance/README.md)を利用します。構成によっては[Cinder](../cinder/README.md)のボリュームをインスタンスへ接続します。要求から起動までの概略は[サーバー作成の流れ](../request-flow.md)を参照してください。

## このリポジトリの2026.2構成

初期構築では[Makefile](../../2026.2/Makefile)がNovaより先にKeystone、Neutron、Placementなどをセットアップします。[`setup-nova.sh`](../../2026.2/opt/scripts/setup-nova.sh)はNovaをインストールし、API用・サービス用データベースを同期してcellマッピングを作り、`nova-api`、`nova-scheduler`、`nova-conductor`を起動します。Compute APIのエンドポイントは`8774/v2.1`です。

プライマリHVでは[`setup-compute.sh`](../../2026.2/opt/scripts/setup-compute.sh)が`nova-compute`とlibvirtを構成します。必要に応じて`make hv2`を実行すると、別のコンテナ`openstack-2026-2-hv2`にも`nova-compute`を構成できます。どちらのホストもNovaのComputeサービスとしてコントロールプレーンへ登録されます。

Novaの主な設定は[`2026.2/opt/nova/`](../../2026.2/opt/nova/README.md)にあります。`nova.conf`ではKeystone認証、APIとサービスのデータベース、RabbitMQのRPC transport、PlacementとNeutronへの接続、Cinderのサービス認証を設定しています。コンピュート設定ではlibvirtのQEMUドライバーを使い、config driveを有効にしています。NFSボリューム用のマウント先とNFSv4.1のオプションも指定されています。

この構成でのサービス配置やVM移行の操作は[2026.2の構成情報](../../2026.2/configuration.md)を参照してください。

## 関連資料

- [OpenStackの概要](../overview.md)
- [OpenStackの構成](../architecture.md)
- [サーバー作成の流れ](../request-flow.md)
- [Novaのスケジューリング](./scheduling.md)
- [2026.2のNova設定一覧](../../2026.2/opt/nova/README.md)
