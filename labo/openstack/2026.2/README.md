# OpenStack 2026.2 Hibiscus

Rocky Linux 9上のコンテナ1台にOpenStackの主要サービスを構築します。2025.2と同じく、MariaDB、RabbitMQ、Memcached、Keystone、Glance、Neutron、Placement、Novaをセットアップします。OpenStack各サービスと共通requirementsは `mygit` で管理し、`stable/2026.2` ブランチをcloneして利用します。

## 構築

Docker Compose、Make、`mygit` を使います。`mygit.yaml` のリポジトリ定義と `mygit.lock.yaml` のcommit固定を使い、`make` が実行前に `mygit sync` でcloneを同期します。

```sh
cd 2026.2
make
```

OpenStackの各リポジトリを更新する場合は、stableブランチの最新commitを取得してlockfileを更新します。

```sh
cd 2026.2
mygit update
```

`mygit update` 後に `mygit.lock.yaml` の差分を確認してから、変更をGit管理してください。clone先の `_repos/` は `.gitignore` で除外されます。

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
| [.gitignore](.gitignore) | ローカルの仮想環境とmygitのclone先をGit管理対象外にします。 |
| [Dockerfile](Dockerfile) | Rocky Linux 9ベースのコンテナイメージを定義します。 |
| [Makefile](Makefile) | mygit同期、Docker Compose起動、OpenStack各サービスとホストからVMへの経路のセットアップ順を定義します。 |
| [docker-compose.yml](docker-compose.yml) | OpenStack all-in-oneコンテナを定義します。 |
| [mygit.yaml](mygit.yaml) | OpenStackサービスと共通requirementsのリポジトリ、対象ブランチを定義します。 |
| [mygit.lock.yaml](mygit.lock.yaml) | 各リポジトリの取得commitを固定します。 |
| [opt/](opt/) | サービス設定、認証環境、構築スクリプトです。詳細は[opt/README.md](opt/README.md)を参照してください。 |
