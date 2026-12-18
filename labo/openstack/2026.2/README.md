# OpenStack 2026.2 Hibiscus

Rocky Linux 9のコンテナにOpenStack 2026.2を構築します。MariaDB、RabbitMQ、Memcached、Keystone、Glance、Neutron、Placement、Nova、NFSバックエンドのCinderを含みます。OpenStackサービスと共通requirementsは `mygit` で管理し、`stable/2026.2` ブランチをcloneして利用します。

## 構築

Docker Compose、Make、`mygit` を使います。`mygit.yaml` のリポジトリ定義と `mygit.lock.yaml` のcommit固定を使い、`make` が実行前に `mygit sync` でcloneを同期します。

```sh
cd 2026.2
make
```

HV2、ネットワーク、Cinder NFS、SSH、VM移行の構成と操作例は[構成情報](configuration.md)を参照してください。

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
| [Makefile](Makefile) | mygit同期、Docker Compose起動、OpenStack各サービス、Cinder NFS、SSHアクセス、追加HV、ライブマイグレーション、ホストからVMへの経路の設定/解除を定義します。 |
| [docker-compose.yml](docker-compose.yml) | OpenStack all-in-oneとprofile指定で起動する追加HVコンテナを定義します。 |
| [configuration.md](configuration.md) | OpenStackのサービス、ネットワーク、ストレージ、SSH、HV追加、VM移行の構成と操作方法を説明します。 |
| [migrate-vm.sh](migrate-vm.sh) | VMを指定したHVへ移行し、移行先のNeutronポートが有効になるまで確認します。 |
| [mygit.yaml](mygit.yaml) | OpenStackサービスと共通requirementsのリポジトリ、対象ブランチを定義します。 |
| [mygit.lock.yaml](mygit.lock.yaml) | 各リポジトリの取得commitを固定します。 |
| [opt/](opt/) | サービス設定、認証環境、構築スクリプトです。詳細は[opt/README.md](opt/README.md)を参照してください。 |
