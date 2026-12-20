# Placement

Placementは、コンピュートホストなどが提供する資源の在庫と、要求に対する資源の割り当てをAPIで管理するOpenStackサービスです。このページではPlacementの役割と、このリポジトリの2026.2構成をまとめます。Novaとの連携全体は[アーキテクチャ](./architecture.md)、管理対象のデータとAPIは[データモデルとAPI](./data-model-api.md)、Novaが配置先を決める手順は[Novaのスケジューリング](../nova/scheduling.md)を参照してください。

## Index

| Path | Description |
| --- | --- |
| [architecture.md](./architecture.md) | Placement API、resource provider、inventory、allocation、Novaとの連携、および2026.2構成を説明します。 |
| [data-model-api.md](./data-model-api.md) | Placementが管理するデータと、Novaなどが利用するPlacement APIを説明します。 |

## サービスの役割

Placementは、CPUやメモリーなどの資源をどのプロバイダーがどれだけ提供できるかを記録し、消費済みの量や割り当てを管理します。Nova schedulerはインスタンス要求に合う候補をPlacementへ問い合わせ、配置先を選ぶときにその情報を使います。Placement自身がVMを起動したり、ハイパーバイザーを操作したりするわけではありません。

Novaのスケジューリング判断を含む処理の概略は[Novaのスケジューリング](../nova/scheduling.md)と[サーバー作成の流れ](../request-flow.md)、サービス間の関係は[OpenStackの構成](../architecture.md)を参照してください。

## このリポジトリの2026.2構成

Placement APIはプライマリの`openstack-2026-2`コンテナ内で動作します。[`setup-placement.sh`](../../2026.2/opt/scripts/setup-placement.sh)がソースをインストールしてPlacement用DBを同期し、uWSGIでAPIを起動します。Keystoneのserviceカタログに`placement`が未登録なら、serviceとリージョン`region1`のpublic、internal、adminエンドポイント（`http://openstack-allinone:8778`）を登録します。

[`placement.conf`](../../2026.2/opt/placement/placement.conf)ではKeystoneによるAPI認証、Placement専用データベース、Memcachedを設定しています。Nova側にもPlacement接続用の認証設定があります。NovaのAPI・scheduler・conductorと同じコントロールプレーンコンテナで運用しますが、Placementは独自のAPIプロセスとデータベースを持ちます。

設定ファイルと依存パッケージの一覧は[2026.2のPlacement設定README](../../2026.2/opt/placement/README.md)を参照してください。

## 関連資料

- [OpenStackの概要](../overview.md)
- [OpenStackの構成](../architecture.md)
- [サーバー作成の流れ](../request-flow.md)
- [2026.2の構成情報](../../2026.2/configuration.md)
