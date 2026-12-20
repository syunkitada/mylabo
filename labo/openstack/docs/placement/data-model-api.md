# Placement Data Model and APIs

Placement が管理するのは、資源を提供する場所、その容量、要求元ごとの割り当てです。Nova Scheduler はこの情報を使って配置候補を探し、選んだ候補の資源を allocation として記録します。このページではデータの関係と、Nova の配置処理でよく使われる API を説明します。サービスの構成と全体フローは[アーキテクチャ](./architecture.md)を参照してください。

## Placement が管理するデータ

| データ | 意味 | 例 |
| --- | --- | --- |
| Resource provider | 資源を提供する対象。コンピュートホスト、NUMA node、共有ストレージプールなどを表します。親子関係を持つ provider tree を構成できます。 | compute host、NUMA node |
| Resource class | 資源の種類。標準クラスに加え、必要に応じて `CUSTOM_` で始まるクラスを定義できます。 | `VCPU`、`MEMORY_MB`、`DISK_GB` |
| Inventory | provider が提供する resource class ごとの容量と割り当て条件です。`total`、`reserved`、`allocation_ratio`、`min_unit`、`max_unit`、`step_size` を持ちます。 | 64 VCPU、予約 0、allocation ratio 1.0 |
| Trait | provider の質的な特徴です。消費量ではなく、要求条件として使います。 | `HW_CPU_X86_AVX`、SSD を示す trait |
| Aggregate | provider をまとめるための UUID 集合です。候補検索の絞り込みや、`MISC_SHARES_VIA_AGGREGATE` trait を持つ共有 provider と compute provider の関連付けに使います。aggregate 自体に Availability Zone などの意味が固定されているわけではありません。 | compute provider と共有ストレージ provider の関連付け |
| Consumer | 資源を割り当てる対象の UUID です。インスタンスのほか、移行処理などを表す場合もあります。allocation には project と user の ID も関連付けられます。 | インスタンス UUID |
| Allocation | consumer が、どの provider から、どの resource class をいくつ確保したかを表します。既存 allocation の合計が provider の使用量として扱われます。 | インスタンス A が host X から 2 VCPU と 4096 MB を確保 |
| Generation | provider または consumer の更新世代を示す値です。更新時に読み取った値を照合し、古い状態を使った同時更新を検出します。 | `resource_provider_generation`、`consumer_generation` |

Inventory は provider が提供する容量の宣言で、allocation は consumer への割り当て記録です。Placement は inventory の容量・制約と allocation 済み量を照合して、要求を満たせるか判断します。Traits は「どのような性質か」、resource class と inventory は「何をどれだけ提供できるか」を表します。

Inventory の `total` は提供できる実量、`reserved` はそのうち割り当て対象から除く量です。`allocation_ratio` は overcommit の倍率を表し、`min_unit`、`max_unit`、`step_size` は1件の allocation に対する数量制約です。Placement はこれらと既存 allocation を使って、候補にできる容量と残量を計算します。

Placement はインスタンスのイメージ、flavor、電源状態など、Nova が管理するインスタンスの詳細を保持しません。また、allocation はハイパーバイザー上の瞬間的な実使用量を計測した値ではなく、Placement 上で資源を確保した記録です。

## 管理データの具体例

次の例は、compute host、共有ストレージ、インスタンス1台を表す架空のデータです。UUID と数量は説明用です。SQL の内部テーブル構造ではなく、Placement が保持する状態を API で見た例です。各 JSON は別々の API 応答から主要項目を抜粋し、generation などは省略しています。

`compute-01` は 32 VCPU と 128 GiB のメモリーを提供します。メモリーのうち 8 GiB は予約し、VCPU は allocation ratio 4.0 で設定しています。

```json
{
  "uuid": "11111111-1111-4111-8111-111111111111",
  "name": "compute-01",
  "parent_provider_uuid": null,
  "root_provider_uuid": "11111111-1111-4111-8111-111111111111"
}
```

`GET /resource_providers/{uuid}/inventories` で取得する inventory の例です。

