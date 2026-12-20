# Nova Architecture

Novaは、仮想マシンの作成、配置、状態管理、ライフサイクル操作を調整するComputeサービスです。Nova APIや制御プロセスは要求を受け付けて処理を分担し、各コンピュートホストの`nova-compute`がハイパーバイザーを操作してインスタンスを実行します。[Nova System Architecture](https://docs.openstack.org/nova/2026.2/admin/architecture.html)

## 論理構成

| 要素 | 役割 |
| --- | --- |
| Compute API (`nova-api`) | REST APIで利用者やサービスからの要求を受け取り、認証コンテキスト、Policy、API入力を確認して処理を開始します。 |
| `nova-scheduler` | Placementから資源候補を取得し、Novaのfilterやweigherを使って配置先を選び、資源割り当てを確保します。判断手順は[スケジューリング](./scheduling.md)を参照してください。 |
| `nova-conductor` | APIレベルとcell内の処理を調整し、computeへの要求を仲介します。Compute nodeがNova databaseへ直接アクセスしないよう、DBアクセスも仲介します。 |
| `nova-compute` | 各コンピュートホストでRPC要求を受け、virt driverを通じてハイパーバイザー上にVMを作成・操作します。 |
| Cells v2 / database | API databaseはクラウド全体の追跡情報とcell mappingを保持し、cell databaseはそのcellに属するインスタンスなどの主要な状態を保持します。Cell0は配置できなかったインスタンスを記録し、稼働可能なcompute hostは通常のcellに登録します。 |
| RabbitMQ / RPC | Nova API、scheduler、conductor、computeなどのプロセス間で処理要求や状態報告を運びます。 |
| Placement | `nova-compute`のResourceTrackerが登録するresource provider、inventory、traitと、Novaが作成するallocationを管理します。allocationから資源の使用量を追跡し、Schedulerへ配置候補を返します。VMを起動する機能は持ちません。 |
| Keystone / Neutron / Glance / Cinder | Keystoneは認証を、Neutronはネットワークportを、Glanceは起動イメージを提供します。Cinderは要求された場合に永続block volumeの接続を提供します。 |
| Hypervisor / virt driver | `nova-compute`がvirt driverを通じてハイパーバイザーを操作します。このリポジトリはlibvirtとQEMUを使います。 |

すべてのNova環境はCells v2を使い、規模を広げる場合は複数cellにcompute host、cell database、message queueを分割できます。標準的な小規模構成ではCell0と、実際のcompute hostを持つCell1を用います。[Cells v2](https://docs.openstack.org/nova/2026.2/admin/cells.html)

## サーバー作成における連携

```mermaid
flowchart LR
    User[利用者 / CLI] -->|認証| Keystone[Keystone]
    User -->|Compute API要求| API[Nova API]
    Keystone -->|トークン検証| API
    API --> APIDB[(API database<br/>要求・cell mapping)]
    API -->|RPC| Conductor[nova-conductor]
    Conductor --> CellDB[(Cell1 database<br/>instance state)]
    Conductor -->|配置要求| Scheduler[nova-scheduler]
    Scheduler <-->|候補照会・allocation確保| Placement[Placement]
    Scheduler -->|選択host / cell| Conductor
    Conductor -->|cell RPC| MQ[RabbitMQ]
    MQ --> Compute[nova-compute]
    Compute -->|VM操作| Driver[libvirt virt driver]
    Driver --> Hypervisor[QEMU / VM]
    API -->|port allocation| Neutron[Neutron API]
    Compute -->|VIF plug / binding| Neutron
    Compute -->|起動イメージ| Glance[Glance API / image store]
    Compute -.->|volume要求時のみ| Cinder[Cinder API / volume backend]
```

主要な役割の関係は次のとおりです。

1. 利用者はKeystoneで認証し、Compute APIのendpointへサーバー作成要求を送ります。Nova APIはトークン、Policy、要求内容を確認し、API databaseに要求の追跡情報を記録します。
2. `nova-conductor`が構築処理を調整し、`nova-scheduler`へ配置を依頼します。SchedulerはPlacementへ資源候補を照会し、Novaのfilterやweigherで候補を選んで資源allocationを確保します。詳しい判断手順は[スケジューリング](./scheduling.md)を参照してください。
3. 選ばれたcellの`nova-compute`がRPC要求を受け取り、Neutronから必要なportを準備し、Glanceからイメージを取得して、virt driverでVMを起動します。Cinder volumeを指定した場合は、NovaがCinderのattachmentと接続情報の取得を調整し、compute hostからvolumeをVMへ接続します。
4. ComputeとconductorがCell databaseなどの状態を更新し、APIは`BUILD`などの進行状態を返します。処理の完了後、利用者の状態照会には`ACTIVE`などの結果が返ります。

この図はサービス間の責務を示す概略です。ネットワークportの確保、Placementのallocation、イメージ取得、volume attachmentが実行される細かな順序は、要求内容やNovaの処理経路によって変わります。より短い代表的な処理順は[サーバー作成の流れ](../request-flow.md)を参照してください。

## このリポジトリの2026.2構成

### コントロールプレーンとCell

プライマリの`openstack-2026-2`コンテナ（hostname `openstack-allinone`）で`nova-api`、`nova-scheduler`、`nova-conductor`を起動します。Compute APIはuWSGI上の`nova.wsgi.osapi_compute:application`としてport 8774で待ち受け、Keystone catalogのendpointは`http://openstack-allinone:8774/v2.1`です。Schedulerとconductorはそれぞれ1 workerで動作します。[`nova.conf`](../../2026.2/opt/nova/nova.conf) [`uwsgi.ini`](../../2026.2/opt/nova/uwsgi.ini) [`setup-nova.sh`](../../2026.2/opt/scripts/setup-nova.sh)

Nova用MySQL databaseは`nova_api`、`nova`、`nova_cell0`です。セットアップでは`api_db sync`、Cell0のmapping、通常の`cell1`の作成、`db sync`を行います。API databaseはcloud-levelのmappingを保持し、`nova`がCell1のinstance database、`nova_cell0`が配置できなかったinstanceの記録に使われます。[`setup-nova.sh`](../../2026.2/opt/scripts/setup-nova.sh) [`setup-db.sh`](../../2026.2/opt/scripts/setup-db.sh)

NovaのRPCにはRabbitMQの`/nova` virtual hostを使います。SchedulerはKeystone認証でPlacementへ接続し、Nova APIとcompute hostはNeutron、Glanceなどのendpointを利用します。Compute APIは`http://openstack-allinone:8774/v2.1`、Neutronはport 9696、Glanceは9292、Placementは8778で提供されます。

### Compute host

プライマリコンテナはコントロールサービスに加えてprimary HVとしても動き、`nova-compute`、libvirt、QEMUを起動します。virt driverは`libvirt.LibvirtDriver`、virtualization typeは`qemu`です。Compute API、scheduler、conductor、computeの各サービスはプロセスとして分かれていますが、primary HVと制御サービスは同じコンテナに置く検証用構成です。Novaの`[libvirt]`設定にはCinder NFS volume用のmount path `/var/lib/nova/mnt`とNFSv4.1 mount optionsもあります。[`nova-compute.conf`](../../2026.2/opt/nova/nova-compute.conf) [`nova.conf`](../../2026.2/opt/nova/nova.conf) [`setup-compute.sh`](../../2026.2/opt/scripts/setup-compute.sh)

必要に応じて`make hv2`を実行すると、同じ物理ホスト上の別コンテナ`openstack-2026-2-hv2`に2台目の`nova-compute`を追加できます。HV2は`openstack-hv2`として識別され、プライマリと同じCell1、`nova` database、RabbitMQ、Placement、Neutron、Glanceを使います。HV2は別cellではなく、独立した障害ドメインでもありません。新しいcompute hostを登録した後、`cell_v2 discover_hosts`でAPI databaseのmappingに反映します。[`nova-hv2.conf`](../../2026.2/opt/nova/nova-hv2.conf) [`setup-hv2.sh`](../../2026.2/opt/scripts/setup-hv2.sh) [`setup-hv2-endpoints.sh`](../../2026.2/opt/scripts/setup-hv2-endpoints.sh)

`nova.conf`では`force_config_drive = true`を設定し、新規VMにconfig driveを付けます。一方、同じ設定に`metadata` APIが列挙されていますが、`uwsgi.ini`が起動するのはCompute APIのWSGI appだけで、別の`nova.wsgi.metadata:application`は起動していません。したがって、この構成ではNova Metadata APIが公開されている前提にせず、config driveを使います。[Using WSGI with Nova](https://docs.openstack.org/nova/2026.2/admin/wsgi.html)

この構成は一台の物理ホスト上でコントロールプレーンとHV、任意の2台目HVをコンテナに分けて動かす検証環境です。サービスを複数ノードに分離した本番向けHA構成を表すものではありません。サービス配置、インスタンス移行、ネットワーク、Cinder volumeの詳細は[2026.2構成情報](../../2026.2/configuration.md)を参照してください。

## 参考資料

- [Nova System Architecture（Nova 2026.2）](https://docs.openstack.org/nova/2026.2/admin/architecture.html)
- [Cells v2（Nova 2026.2）](https://docs.openstack.org/nova/2026.2/admin/cells.html)
- [Compute scheduling（Nova 2026.2）](https://docs.openstack.org/nova/2026.2/admin/scheduling.html)
- [Novaのスケジューリング](./scheduling.md)
- [Using WSGI with Nova（Nova 2026.2）](https://docs.openstack.org/nova/2026.2/admin/wsgi.html)
- [Novaの設定README](./README.md)
- [Placementの役割](../placement/README.md)
- [Neutronの役割](../neutron/README.md)
- [Glanceの役割](../glance/README.md)
- [Cinderの役割](../cinder/README.md)
- [Novaでサーバーを作成する流れ](../request-flow.md)
- [Nova設定ファイル一覧](../../2026.2/opt/nova/README.md)
- [2026.2構成情報](../../2026.2/configuration.md)
