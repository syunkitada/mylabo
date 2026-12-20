# Cinder Architecture

Cinder は、永続ブロックボリュームの作成・管理を行い、Nova と連携してコンピュートホスト上のインスタンスへ接続するサービスです。ボリュームの管理情報は Cinder のデータベースに、ボリューム本体は選択されたストレージバックエンドに保存します。

## 論理構成

| 要素 | 役割 |
| --- | --- |
| `cinder-api` | HTTP API 要求を受け取り、入力、認証、Cinder Policy を確認して処理を開始します。 |
| `cinder-scheduler` | 要求された volume type とバックエンドの状態・能力を使って、処理を担当する `cinder-volume` を選びます。 |
| `cinder-volume` | ボリュームサービスです。volume driver を通してバックエンド上のボリュームを作成、削除、接続準備します。 |
| データベース | ボリューム、attachment、snapshot などの管理情報と状態を永続化します。ボリュームのブロックデータ本体は保存しません。 |
| メッセージキュー | Cinder サービス間の RPC 要求・応答を運びます。各サービスは共有 DB と RPC を使って処理を連携します。 |
| Volume driver / backend | Driver は Cinder の操作をストレージ固有の処理へ変換します。実際のボリュームデータは NFS、LVM、Ceph など設定された backend に置かれます。 |
| Keystone / Policy | Keystone は要求トークンを検証し、Cinder Policy は認証コンテキストに基づいて volume 操作を認可します。 |

標準的な作成処理は次のように進みます。

```mermaid
sequenceDiagram
    actor User as 利用者
    participant Client as CLI / API client
    participant API as cinder-api
    participant Keystone
    participant DB as Cinder database
    participant MQ as Message queue
    participant Scheduler as cinder-scheduler
    participant Volume as cinder-volume
    participant Driver as Volume driver
    participant Backend as Storage backend

    User->>Client: volume create
    Client->>API: POST /v3/volumes（token、volume type）
    API->>Keystone: token validation
    Keystone-->>API: authentication context
    API->>DB: create initial volume record
    API->>MQ: schedule volume creation
    API-->>Client: volume resource / initial status
    MQ->>Scheduler: RPC request
    Scheduler->>Scheduler: select backend from volume type and capabilities
    Scheduler->>MQ: send create_volume RPC to selected backend
    MQ->>Volume: create volume
    Volume->>Driver: create_volume
    Driver->>Backend: allocate volume data
    Backend-->>Driver: storage location
    Driver-->>Volume: creation result
    Volume->>DB: update volume state
```

この図は概略です。実際には、API は処理を受け付けた時点で初期状態を返し、volume service が backend 処理を完了すると状態を更新します。API の認証・認可とストレージ操作は別の責務です。`cinder-backup` はボリュームバックアップ用の独立した任意サービスで、このリポジトリの構成では起動していません。

## Nova へのボリューム接続

利用者が Nova API にインスタンスへの volume 接続を要求すると、Nova は Cinder と連携して attachment を作成し、接続情報を取得します。コンピュートノードは backend のデバイスやファイルをホスト側で利用可能にし、libvirt/QEMU を通じてインスタンスに仮想ブロックデバイスとして見せます。ゲスト OS では通常のブロックデバイスと同じようにパーティション、ファイルシステム、mount を扱えます。

## このリポジトリの 2026.2 構成

この構成では `cinder-api`、`cinder-scheduler`、`cinder-volume` をプライマリの `openstack-2026-2` コンテナ内で動かします。Cinder API は `http://openstack-allinone:8776/v3` で提供し、Keystone token authentication、Cinder 専用 MySQL database、RabbitMQ の Cinder 用 RPC transport を使います。

有効な backend は NFS ひとつです。volume type `nfs` は `volume_backend_name=Generic_NFS` に対応し、scheduler がこの type を backend に振り分けます。[`cinder.conf`](../../2026.2/opt/cinder/cinder.conf) は `NfsDriver`、NFSv4.1 over TCP、`/var/lib/cinder/mnt` の mount point、sparse volume を設定し、NFS snapshot は無効にしています。[`nfs_shares`](../../2026.2/opt/cinder/nfs_shares) は共有 `openstack-allinone:/cinder` を指定します。

NFS server もプライマリコンテナで動作します。volume file はホスト側の `2026.2/_repos/cinder-nfs-root/cinder/` に保存されます。Nova compute も同じ NFS share を mount し、`nova.conf` の NFS mount 設定を使います。既に起動中の QEMU から追加 mount を見えるようにするため、[`setup-cinder-compute.sh`](../../2026.2/opt/scripts/setup-cinder-compute.sh) は libvirt の QEMU mount namespace を無効にします。

この NFS は検証環境向けです。export はコンテナ network の client 範囲に制限されていますが、`no_root_squash` が設定されています。NFS を外部ネットワークへ公開しないでください。QEMU の mount 分離も弱まるため、信頼できる検証ネットワーク内に限定します。Cinder database とホスト上の NFS data は別々に保持されるので、バックアップや環境再作成では両者の整合性を保つ必要があります。

## 参考資料

- [Cinder System Architecture（stable/2026.2 source）](https://opendev.org/openstack/cinder/src/branch/stable/2026.2/doc/source/contributor/architecture.rst)
- [Block Storage service overview（Cinder 2026.2）](https://docs.openstack.org/cinder/2026.2/install/get-started-block-storage.html)
- [Block Storage service configuration overview（Cinder 2026.2）](https://docs.openstack.org/cinder/2026.2/configuration/block-storage/block-storage-overview.html)
- [Cinder NFS volume driver（Cinder 2026.2）](https://docs.openstack.org/cinder/2026.2/drivers.html)
- [Nova block storage architecture（Nova 2026.2）](https://docs.openstack.org/nova/2026.2/admin/architecture.html)
- [このリポジトリの Cinder 設定README](./README.md)
- [このリポジトリの Cinder 設定](../../2026.2/opt/cinder/cinder.conf)
- [Cinder NFS share list](../../2026.2/opt/cinder/nfs_shares)
- [Cinder のセットアップスクリプト](../../2026.2/opt/scripts/setup-cinder.sh)
- [コンピュートホストの NFS/QEMU 設定スクリプト](../../2026.2/opt/scripts/setup-cinder-compute.sh)
- [Nova の設定](../../2026.2/opt/nova/nova.conf)
- [2026.2 の Cinder NFS 構成と操作手順](../../2026.2/configuration.md#cinder-nfs)