```json
{
  "inventories": {
    "VCPU": {
      "total": 32,
      "reserved": 0,
      "min_unit": 1,
      "max_unit": 32,
      "step_size": 1,
      "allocation_ratio": 4.0
    },
    "MEMORY_MB": {
      "total": 131072,
      "reserved": 8192,
      "min_unit": 1,
      "max_unit": 131072,
      "step_size": 1,
      "allocation_ratio": 1.0
    }
  }
}
```

別の provider `shared-nfs-01` は共有ストレージを提供します。compute provider と共有 provider は同じ aggregate UUID に関連付けられています。共有 provider には `MISC_SHARES_VIA_AGGREGATE` trait が付きます。

```json
{
  "uuid": "22222222-2222-4222-8222-222222222222",
  "name": "shared-nfs-01",
  "parent_provider_uuid": null,
  "root_provider_uuid": "22222222-2222-4222-8222-222222222222"
}
```

```json
{
  "inventories": {
    "DISK_GB": {
      "total": 2000,
      "reserved": 0,
      "min_unit": 1,
      "max_unit": 2000,
      "step_size": 1,
      "allocation_ratio": 1.0
    }
  }
}
```

`GET /resource_providers/{uuid}/traits` の応答例:

```json
{
  "traits": ["MISC_SHARES_VIA_AGGREGATE"]
}
```

双方の `GET /resource_providers/{uuid}/aggregates` 応答には同じ aggregate が含まれます。

| Provider | Aggregate |
| --- | --- |
| `compute-01` | `aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa` |
| `shared-nfs-01` | `aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa` |

この構成でインスタンス `33333333-3333-4333-8333-333333333333` の配置を行うと、Scheduler は compute host から 2 VCPU と 4096 MB、共有ストレージから 40 GB を確保する allocation を Placement に登録します。`GET /allocations/{consumer_uuid}` で見るデータの例です。

```json
{
  "allocations": {
    "11111111-1111-4111-8111-111111111111": {
      "resources": {
        "VCPU": 2,
        "MEMORY_MB": 4096
      }
    },
    "22222222-2222-4222-8222-222222222222": {
      "resources": {
        "DISK_GB": 40
      }
    }
  },
  "project_id": "44444444-4444-4444-8444-444444444444",
  "user_id": "55555555-5555-4555-8555-555555555555",
  "consumer_type": "INSTANCE"
}
```

`consumer_type` は microversion 1.38 以降で返される項目です。より古い microversion の応答では省略されます。

この例では、allocation を provider ごとに分けて記録しています。provider の使用量はその provider にある allocation の合計から求められます。Placement はこの使用量を inventory の容量・条件と合わせ、次の候補検索で利用可能量を判断します。

## 配置処理で使う主な API

| API | 主な用途 | データへの作用 |
| --- | --- | --- |
| `GET /resource_providers`、`POST /resource_providers`、`GET /resource_providers/{uuid}`、`PUT /resource_providers/{uuid}` | provider の検索・作成・更新 | provider の UUID、名前、親子関係を管理する |
| `GET /resource_classes`、`POST /resource_classes` | resource class の参照・作成 | 標準 resource class を参照する。独自クラスは `CUSTOM_` で始まる名前で追加する |
| `GET /resource_providers/{uuid}/inventories`、`PUT /resource_providers/{uuid}/inventories` | inventory の参照・更新 | provider が提供する資源クラス、容量、割り当て条件を読む。`PUT` はその provider の inventory 一式を置き換える |
| `GET /resource_providers/{uuid}/traits`、`PUT /resource_providers/{uuid}/traits` | trait の参照・更新 | provider の特徴を読む・設定する。`PUT` は関連付ける trait の一覧を置き換える |
| `GET /resource_providers/{uuid}/aggregates`、`PUT /resource_providers/{uuid}/aggregates` | aggregate の参照・更新 | provider と aggregate の関連付けを読む・設定する |
| `GET /allocation_candidates` | 要求条件を満たす候補の検索 | resources、traits、aggregate などの条件を評価し、候補ごとの allocation request と provider summary を返す。検索だけでは資源を予約しない |
| `GET /allocations/{consumer_uuid}` | consumer の allocation の参照 | consumer が複数 provider から確保している resource class と数量を読む |
| `PUT /allocations/{consumer_uuid}` | consumer の allocation の作成・更新 | consumer の allocation 一式を設定する。既存 allocation があればリクエストの内容に置き換える |
| `DELETE /allocations/{consumer_uuid}` | consumer の allocation の削除 | consumer の確保を解放する |
| `POST /allocations` | 複数 consumer の allocation をまとめて変更 | migration などで複数 consumer の allocation を一括かつ原子的に切り替える |

