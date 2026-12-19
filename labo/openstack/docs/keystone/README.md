# Keystone

KeystoneはOpenStackのIdentityサービスです。ユーザーやプロジェクトなどの識別情報を管理し、利用者やサービスの認証、トークンの発行、サービスカタログの提供を行います。APIクライアントはKeystoneで認証した後、カタログに登録された各サービスのAPIを呼び出します。全体における役割は[OpenStackの概要](../overview.md)と[OpenStackの構成](../architecture.md)を参照してください。Keystone内部の構成と認証の流れは[アーキテクチャ](./architecture.md)にまとめています。

## Index

| Path | Description |
| --- | --- |
| [architecture.md](./architecture.md) | Keystoneの論理サービス、認証・トークンの流れ、2026.2での構成を説明します。 |

## このリポジトリの2026.2構成

2026.2ではKeystoneをuWSGIで起動し、ポート5000でAPIを提供します。[`keystone.conf`](../../2026.2/opt/keystone/keystone.conf)ではFernetトークン、MySQL上のKeystoneデータベース、Memcachedキャッシュを設定し、[`uwsgi.ini`](../../2026.2/opt/keystone/uwsgi.ini)でAPIアプリケーションと待受ポートを指定しています。

初期構築を行う[`setup-keystone.sh`](../../2026.2/opt/scripts/setup-keystone.sh)は、データベースの同期、Fernet鍵とcredential鍵の準備、管理者エンドポイントのbootstrap、APIの起動を行います。また、他サービスが使うserviceプロジェクトとserviceユーザーを作成します。[`Makefile`](../../2026.2/Makefile)では、Glanceなど後続サービスのセットアップより先にKeystoneを構築します。

これらはこのリポジトリの2026.2用設定です。別のリリースや運用環境では、認証方式、データベース、キャッシュ、公開エンドポイントなどが異なる場合があります。

## 他サービスとの関係

クライアントはKeystoneからトークンとサービスカタログを取得します。多くのサービスAPIはKeystone Middlewareを通じてトークンを検証し、呼び出し元の認証情報を処理に渡します。GlanceもKeystoneの認証設定を使ってサービス要求を認証します。

Novaでサーバーを作成する際の認証とサービス連携の流れは[Novaでサーバーを作成する流れ](../request-flow.md)を参照してください。

## 関連資料

- [2026.2 Keystone設定のREADME](../../2026.2/opt/keystone/README.md)
- [2026.2 Keystone設定ファイル](../../2026.2/opt/keystone/keystone.conf)
- [Keystoneのセットアップスクリプト](../../2026.2/opt/scripts/setup-keystone.sh)
- [OpenStackの概要](../overview.md)
- [OpenStackの構成](../architecture.md)
