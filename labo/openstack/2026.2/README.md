# OpenStack 2026.2 Hibiscus

Rocky Linux 9のコンテナにOpenStack 2026.2の主要サービスとプライマリHVを構築します。MariaDB、RabbitMQ、Memcached、Keystone、Glance、Neutron、Placement、Nova、NFSバックエンドのCinderをセットアップします。必要に応じて、同じDockerホスト上に独立したOVS/libvirtを持つ2台目の仮想HVコンテナを追加し、VXLAN tenant network上のVMをブロックライブマイグレーションできます。OpenStackサービスと共通requirementsは `mygit` で管理し、`stable/2026.2` ブランチをcloneして利用します。

## 構築

Docker Compose、Make、`mygit` を使います。`mygit.yaml` のリポジトリ定義と `mygit.lock.yaml` のcommit固定を使い、`make` が実行前に `mygit sync` でcloneを同期します。

```sh
cd 2026.2
make
```

2台目の仮想HVを追加する場合は、初期構築後に次を実行します。これは検証用の同一物理ホスト内構成で、HV2にはlibvirtホストUUIDを個別設定して両HVを識別します。両HVの認証なしlibvirt TCP接続はComposeネットワーク内の各コンテナアドレスに限定しており、ホスト外へ公開しないでください。

```sh
make hv2
```

CinderのNFSボリュームサービスだけを既存環境に追加・再構成する場合は、次を実行します。初期構築時は `make` が同じセットアップを行います。NFSデータはホストの `2026.2/_repos/cinder-nfs-root/cinder/` に置かれ、Compose内のDockerネットワークからのみアクセスできます。

```sh
make cinder
```

NFSボリュームの作成例です。作成したボリュームは通常のCinderボリュームと同様にインスタンスへ接続できます。

```sh
sudo docker exec -it openstack-2026-2 bash -lc 'source /opt/openstack/adminrc && openstack volume create --type nfs --size 1 test-volume'
sudo docker exec -it openstack-2026-2 bash -lc 'source /opt/openstack/adminrc && openstack server add volume VM_NAME test-volume'
sudo docker exec -it openstack-2026-2 bash -lc 'source /opt/openstack/adminrc && openstack server remove volume VM_NAME test-volume'
```

ホストからVMへSSHするには公開鍵を登録します。既存のRSA鍵を使う場合は `.pub` のパスを渡し、鍵がない場合は最初に `ssh-keygen -t rsa -b 3072 -f "$HOME/.ssh/openstack-lab"` で作成します。セットアップはDockerホストのgatewayからのTCP/22を許可し、Novaは新規VMにconfig driveを付けて公開鍵を注入します。鍵は既存VMに遡及注入されないため、鍵認証を使う場合は新しいVMを作成してください。

```sh
make ssh-access SSH_PUBLIC_KEY="$HOME/.ssh/openstack-lab.pub"
sudo docker exec -it openstack-2026-2 bash -lc 'source /opt/openstack/adminrc && openstack server create --wait --flavor 1v-512M-1G --image cirros --network hv-net --key-name openstack-lab --config-drive true volume-test-vm-2'
sudo docker exec -it openstack-2026-2 bash -lc '
  set -e
  source /opt/openstack/adminrc
  openstack volume create --type nfs --size 1 test-volume-2
  for attempt in $(seq 1 60); do
    status=$(openstack volume show test-volume-2 -f value -c status)
    case "$status" in
      available) exit 0 ;;
      error) echo "Volume test-volume-2 entered error state." >&2; exit 1 ;;
    esac
    sleep 2
  done
  echo "Volume test-volume-2 did not become available." >&2
  exit 1
'
sudo docker exec -it openstack-2026-2 bash -lc 'source /opt/openstack/adminrc && openstack server add volume volume-test-vm-2 test-volume-2'
sudo docker exec -it openstack-2026-2 bash -lc 'source /opt/openstack/adminrc && openstack server show volume-test-vm-2 -f value -c addresses'
ssh -o PubkeyAcceptedAlgorithms=+ssh-rsa -i "$HOME/.ssh/openstack-lab" cirros@VM_IP
```