## Nova プロセス別の API 利用

通常のサーバー配置では、`nova-compute` が provider の資源情報を報告し、`nova-scheduler` が候補検索と allocation の確保を担当します。移行などの管理処理では `nova-conductor` も allocation API を呼びます。

### nova-compute

`nova-compute` の ResourceTracker は起動時と定期的な資源更新時にハイパーバイザーの状態を読み、virt driver が組み立てた provider tree を Placement と同期します。概略は次の順です。

1. virt driver がホストの資源情報を取得します。標準的な compute provider では、VCPU、メモリー、ローカルディスクなどが基本になります。
2. `ComputeDriver.update_provider_tree` が root provider と必要な子 provider の構成、inventory、trait、aggregate association を更新します。NUMA node、PCI device、GPU などを別 provider で表す構成では、その階層もこの tree に含めます。
3. ResourceTracker は `allocation_ratio` や予約量などの設定を反映し、ReportClient に Placement への同期を依頼します。
4. ReportClient は Placement 上の provider tree とローカルキャッシュを照合します。provider が未登録なら `POST /resource_providers` で作成し、状態に差があれば対象の inventory、trait、aggregate association を `PUT` します。変化のない値を毎回すべて書き直すわけではありません。

nova-compute が Placement に同期する代表的なデータは次のとおりです。

| 報告するデータ | 例 | 主な情報源・補足 |
| --- | --- | --- |
| Provider の識別と階層 | `compute-01`、親 provider UUID | compute node UUID と virt driver が示す provider tree |
| Inventory | `VCPU: 32`、`MEMORY_MB: 131072` | ハイパーバイザーの容量、driver、Nova の設定。予約量と `allocation_ratio` も含む |
| Trait | `HW_CPU_X86_AVX2`、`CUSTOM_GPU_MODEL_A` | driver または provider config。資源量ではなく候補の適合条件 |
| Aggregate association | provider と aggregate UUID の関連 | driver/provider config が管理する関連。Nova host aggregate の同期は主に `nova-api` 側の別処理 |
| Custom resource class | `CUSTOM_FPGA` | custom inventory を使う前に Placement へ登録するクラス |

たとえば、次は `compute-01` の inventory 一式を Placement に報告する `PUT /resource_providers/{uuid}/inventories` の本文例です。数値は説明用です。`total` は物理容量を表し、VCPU の `allocation_ratio: 4.0` により、空き容量全体では複数 VM への割り当てを合計 128 VCPU 相当まで許容できます。この例の `max_unit: 32` は、1 consumer が一度に確保できる上限です。各フィールドの詳細は Placement API microversion に応じて確認してください。

```json
{
  "resource_provider_generation": 7,
  "inventories": {
    "VCPU": {
      "total": 32,
      "reserved": 0,
      "min_unit": 1,
      "max_unit": 32,
      "step_size": 1,
      "allocation_ratio": 4.0
    },
    "MEMORY_MB": {
      "total": 131072,
      "reserved": 8192,
      "min_unit": 1,
      "max_unit": 131072,
      "step_size": 1,
      "allocation_ratio": 1.0
    },
    "DISK_GB": {
      "total": 1000,
      "reserved": 50,
      "min_unit": 1,
      "max_unit": 1000,
      "step_size": 1,
      "allocation_ratio": 1.0
    }
  }
}
```

`resource_provider_generation` は Placement が返した provider の世代値で、報告元が観測した状態から更新されていないことを確認するために使います。競合などで拒否された場合は、最新状態を読み直して更新します。trait や aggregate association は inventory とは別の endpoint で送ります。

