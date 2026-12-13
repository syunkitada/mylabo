# OpenStack 2026.2 Hibiscus

Rocky Linux 9上のコンテナ1台にOpenStackの主要サービスを構築します。2025.2と同じく、MariaDB、RabbitMQ、Memcached、Keystone、Glance、Neutron、Placement、Novaをセットアップします。OpenStack各サービスと共通requirementsは `stable/2026.2` ブランチから取得します。

## 構築

Docker ComposeとMakeを使い、リポジトリルートから次を実行します。

```sh
cd 2026.2
make
```

コンテナ内でOpenStack CLIを使うには、次のようにします。

```sh
sudo docker exec -it openstack-2026-2 bash
source /opt/openstack/adminrc
openstack service list
```

環境を破棄する場合は `make clean` を実行します。

## Index

| Path | Description |
| --- | --- |
| [.gitignore](.gitignore) | ローカルの仮想環境など、Git管理しないファイルを指定します。 |
| [Dockerfile](Dockerfile) | Rocky Linux 9ベースのコンテナイメージを定義します。 |
| [Makefile](Makefile) | Docker Compose起動とOpenStack各サービスのセットアップ順を定義します。 |
| [docker-compose.yml](docker-compose.yml) | OpenStack all-in-oneコンテナを定義します。 |
| [opt/](opt/) | サービス設定、認証環境、構築スクリプトです。詳細は[opt/README.md](opt/README.md)を参照してください。 |
