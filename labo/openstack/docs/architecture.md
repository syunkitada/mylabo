# OpenStackの構成

OpenStackの各サービスは独立したAPIとプロセスを持ち、要求に応じてほかのサービスや共通基盤と連携します。実際のプロセス配置や通信方式は、リリース、構成、利用するドライバーによって異なります。

## 主な構成要素

```mermaid
flowchart LR
    Client[CLI / Dashboard / API client] -->|認証| Keystone
    Client -->|REST API| API[各サービスのAPI]
    API -->|トークン検証| Keystone
    API -->|サービス間連携| Services[各サービスの処理プロセス]
    Services -->|RPCが必要な処理| Queue[メッセージキュー]
    Services --> DB[(データベース)]
    Services --> Placement
    Services --> Neutron
    Services --> Glance
    Services --> Cinder
```

図は概念図です。すべての要求がすべての要素を通るわけではありません。また、メッセージキューやデータベースをどのプロセスが使うかはサービスごとに異なります。

### APIと認証

サービスAPIは利用者からのREST要求を受け取ります。Keystoneは認証情報とサービスカタログを提供します。多くのサービスAPIでは`keystonemiddleware.auth_token`がトークンを検証し、要求の認証情報を後続処理へ渡します。

### サービス間通信

サービスは、必要に応じてHTTP APIやRPCでほかのサービスと連携します。RPCではメッセージキューを介して別プロセスへ処理を依頼する構成がよく使われます。NovaではAPI、scheduler、conductor、computeなどの役割を分けて処理します。

### データベースとキャッシュ

各サービスは、リソース状態や設定などをデータベースに保存します。どのサービスがどのデータを所有するかはサービスごとに異なります。Keystoneや各サービスのAPIが使う認証情報のキャッシュなど、応答時間を改善するためのキャッシュも構成できます。

### Placement

Placementは、コンピュートノードなどが提供する資源の在庫量と、その資源が要求に割り当てられた状態を管理します。Nova schedulerは配置先を選ぶ際にPlacementの情報を利用します。

## 読み進める資料

- [OpenStackの概要](./overview.md)
- [Novaでサーバーを作成する流れ](./request-flow.md)