既存の provider tree を読むときは、`GET /resource_providers?in_tree={uuid}` などで Placement の状態を取得します。provider がない場合は `POST /resource_providers` で作成し、その後に inventory、trait などを同期します。独自 resource class を inventory に使う場合は、必要に応じて `POST /resource_classes` で `CUSTOM_` クラスを登録します。

共有 provider を使う配置では、compute 側の ReportClient が `GET /resource_providers?member_of=in:{aggregate_uuids}&required=MISC_SHARES_VIA_AGGREGATE` で関連 provider を検索し、共有 provider の状態を参照・キャッシュすることもあります。これは共有 provider の容量を compute host 自身の inventory として報告することとは異なります。

この同期は、通常の新規インスタンス用 allocation を claim する処理ではありません。既存 allocation の読み取り情報が provider tree 更新時に driver に渡され、inventory の移動など特別な reshape で調整されることはありますが、新規 VM の通常の確保は Scheduler が行います。

### nova-scheduler

Scheduler は conductor から flavor、image、サーバーグループなどを含む request spec を受け取り、必要資源・trait・aggregate の条件に変換します。Placement に `GET /allocation_candidates` を問い合わせて資源条件を満たす候補を得たあと、Nova の filter と weigher で候補を絞り、順位付けします。Placement は「資源が収まる候補」を探し、Nova Scheduler が Nova 固有のポリシーも使って配置先を決めます。

最終候補に対応する `allocation_request` を `PUT /allocations/{instance_uuid}` に渡し、選択した provider の資源を確保します。競合などで claim に失敗したら次の候補を試します。Scheduler は選択 host と同じ cell にある代替候補も conductor に返し、選択 host での build が失敗した際に conductor が代替 host を試せるようにします。

### nova-conductor

Migration など、移動処理に伴う allocation の更新を行います。

- `GET /allocations/{consumer_uuid}` で移動元 consumer の allocation を読み取ります。
- `POST /allocations` で instance consumer と migration consumer の allocation をまとめて入れ替えます。複数 consumer の変更を Placement 側で原子的に処理できます。
- 移動先を Scheduler 経由ではなく直接 claim する経路では、`PUT /allocations/{consumer_uuid}` を使うこともあります。

### nova-api

