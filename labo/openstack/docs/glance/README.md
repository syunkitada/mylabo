# Glance

GlanceはOpenStackのImageサービスです。仮想マシンなどで使うイメージの情報をAPI経由で登録・検索し、イメージデータを保存・提供します。Novaはサーバーを作成するときにGlanceのイメージ情報やデータを利用します。サービス間の関係は[OpenStackの概要](../overview.md)と[Novaでサーバーを作成する流れ](../request-flow.md)を参照してください。Glance API、メタデータ用DB、イメージストアの関係は[アーキテクチャ](./architecture.md)にまとめています。

## Index

| Path | Description |
| --- | --- |
| [architecture.md](./architecture.md) | Glance API、メタデータ用DB、イメージストア、2026.2での構成を説明します。 |

## このリポジトリの2026.2構成

2026.2ではGlance APIをuWSGIで起動し、ポート9292で提供します。[`glance-api.conf`](../../2026.2/opt/glance/glance-api.conf)では、イメージ情報用のMySQLデータベース、Keystone Middlewareによる認証、`fs`バックエンドを設定しています。イメージデータは`/var/lib/glance/images/`に保存します。[`uwsgi.ini`](../../2026.2/opt/glance/uwsgi.ini)はAPIアプリケーションと待受ポートを指定します。

初期構築を行う[`setup-glance.sh`](../../2026.2/opt/scripts/setup-glance.sh)は、イメージ保存先を用意し、Glance APIの設定とpaste設定を配置し、データベースを同期してAPIを起動します。Keystoneにimageサービスとpublic・internal・adminの各エンドポイントを登録します。[`Makefile`](../../2026.2/Makefile)ではKeystoneのセットアップ後、Novaのセットアップ前にGlanceを構築します。

この説明はリポジトリの2026.2設定に基づきます。ストレージバックエンドやAPIの構成はリリースや環境によって異なるため、具体的な設定を確認するときは対象リリースの設定ファイルを参照してください。

## 他サービスとの関係

Glanceはイメージの管理と提供を担い、Novaはインスタンスの起動元としてイメージを参照します。API利用にはKeystoneのサービスカタログとトークン認証が使われます。OpenStack全体でのAPIやサービス間連携については[OpenStackの構成](../architecture.md)を参照してください。

## 関連資料

- [2026.2 Glance設定のREADME](../../2026.2/opt/glance/README.md)
- [2026.2 Glance API設定](../../2026.2/opt/glance/glance-api.conf)
- [Glanceのセットアップスクリプト](../../2026.2/opt/scripts/setup-glance.sh)
- [Novaでサーバーを作成する流れ](../request-flow.md)
- [OpenStackの構成](../architecture.md)
