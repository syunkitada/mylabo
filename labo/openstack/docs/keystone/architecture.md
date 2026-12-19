# Keystone Architecture

Keystoneは、認証情報を検証してトークンを発行し、ユーザーに許可されたscopeとロール、サービスの接続先をOpenStack APIクライアントへ伝えるIdentityサービスです。Keystoneが全サービスの操作可否を一括で決めるのではなく、各サービスが受け取った認証コンテキストを使って個々のAPI操作を認可します。

## 論理サービス

Keystoneは複数の論理サービスをHTTP APIとして公開します。認証要求では、これらを組み合わせて処理します。

| 論理サービス | 主な役割 |
| --- | --- |
| Identity | ユーザーとグループの情報を管理し、認証情報を検証する。外部ディレクトリをバックエンドにする構成もある。 |
| Resource | ドメインとプロジェクトを管理する。ドメインはユーザー、グループ、プロジェクトの名前空間になる。 |
| Assignment | ロールと、ユーザーまたはグループに対するシステム／ドメイン／プロジェクト単位のロール割り当てを管理する。 |
| Token | 検証済みの認証情報とscope、ロールをもとにトークンを発行・検証する。 |
| Catalog | サービスとリージョンごとのAPIエンドポイントを登録し、クライアントが接続先を発見できるようにする。 |

HTTPフロントエンドはこれらのAPI処理を束ねます。各論理サービスの保存先や認証方法はドライバーとして構成できるため、配置先は環境によって異なります。SQLデータベースやLDAPはバックエンドの例です。

## 認証からサービスAPIまで

```mermaid
sequenceDiagram
    actor User as 利用者
    participant Client as CLI / APIクライアント
    participant K as Keystone API
    participant I as Identity / Resource / Assignment
    participant T as Token / Catalog
    participant M as keystonemiddleware.auth_token
    participant S as OpenStackサービスAPI
    participant P as サービスのPolicy

    User->>Client: API操作を要求
    Client->>K: POST /v3/auth/tokens（認証情報・project scopeの例）
    K->>I: 認証情報、プロジェクト、ロール割り当てを確認
    I-->>K: 認証結果と認可情報
    K->>T: トークンを発行し、scopeに応じてCatalogを構成
    T-->>K: トークンとエンドポイント情報
    K-->>Client: トークンとサービスCatalog
    Client->>M: 対象APIへ要求（X-Auth-Token）
    M->>K: トークンを検証
    K-->>M: 検証結果と認証コンテキスト
    M->>S: 認証済みの要求を渡す
    S->>P: このAPI操作が許可されるか確認
    P-->>S: 許可または拒否
```

図はproject scopeを指定した場合の概略です。scopeを指定しない認証では、トークンにロールやサービスカタログは含まれません。

`keystonemiddleware.auth_token`はサービスAPIのWSGI処理に組み込まれ、提示されたトークンを検証してユーザー、プロジェクト、ロールなどの情報をサービスへ渡します。サービス側のPolicyが、そのコンテキストとサービス固有のルールに基づいて要求された操作を認可します。middlewareのキャッシュや設定によって検証の実行方法は変わるため、図は代表的な経路です。

## トークンと鍵

トークンのscopeは、ユーザーが操作できる範囲を表します。プロジェクト、ドメイン、システムのscopeがあり、scopeを指定しないトークンも発行できます。たとえばプロジェクトscopeのトークンにはプロジェクトとロールの情報が含まれ、別のプロジェクトに対する権限としては使えません。トークンはBearer credentialなので、漏えいすると第三者に使われる可能性があります。トークンを受け取ったサービスはその情報を使いますが、実際のAPI権限は各サービスのPolicyが判断します。

このリポジトリのKeystoneはFernetトークンを使います。Fernetトークンは発行済みトークンをデータベースへ保存する方式ではありません。KeystoneはFernet鍵でトークンを保護し、トークンの検証にも鍵を使います。鍵はKeystoneの管理対象として保護し、複数のKeystoneノードを運用する場合は、各ノードで検証できるよう鍵を同期してローテーションする必要があります。

## このリポジトリの2026.2構成

この構成ではKeystone APIを`openstack-2026-2`コンテナ内のuWSGIで起動し、ポート5000で公開します。uWSGI設定は`keystone.wsgi.api:application`を1プロセス・1スレッドで起動します。これはこのリポジトリの検証用構成であり、Keystone一般の必須構成や高可用構成を表すものではありません。

[`keystone.conf`](../../2026.2/opt/keystone/keystone.conf)はFernetトークン、MySQLのKeystoneデータベース、Memcachedキャッシュを設定します。[セットアップスクリプト](../../2026.2/opt/scripts/setup-keystone.sh)はデータベースを同期し、Fernet鍵とcredential鍵を準備して、リージョン`region1`の`/v3`エンドポイントをbootstrapします。

Glance、Nova、Neutron、Placement、Cinderの設定にはKeystone認証の設定があります。各サービスは`keystone_authtoken`用の設定を持ち、Keystoneを認証基盤として利用します（例: [Glance](../../2026.2/opt/glance/glance-api.conf)、[Nova](../../2026.2/opt/nova/nova.conf)、[Neutron](../../2026.2/opt/neutron/neutron.conf)、[Placement](../../2026.2/opt/placement/placement.conf)、[Cinder](../../2026.2/opt/cinder/cinder.conf)）。

## 参考資料

- [Keystone Architecture（OpenStack 2026.2）](https://docs.openstack.org/keystone/2026.2/getting-started/architecture.html)
- [Keystone tokens（OpenStack 2026.2）](https://docs.openstack.org/keystone/2026.2/admin/tokens-overview.html)
- [Keystone Configuration options（OpenStack 2026.2）](https://docs.openstack.org/keystone/2026.2/configuration/config-options.html)
- [Middleware Architecture（keystonemiddleware 2026.2）](https://docs.openstack.org/keystonemiddleware/2026.2/middlewarearchitecture.html)
- [Keystone設定README](./README.md)
- [Keystone設定ファイル](../../2026.2/opt/keystone/keystone.conf)
- [Keystone uWSGI設定](../../2026.2/opt/keystone/uwsgi.ini)
- [Keystoneセットアップスクリプト](../../2026.2/opt/scripts/setup-keystone.sh)