通常の配置候補検索は行いません。管理者が Nova の host aggregate に compute host を追加・削除したとき、Placement 側の provider と aggregate の関連付けを同期するために `PUT /resource_providers/{uuid}/aggregates` を使う場合があります。[Nova host aggregates](https://docs.openstack.org/nova/2026.2/admin/aggregates)

このほか、OpenStack CLI、`nova-manage`、Neutron なども管理・ネットワーク資源の登録や allocation の操作で Placement API を利用します。したがって、Placement API の利用主体は Nova のこれらのプロセスだけではありません。

## Allocation candidates から確保まで

例として、ローカルディスクから起動する flavor が `2 VCPU`、`4096 MB` のメモリー、`20 GB` のディスクを要求し、image metadata が AVX2 対応を必要としているケースを考えます。Scheduler は次の条件で Placement に候補を問い合わせます。

```http
GET /allocation_candidates?resources=VCPU:2,MEMORY_MB:4096,DISK_GB:20&required=HW_CPU_X86_AVX2
```

条件に合う provider の例を示します。`compute-03` はメモリーが不足するため Placement から候補として返りません。

| Host | Placement 上の空き資源 | AVX2 trait | 候補 |
| --- | --- | --- | --- |
| `compute-01` | 8 VCPU、12 GiB、80 GB | あり | 候補になる |
| `compute-02` | 4 VCPU、6 GiB、50 GB | あり | 候補になる |
| `compute-03` | 8 VCPU、2 GiB、80 GB | あり | 候補外（メモリー不足） |

Placement は `compute-01` と `compute-02` について、各候補の `allocation_request` と provider summary を返します。次に Scheduler が Nova 固有の条件を評価します。たとえば有効な `ServerGroupAntiAffinityFilter` があり、同じ server group の既存 VM が `compute-02` にあれば、`compute-02` を除外します。残った候補が複数なら、設定された weigher がホストの優先順位を決めます。

応答の中心は次の 2 つです。

- `allocation_requests`: 候補ごとに、後続の allocation 更新で使える provider と resource class・数量の組み合わせ。
- `provider_summaries`: 候補に関係する provider の容量・使用量など。Nova Scheduler が候補を比較する材料になります。

この例では Scheduler が `compute-01` を選んだとします。Scheduler は Placement の応答に含まれていた allocation request を使い、新しい instance consumer の allocation を `PUT /allocations/{consumer_uuid}` で claim します。次は Nova 2026.2 の ReportClient が使う microversion 1.36 に合わせた本文例です。

```json
{
  "allocations": {
    "11111111-1111-4111-8111-111111111111": {
      "resources": {
        "VCPU": 2,
        "MEMORY_MB": 4096,
        "DISK_GB": 20
      }
    }
  },
  "project_id": "44444444-4444-4444-8444-444444444444",
  "user_id": "55555555-5555-4555-8555-555555555555",
  "consumer_generation": null
}
```

Nova 2026.2 は `GET /allocation_candidates` と claim の両方に microversion 1.36 を使うため、このリクエストに `consumer_type` は含めません。Placement API microversion 1.38 以降を使う一般的なクライアントでは `consumer_type` が必須で、新しい VM の consumer には `INSTANCE` を指定します。`consumer_generation: null` は、consumer がまだ存在しないことを前提に新規 allocation を作る指定です。既存 consumer の allocation を更新する場合は、先に読んだ generation を渡します。Placement はこの書き込み時に在庫の空きも確認するため、候補検索と確保の間に別の要求が資源を使って空きがなくなった場合は、`409 Conflict` を返します。候補検索の応答だけでは予約は成立しません。

claim 成功後、Scheduler は選択 host と代替 host を conductor に返します。conductor は `nova-compute` に VM build を依頼します。build が失敗した場合は選択先の allocation を解放し、返された代替 host の claim と build を順に試します。

allocation が作成・更新されると、その数量は provider の使用量に反映され、後続の候補検索で考慮されます。インスタンス削除や移動などで確保が不要になったときは、Nova が allocation を更新または削除します。Migration のように旧・新 consumer の割り当てを一緒に切り替える処理では、複数 consumer を扱う `POST /allocations` が利用できます。

## 同時更新と API microversion

Provider の inventory や trait などの更新では `resource_provider_generation`、consumer の allocation 更新では `consumer_generation` が同時更新の検出に使われます。別の要求が先に状態を変更していた場合、Placement は競合として更新を拒否することがあります。クライアントは最新状態を読み直して処理を組み立て直します。

Placement API は `OpenStack-API-Version: placement X.Y` ヘッダーで microversion を指定します。使用可能なバージョンによって要求・応答の項目や条件指定の機能が変わるため、実際の API 呼び出しを調べる際は、対象環境のバージョンと[Placement API reference](https://docs.openstack.org/api-ref/placement/)を確認してください。

## 参考資料

- [Placement overview（Placement 2026.2）](https://docs.openstack.org/placement/2026.2/)
- [Placement API reference](https://docs.openstack.org/api-ref/placement/)
- [Provider trees（Placement 2026.2）](https://docs.openstack.org/placement/2026.2/user/provider-tree.html)
- [Nova provider tree updates（Nova 2026.2）](https://docs.openstack.org/nova/2026.2/reference/update-provider-tree.html)
- [Scheduling（Nova 2026.2）](https://docs.openstack.org/nova/2026.2/reference/scheduling.html)
- [Compute scheduler と filters / weighers（Nova 2026.2）](https://docs.openstack.org/nova/2026.2/admin/scheduling.html)
- [ResourceTracker（stable/2026.2）](https://github.com/openstack/nova/blob/stable/2026.2/nova/compute/resource_tracker.py)
- [Nova Placement report client（stable/2026.2）](https://github.com/openstack/nova/blob/stable/2026.2/nova/scheduler/client/report.py)
- [Nova host aggregates（Nova 2026.2）](https://docs.openstack.org/nova/2026.2/admin/aggregates)
- [Nova migration task（stable/2026.2）](https://github.com/openstack/nova/blob/stable/2026.2/nova/conductor/tasks/migrate.py)
