# Placement Architecture

Placementは、OpenStack環境で利用可能な資源の所在・容量と、利用者への割り当てを管理するREST APIです。Nova SchedulerはPlacementから候補を取得し、選んだホストの資源を確保します。Placement自身はホストを選択したり、インスタンスを起動したりしません。[Placement overview](https://docs.openstack.org/placement/2026.2/)

Placementが管理する各データと、候補検索・allocation更新で使われる主なAPIについては[データモデルとAPI](./data-model-api.md)を参照してください。Nova Schedulerが候補を使って配置先を決める手順は[Novaのスケジューリング](../nova/scheduling.md)にまとめています。

## 論理構成

| 要素 | 役割 |
| --- | --- |
| Placement API | リソースプロバイダー、inventory、trait、aggregate、consumer、allocationをREST APIで参照・更新します。NovaなどのサービスがこのAPIを利用します。 |
| Resource provider | 資源を提供する対象です。典型例はコンピュートホストです。NUMA nodeなどは親子関係のprovider treeで表し、共有ストレージなどは`MISC_SHARES_VIA_AGGREGATE` traitとaggregateを使うsharing providerとして表せます。 |
| Resource class / inventory | `VCPU`、`MEMORY_MB`、`DISK_GB`などのresource classが資源の種類を表します。Inventoryはproviderごとの容量、予約量、1件あたりの割当制約、allocation ratioなどを表します。独自のresource classも定義できます。 |
| Trait / aggregate | TraitはSSD対応などproviderの性質を表します。Aggregateはproviderをグループ化し、共有providerとの関連付けやallocation candidatesの絞り込みに使えます。共有providerとして使うには`MISC_SHARES_VIA_AGGREGATE` traitが必要です。 |
| Consumer / allocation | Consumerは資源を使う側で、通常はインスタンスなどです。Allocationは、どのproviderからどのresource classをどれだけ確保したかを記録し、inventoryの使用量に反映します。 |
| Placement database | Provider、inventory、trait、aggregate、consumer、allocationなどPlacementが管理する状態を保存します。Novaのinstance databaseとは別のデータベースです。 |
| Keystone middleware | API要求の認証にKeystoneを使います。Novaはservice userの認証情報を使ってPlacement APIへ接続します。 |
| Nova ResourceTracker / Scheduler | ResourceTrackerがcompute hostの資源情報をPlacementへ報告します。Schedulerは要求条件に合う候補を照会して配置先を決定し、allocationを確保します。 |

Providerは階層化でき、親providerと子providerを使って、複数の資源をまとめて持つ構成を表現できます。`MISC_SHARES_VIA_AGGREGATE` traitを持つproviderをaggregateで関連付けると、1つの要求をcompute providerと共有資源providerの組み合わせで満たす候補も作れます。Traitは「そのproviderが何を提供するか」、inventoryとallocationは「どの種類の資源がどれだけあり、どれだけ使われているか」を表します。[Provider trees](https://docs.openstack.org/placement/2026.2/user/provider-tree.html)

## Novaとの配置フロー

```mermaid
flowchart LR
    Compute[Nova Compute<br/>ResourceTracker / virt driver] -->|provider・inventory・traitを報告| API[Placement API]
    Scheduler[Nova Scheduler] -->|resource request・制約で候補照会| API
    API --> DB[(Placement database<br/>providers / inventory / allocations)]
    DB --> API
    API -->|allocation candidates| Scheduler
    Scheduler -->|選んだconsumerのallocationを確保| API
    Scheduler -->|配置先をNovaへ返す| Conductor[Nova Conductor]
    Conductor -->|build要求| Compute
```

1. Nova ComputeのResourceTrackerはvirt driverなどからホストの資源情報を取得し、provider、inventory、traitをPlacementへ報告します。Placementは報告された状態をDBで管理します。[Nova provider tree updates](https://docs.openstack.org/nova/2026.2/reference/update-provider-tree.html)
2. Nova Schedulerはインスタンス要求に必要なCPU、メモリー、ディスクなどをresource requestとしてPlacementへ送り、allocation candidatesを取得します。Traitやaggregateなどの条件も候補検索に使われます。
3. Placementは各providerの容量と既存allocationを照合し、要求を満たす候補とallocation requestを返します。Nova SchedulerはNova側の条件を評価して配置先を選びます。Novaのfilterとweigherを含む判断手順は[Novaのスケジューリング](../nova/scheduling.md)を参照してください。
4. Nova Schedulerは選んだ配置先の資源をconsumerのallocationとしてPlacementに確保します。その後、Nova ConductorがComputeへインスタンス構築を依頼し、インスタンスの作成・操作はNova Computeとvirt driverが担います。Placement APIの詳細は[データモデルとAPI](./data-model-api.md)を参照してください。
5. インスタンスの状態変化に応じてNova SchedulerやConductorがallocationを更新・解放し、Placementは後続の候補検索で使える資源量を示します。

Placementの世代番号（generation）はproviderやconsumerの更新競合を検知するための仕組みです。古い状態を前提にした書き込みを拒否できるため、複数のNova処理が同じ資源情報を同時更新する場合の整合性を守ります。詳細は[Placement API reference](https://docs.openstack.org/api-ref/placement/)を参照してください。図は新規配置の主要な関係を示し、Nova内部のRPC transportは省略しています。resize、migration、共有資源などでは、関係するproviderやallocationの扱いが追加されます。

## このリポジトリの2026.2構成

Placement APIはプライマリの`openstack-2026-2`コンテナ内でuWSGIから起動し、port 8778で待ち受けます。uWSGIは`placement.wsgi.api:application`を読み込みます。[`uwsgi.ini`](../../2026.2/opt/placement/uwsgi.ini)

[`setup-placement.sh`](../../2026.2/opt/scripts/setup-placement.sh)はPlacementをインストールし、`placement-manage db sync`でDBを同期してから`placement-api`を起動します。Keystone service catalogに`placement` service typeがまだなければserviceを登録し、`region1`のpublic、internal、admin endpointを`http://openstack-allinone:8778`に設定します。MakefileではNovaのセットアップより先にPlacementを構築します。[`Makefile`](../../2026.2/Makefile)

[`placement.conf`](../../2026.2/opt/placement/placement.conf)はKeystone認証、専用のMySQL `placement` database、Memcachedを設定しています。Placement専用のRabbitMQ transportは設定されておらず、Novaとのやり取りはPlacement APIへのHTTP要求です。Novaの通常設定はKeystoneのservice catalogを`region1`で参照し、任意のHV2設定はendpointを`http://openstack-allinone:8778`に明示しています。[`nova.conf`](../../2026.2/opt/nova/nova.conf) [`nova-hv2.conf`](../../2026.2/opt/nova/nova-hv2.conf)

PlacementはNovaとは別のAPIサービスと専用DBを持ちますが、APIはプライマリコンテナ内で動作します。Placementの停止やDB到達不能はNova Schedulerの配置処理に影響します。設定ファイルと依存パッケージの一覧は[2026.2のPlacement設定README](../../2026.2/opt/placement/README.md)、Nova側を含む全体像は[Novaのアーキテクチャ](../nova/architecture.md)を参照してください。

## 参考資料

- [Placement overview（Placement 2026.2）](https://docs.openstack.org/placement/2026.2/)
- [Provider trees（Placement 2026.2）](https://docs.openstack.org/placement/2026.2/user/provider-tree.html)
- [Nova provider tree updates（Nova 2026.2）](https://docs.openstack.org/nova/2026.2/reference/update-provider-tree.html)
- [Placement Usage（Placement 2026.2）](https://docs.openstack.org/placement/2026.2/user/)
- [Compute schedulers（Nova 2026.2）](https://docs.openstack.org/nova/2026.2/admin/scheduling.html)
- [Novaのスケジューリング](../nova/scheduling.md)
- [Placement API reference](https://docs.openstack.org/api-ref/placement/)
- [Placementの設定README](./README.md)
- [Placement設定](../../2026.2/opt/placement/placement.conf)
- [Placement uWSGI設定](../../2026.2/opt/placement/uwsgi.ini)
- [Placementセットアップスクリプト](../../2026.2/opt/scripts/setup-placement.sh)
- [Nova設定](../../2026.2/opt/nova/nova.conf)
- [2026.2構成情報](../../2026.2/configuration.md)
