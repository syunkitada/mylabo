# Novaでサーバーを作成する流れ

ここでは、利用者がCLIからNova APIにサーバー作成を要求したときの代表的な流れを示します。処理の細部や呼び出し順はOpenStackのリリース、設定、ネットワーク方式などによって異なります。

```mermaid
sequenceDiagram
    actor User as 利用者
    participant CLI as openstack CLI
    participant K as Keystone
    participant A as Nova API
    participant D as Nova conductor
    participant S as Nova scheduler
    participant P as Placement
    participant C as Nova compute
    participant N as Neutron
    participant G as Glance

    User->>CLI: server create
    CLI->>K: 認証してトークンとカタログを取得
    K-->>CLI: トークンとエンドポイント
    CLI->>A: サーバー作成要求
    A->>K: トークンを検証
    K-->>A: 認証情報
    A->>D: サーバー構築処理を依頼
    D->>S: 配置先の選択を依頼
    S->>P: 要求資源に合う候補を照会
    P-->>S: 資源候補
    S-->>D: 配置先
    D->>C: サーバー構築を依頼
    A-->>CLI: 作成要求を受け付け、BUILD状態を返す
    C->>N: ポートなどネットワーク資源を準備
    N-->>C: ネットワーク情報
    C->>G: イメージ情報・データを取得
    G-->>C: イメージ
    C-->>D: 構築結果を報告
    D-->>A: サーバー状態を更新
    CLI->>A: サーバー状態を照会
    A-->>CLI: ACTIVEなどの現在状態
    CLI-->>User: 状態を表示
```

## 各段階の役割

1. CLIはKeystoneで認証し、Nova APIのエンドポイントを取得します。
2. Nova APIは要求とトークンを検証し、Nova conductorへサーバー作成処理を依頼します。APIは作成要求を受け付けると、構築完了を待たずにBUILD状態のサーバー情報を返します。
3. Nova conductorはNova schedulerへ配置先の選択を依頼します。schedulerはPlacementの資源情報などを使って配置先を選びます。候補の絞り込み・順位付け・確保の詳細は[Novaのスケジューリング](./nova/scheduling.md)を参照してください。
4. Nova conductorが選ばれたNova computeへ構築を依頼し、computeがNeutronやGlanceなどと連携して仮想マシンを構築します。
5. 構築状態が更新された後、利用者はAPIへの照会でACTIVEなどの現在状態を確認できます。

実装では、ネットワーク確保、資源割り当て、リトライ、状態更新などが並行または段階的に行われます。この図は主要な役割の関係を理解するための概略で、厳密な呼び出し順を示すものではありません。

## 関連資料

- [OpenStackの構成](./architecture.md)
- [リリース別の構築資料](../README.md)