CirrOS 0.5.1はDropbearのためRSA/SHA1署名が必要です。SSHの互換オプションはこのCirrOS VMへの接続だけに付けてください。

この実行環境には、SSH確認用の `volume-test-vm` とNFSボリューム `test-volume` を用意しています。ボリュームは `/dev/vdb` として接続済みで、VM内の `/mnt/cinder` にマウントされています。IPアドレスを取得してログインし、既存データを確認できます。

```sh
sudo docker exec -it openstack-2026-2 bash -lc 'source /opt/openstack/adminrc && openstack server show volume-test-vm -f value -c addresses'
ssh -o PubkeyAcceptedAlgorithms=+ssh-rsa -i "$HOME/.ssh/openstack-lab" cirros@VM_IP
```

ログイン後、VM内で既存ファイルを確認できます。

```sh
cat /mnt/cinder/read-write.txt
```

VM内では、接続時に表示されたデバイス名（例: `/dev/vdb`）を使ってフォーマット、マウント、書き込み、読み戻しができます。フォーマットはボリューム上の既存データを消去します。

```sh
sudo mkfs.ext4 -F /dev/vdb
sudo mkdir -p /mnt/cinder
sudo mount /dev/vdb /mnt/cinder
printf 'cinder-volume-ok\n' | sudo tee /mnt/cinder/read-write.txt
sync
sudo cat /mnt/cinder/read-write.txt
sudo umount /mnt/cinder
```

アンマウント後にVMからボリュームを取り外す場合は、`openstack server remove volume volume-test-vm-2 test-volume-2` を実行します。

この検証用NFS共有は同じDockerネットワーク上のホスト間で共有し、Cinderのファイル操作と接続先HVからのアクセスを優先した権限設定です。各HVのQEMUマウント名前空間を無効にし、NovaがVM起動後にマウントしたNFSをQEMUから参照できるようにします。`local-net` のSSHルールはDockerホストgatewayからの接続に限定しています。`hv-net` はポートセキュリティを無効にした検証用ネットワークで、セキュリティグループの制限は適用されません。外部ネットワークへNFSポートを公開せず、信頼できる検証環境内でのみ使ってください。`make clean` はCinderのDBがあるコンテナを削除しますが、NFSファイルは `_repos/cinder-nfs-root/cinder/` に残るため、環境を作り直す際はボリュームメタデータとの整合性に注意してください。

両HVをまたぐネットワークにはVXLANの `hv-net` を使います。local-netは既存の単一HV用です。`hv-net` はこの検証環境での疎通確認を簡単にするためポートセキュリティを無効にします。HVごとにインスタンスディスクが独立するため、移行はブロックライブマイグレーションを使います。移行先は `HOST` で指定でき、省略時はHV2です。コマンドは移行後にNeutronポートがACTIVEになるまで確認し、DOWNのまま残る場合は移行先のOVSエージェントを一度再同期します。

```sh
make migrate SERVER=VM_NAME HOST=openstack-hv2
make migrate SERVER=VM_NAME HOST=openstack-allinone
```

HV2コンテナの `/var/lib/nova/instances` は名前付きDocker volumeに保存されます。これはHA構成ではなく、コンテナ再作成時もHV2上のディスクを残すためのものです。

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
| [migrate-vm.sh](migrate-vm.sh) | VMを指定したHVへ移行し、移行先のNeutronポートが有効になるまで確認します。 |
| [mygit.yaml](mygit.yaml) | OpenStackサービスと共通requirementsのリポジトリ、対象ブランチを定義します。 |
| [mygit.lock.yaml](mygit.lock.yaml) | 各リポジトリの取得commitを固定します。 |
| [opt/](opt/) | サービス設定、認証環境、構築スクリプトです。詳細は[opt/README.md](opt/README.md)を参照してください。 |
