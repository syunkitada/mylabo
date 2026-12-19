# Glance Architecture

Glanceは、イメージのメタデータを管理するREST APIと、イメージ本体を保存するストレージをつなぐImageサービスです。メタデータ用データベースと画像バイナリ用ストアは別の役割を持ち、Novaなどの利用サービスはGlance APIを通じてイメージを検索・取得します。

## 論理構成

| 要素 | 役割 |
| --- | --- |
| `glance-api` | イメージの登録、検索、メタデータ更新、画像データのアップロード・ダウンロードをREST APIで受け付けます。 |
| Glance database | イメージID、所有者、状態、形式、サイズ、プロパティなどのメタデータを保持します。画像バイナリは保存しません。 |
| Image store | イメージのバイナリを保存します。ファイルシステム、Object Storage、RBDなど複数のバックエンドを構成できます。 |
| `glance_store` | Glance APIとストレージバックエンド間の共通インターフェースを提供します。APIは設定されたバックエンドを選んでデータを読み書きします。 |
| Metadata definitions | イメージなどのリソースに使えるメタデータ項目名と値の定義をカタログとして提供します。定義だけではリソースの値は設定されません。 |
| 認証middlewareとPolicy | `keystonemiddleware.auth_token`がKeystoneでトークンを検証し、GlanceのPolicyがイメージ操作を認可します。 |

## イメージの登録と利用

1. クライアントが`POST /v2/images`でメタデータを登録すると、GlanceはイメージIDを割り当ててレコードを作成します。画像データがまだない間の状態は`queued`です。
2. クライアントが`PUT /v2/images/{image_id}/file`で画像データを送ると、Glance APIはデータを`glance_store`経由で設定済みストアに保存し、DB上の状態を更新します。
3. 利用者やNovaは`GET /v2/images/{image_id}`でメタデータを照会し、`GET /v2/images/{image_id}/file`で必要な画像データを取得します。Novaはサーバー作成時に指定されたイメージを使ってインスタンスを起動します。

各操作はKeystoneの認証コンテキストを受けてGlanceのPolicyで認可されます。メタデータと画像本体は別の保存先にあり、データベースのレコードだけではイメージを起動できません。

```mermaid
flowchart LR
    Client[CLI / API client] -->|Image API request| Middleware[keystonemiddleware.auth_token]
    Nova[Nova compute] -->|Image API request| Middleware
    Middleware -->|Token validation| Keystone[Keystone]
    Middleware -->|Authenticated request| API[glance-api]
    API -->|Image operation authorization| Policy[Glance Policy]
    API -->|Image metadata and status| DB[(Glance database)]
    API --> Store[glance_store]
    Store --> Backend[(Configured image store)]
```

Keystoneは共通トークンを検証して利用者の認証コンテキストを渡します。どのイメージ操作を許可するかはGlanceのPolicyが判断します。Novaはイメージ情報を読み、インスタンスの起動に必要なイメージデータを取得します。全体のサーバー作成手順は[サーバー作成の流れ](../request-flow.md)を参照してください。

## このリポジトリの2026.2構成

このリポジトリでは、`glance-api`をuWSGI上のWSGIアプリケーションとして1プロセス・1スレッドで起動し、ポート9292で提供します。API endpointはリージョン`region1`のpublic、internal、adminすべてを`http://openstack-allinone:9292`に向けます。

[`glance-api.conf`](../../2026.2/opt/glance/glance-api.conf)では、イメージメタデータ用にMySQLの`glance`データベースを使い、Keystone認証とMemcachedを設定しています。ストアは`fs`のみを有効にし、既定ストアも`fs`です。画像データは`/var/lib/glance/images/`に保存します。[`uwsgi.ini`](../../2026.2/opt/glance/uwsgi.ini)が`glance.wsgi.api:application`を起動します。

[`setup-glance.sh`](../../2026.2/opt/scripts/setup-glance.sh)はソースをインストールしてDBを同期し、画像ディレクトリを作成してからuWSGI APIを起動します。また、KeystoneのサービスカタログへImageサービスと各endpointを登録します。[`setup-openstack-data.sh`](../../2026.2/opt/scripts/setup-openstack-data.sh)はテスト用CirrOSイメージを取得し、Glance APIへ登録します。

画像ファイルはAPIコンテナ内のローカルディレクトリに保存されます。この構成では、別のGlance APIノードからも同じ画像データを利用できる共有ストレージを設定していません。

OpenStack Glance 2026.2では、従来のstandalone eventlet `glance-api`サーバーが削除され、WSGIサーバー上での実行が前提です。このリポジトリのuWSGI構成はその方式に沿っています。

## 参考資料

- [Glance documentation（OpenStack 2026.2）](https://docs.openstack.org/glance/2026.2/)
- [Image Service API v2 reference](https://docs.openstack.org/api-ref/image/v2/)
- [Glance configuration（Glance 2026.2）](https://docs.openstack.org/glance/2026.2/configuration/configuring.html)
- [glance-api configuration（Glance 2026.2）](https://docs.openstack.org/glance/2026.2/configuration/glance_api.html)
- [glance_store backend API（Glance 2026.2）](https://docs.openstack.org/glance_store/2026.2/reference/api/glance_store.backend.html)
- [Glance 2026.2 release notes](https://docs.openstack.org/releasenotes/glance/2026.2.html)
- [このリポジトリのGlance設定README](./README.md)
- [このリポジトリのGlance API設定](../../2026.2/opt/glance/glance-api.conf)
- [このリポジトリのGlance uWSGI設定](../../2026.2/opt/glance/uwsgi.ini)
- [Glanceセットアップスクリプト](../../2026.2/opt/scripts/setup-glance.sh)
