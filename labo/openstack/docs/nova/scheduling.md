# Nova Scheduling

Nova Schedulerは、サーバー要求を満たせるcompute hostを探し、配置先を決めます。候補検索にはPlacementを使い、Placementが返す候補にNova固有のfilterとweigherを適用します。このページでは主にNova 2026.2の配置判断を説明します。Placementが管理するresource provider、inventory、trait、allocationとAPIの詳細は[PlacementのデータモデルとAPI](../placement/data-model-api.md)を参照してください。

## 配置判断の流れ

```mermaid
flowchart TD
    Request[Conductorからrequest specを受け取る] --> Requirements[要求資源・trait・配置条件を組み立てる]
    Requirements --> Prefilter[Novaのprefilterで条件を整理する]
    Prefilter --> Query[Placementへ候補を問い合わせる]
    Query --> Candidates[allocation candidatesを受け取る]
    Candidates --> Filter[Novaのfilterで候補を絞る]
    Filter --> Weigh[Novaのweigherで候補を順位付けする]
    Weigh --> Claim[選んだ候補のallocationをPlacementに確保する]
    Claim -->|成功| Return[選択hostと代替hostをConductorへ返す]
    Claim -->|競合・確保失敗| Next[次の候補を試す]
    Next --> Claim
    Return --> Build[Conductorが選択hostでbuildを依頼]
    Build -->|失敗| Alternate[代替hostで再試行]
```

1. `nova-conductor`はflavor、image、server groupなどの要求情報を含むrequest specをSchedulerへ渡します。Schedulerは必要資源、trait、Availability Zoneなどの条件を整理します。
2. SchedulerはPlacementへ問い合わせる前にrequest filterやprefilterで要求条件を整理します。Availability Zoneやimage type supportのようにPlacementで評価できる条件は、Placementの候補検索へ反映できます。
3. SchedulerはPlacementの`GET /allocation_candidates`を使い、要求を満たすresource providerの組み合わせを問い合わせます。Placementはinventoryと既存allocationを照合し、候補ごとの`allocation_request`と`provider_summaries`を返します。候補を返すだけでは資源は確保されません。
4. SchedulerはPlacementの候補をNovaのfilterで評価します。filterは候補を採用するか除外するかを決めます。利用可能なfilterや設定は`[filter_scheduler]`の`available_filters`と`enabled_filters`で決まります。
5. filterを通過した候補をweigherで順位付けします。weigherは空きRAMやCPUなどのホスト状態をもとに優先順位を付け、倍率設定で分散または集約の傾向を調整できます。
6. Schedulerは順位の高い候補に対応する`allocation_request`をPlacementへ送り、インスタンスの資源をallocationとして確保します。候補取得後に別の要求が資源を使うなどして確保に失敗した場合、次の候補を試します。複数インスタンスを一度に作成する場合は、先に選んだhostの資源を一時的に消費した状態として次の選択を行います。
7. 配置先を確保できると、Schedulerは選択hostと同じcellにある代替hostもConductorへ返します。代替数は`[scheduler] max_attempts`をもとに決まります。選択hostでbuildが失敗した場合、Conductorは代替hostのallocationを改めて確保してからbuildを再試行します。

filterで候補を絞り、weigherで順位を付ける考え方はNova Filter Schedulerの仕組みです。Placementは要求資源に合う候補を探し、Nova Schedulerはserver groupやhost aggregateなどの配置条件を組み合わせて最終判断します。filterやweigherの一覧と個別設定は[Nova Compute schedulers（2026.2）](https://docs.openstack.org/nova/2026.2/admin/scheduling.html)を参照してください。

## PlacementとNovaの分担

| 担当 | 判断・管理する内容 |
| --- | --- |
| Placement | provider tree、inventory、trait、aggregate、既存allocationを使い、要求資源を収容できるallocation candidateを返します。allocationの更新時には、最新の空き容量やgenerationも検証します。 |
| Nova Scheduler | request specをPlacement向けの条件に変換し、候補へNovaのfilterとweigherを適用します。選んだ候補のallocationを確保し、配置先と代替候補をConductorへ返します。 |
| Nova Conductor | Schedulerが返した配置先でcomputeにbuildを依頼し、必要な場合は代替候補を試します。 |
| Nova Compute / ResourceTracker | compute hostの資源情報をPlacementへ報告します。Schedulerが使うinventoryやtraitは、この報告をもとに更新されます。 |

## 配置例

`2 VCPU`、`4096 MB`のメモリー、`20 GB`のディスクを要求し、imageがAVX2を必要とする例です。Placementは資源量とtraitを満たすhostだけを候補として返します。メモリーが不足するhostは、この段階で候補になりません。

Schedulerは次の条件でPlacementへ候補を問い合わせます。

```http
GET /allocation_candidates?resources=VCPU:2,MEMORY_MB:4096,DISK_GB:20&required=HW_CPU_X86_AVX2
```

| Host | Placement上の空き資源 | AVX2 trait | Placement候補 |
| --- | --- | --- | --- |
| `compute-01` | 8 VCPU、12 GiB、80 GB | あり | 候補になる |
| `compute-02` | 4 VCPU、6 GiB、50 GB | あり | 候補になる |
| `compute-03` | 8 VCPU、2 GiB、80 GB | あり | 候補外（メモリー不足） |

Placementは`compute-01`と`compute-02`について、候補ごとの`allocation_request`と`provider_summaries`を返します。`allocation_requests`はallocation更新で使うproviderとresource class・数量の組み合わせ、`provider_summaries`は候補に関係するproviderの容量と使用量です。

Nova Schedulerは候補にNova側の条件を適用します。たとえば、同じserver groupのVMを同一hostに置けない設定で、グループ内の既存VMが`compute-02`にあれば、`ServerGroupAntiAffinityFilter`が`compute-02`を除外します。複数hostが残った場合は有効なweigherで順位を決めます。

選択した候補の`allocation_request`を`PUT /allocations/{consumer_uuid}`に渡して、instance consumerの資源を確保します。Nova 2026.2のReportClientが使うmicroversion 1.36に合わせた本文例です。この例では`PUT /allocations/33333333-3333-4333-8333-333333333333`を呼び出し、URLのUUIDをconsumer UUID、本文の`allocations`内のキー`11111111-1111-4111-8111-111111111111`をresource provider UUIDとします。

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

Nova 2026.2は`GET /allocation_candidates`とallocation確保の両方にmicroversion 1.36を使うため、この本文に`consumer_type`は含めません。Placement API microversion 1.38以降を使うクライアントでは`consumer_type`が必須で、新しいVMには`INSTANCE`を指定します。`consumer_generation: null`は新しいconsumerへのallocation作成を示します。既存consumerを更新する場合は、先に読み取ったgenerationを渡します。

Placementはallocation更新時に空き容量も検証します。候補検索から確保までの間に別の要求が資源を使った場合、allocation更新は`409 Conflict`で失敗することがあります。その場合Schedulerは次の候補で確保を試します。候補検索の応答だけでは資源を予約しません。

## このリポジトリの設定

このリポジトリの2026.2構成では、[`nova.conf`](../../2026.2/opt/nova/nova.conf)の`[scheduler]`に`workers = 1`を設定しています。`[filter_scheduler]`の個別設定はないため、filterとweigherはNova 2026.2の既定値が使われます。既定のスケジューリング条件にはAvailability Zone、Computeの稼働状態、flavor extra specs、image properties、server groupの条件などが含まれます。Nova SchedulerとPlacementの接続設定は`[placement]`にあります。

## 参考資料

- [Compute schedulers（Nova 2026.2）](https://docs.openstack.org/nova/2026.2/admin/scheduling.html)
- [Placementのアーキテクチャ](../placement/architecture.md)
- [PlacementのデータモデルとAPI](../placement/data-model-api.md)
- [Novaでサーバーを作成する流れ](../request-flow.md)
- [Nova scheduler manager（stable/2026.2）](https://github.com/openstack/nova/blob/stable/2026.2/nova/scheduler/manager.py)
- [Nova scheduler host manager（stable/2026.2）](https://github.com/openstack/nova/blob/stable/2026.2/nova/scheduler/host_manager.py)
- [Nova conductor manager（stable/2026.2）](https://github.com/openstack/nova/blob/stable/2026.2/nova/conductor/manager.py)
