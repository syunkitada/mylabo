# OpenStack 2026.2 構成情報

このページでは、2026.2環境のHV、ネットワーク、Cinder NFS、VMへのSSHとライブマイグレーションの構成および操作方法を説明します。初期構築は[README.md](README.md)を参照してください。

## 構成

```mermaid
flowchart LR
  operator["管理端末 / Dockerホスト"]

  subgraph docker["同一物理ホスト"]
    subgraph primary["openstack-2026-2"]
      control["Control plane<br/>Keystone / Nova API / Neutron API / Cinder"]
      hv1["Primary HV<br/>Nova compute / OVS / libvirt"]
      nfs["Cinder NFSv4 export<br/>volume files"]
      vm1["VM"]
      control --> hv1
      hv1 -->|VM + virtual block device| vm1
      hv1 <-- NFSv4 mount --> nfs
    end

    subgraph hv2["openstack-2026-2-hv2 (optional)"]
      hv2compute["Nova compute / OVS / libvirt"]
      vm2["VM"]
      hv2compute -->|VM + virtual block device| vm2
    end
  end

  operator -->|OpenStack CLI| control
  operator -->|SSH via host route| vm1
  control <-- OpenStack APIs / RPC over Docker network --> hv2compute
  hv1 <-- libvirt TCP/16509 block migration --> hv2compute
  nfs <-- NFSv4 mount --> hv2compute
  vm1 <-- Neutron VXLAN tenant network --> vm2
```

| コンテナ | 役割 |
| --- | --- |
| `openstack-2026-2` | OpenStackコントロールサービス、プライマリHV、Cinder NFSサーバーを実行します。 |
| `openstack-2026-2-hv2` | 必要に応じて追加するコンピュートHVです。独立したOVS/libvirtを持ちます。 |

各OpenStackサービスと共通requirementsは `mygit` が `stable/2026.2` ブランチからcloneし、`mygit.lock.yaml` でcommitを固定します。初期構築時は `make` がCinder NFSを含むプライマリ環境を構築します。

HV2を追加する場合は次を実行します。

```sh
make hv2
```

HV2は同じ物理ホスト内での検証用です。libvirtの認証なしTCP接続はComposeネットワーク内のコンテナアドレスに限定し、ホスト外へ公開しないでください。HV2のインスタンスディスクは名前付きDocker volumeに保存されますが、これはHA構成ではありません。

## ネットワーク

| ネットワーク | 用途 |
| --- | --- |
| `local-net` | Neutron local providerを使う単一HV向けネットワークです。 |
| `hv-net` | VXLAN tenant networkです。プライマリHVとHV2のVM間通信や移行の検証に使います。 |

`hv-net` は検証環境での疎通確認のためポートセキュリティを無効にしています。そのネットワークではセキュリティグループの制限が適用されません。本番利用は避け、信頼できる検証環境内に限定してください。

## Cinder NFS

CinderのNFSv4共有はプライマリHVコンテナで提供します。共有ファイルはホスト側の `2026.2/_repos/cinder-nfs-root/cinder/` に保存され、Compose内のDockerネットワークから利用します。NFSの詳細設定は[Cinder設定のREADME](opt/cinder/README.md)を参照してください。

既存環境へCinder NFSを追加・再構成する場合は次を実行します。

```sh
make cinder
```

ボリューム作成後は `available` になるまで待ってから、稼働中のVMへ接続します。

```sh
sudo docker exec -it openstack-2026-2 bash -lc '
  set -e
  source /opt/openstack/adminrc
  openstack volume create --type nfs --size 1 test-volume
  for attempt in $(seq 1 60); do
    status=$(openstack volume show test-volume -f value -c status)
    case "$status" in
      available) exit 0 ;;
      error) echo "Volume test-volume entered error state." >&2; exit 1 ;;
    esac
    sleep 2
  done
  echo "Volume test-volume did not become available." >&2
  exit 1
'
sudo docker exec -it openstack-2026-2 bash -lc 'source /opt/openstack/adminrc && openstack server add volume VM_NAME test-volume'
```

VMから取り外す場合は、ゲスト側で先にアンマウントしてから実行します。

```sh
sudo docker exec -it openstack-2026-2 bash -lc 'source /opt/openstack/adminrc && openstack server remove volume VM_NAME test-volume'
```

この検証用NFS共有は、HVからのファイルアクセスを優先した権限でエクスポートします。NFSポートを外部ネットワークへ公開しないでください。`make clean` でCinderのDBを含むコンテナを削除してもNFSファイルは残るため、環境を作り直す場合はDBとNFSデータの整合性に注意してください。

## VMへのSSHとボリューム読み書き

ホストからVMへSSHするには公開鍵を登録します。既存のRSA鍵があれば `.pub` ファイルを指定します。鍵がない場合は次のコマンドで作成します。

```sh
ssh-keygen -t rsa -b 3072 -f "$HOME/.ssh/openstack-lab"
make ssh-access SSH_PUBLIC_KEY="$HOME/.ssh/openstack-lab.pub"
```

Novaは新規VMにconfig driveを付けて鍵を注入します。鍵は既存VMには遡及注入されないため、鍵認証には新しいVMを作成してください。

次の例はVMとNFSボリュームを作成し、ボリュームが利用可能になってから接続します。

```sh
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

CirrOS 0.5.1はDropbearを使うため、接続時にRSA/SHA1署名の互換オプションが必要です。このオプションは対象のCirrOS VMへの接続だけに付けてください。

ゲスト内でボリュームデバイス名（例: `/dev/vdb`）を確認し、空のボリュームをフォーマットしてマウントします。`mkfs` は対象ボリューム上の既存データを消去します。

```sh
sudo mkfs.ext4 -F /dev/vdb
sudo mkdir -p /mnt/cinder
sudo mount /dev/vdb /mnt/cinder
printf 'cinder-volume-ok\n' | sudo tee /mnt/cinder/read-write.txt
sync
sudo cat /mnt/cinder/read-write.txt
sudo umount /mnt/cinder
```

この環境には、SSH確認用の `volume-test-vm` とNFSボリューム `test-volume` も用意しています。ボリュームは `/dev/vdb` として接続済みで、VMの `/mnt/cinder` にマウントされています。既存ファイルを読む場合は、フォーマットせず次のコマンドを使います。

```sh
sudo docker exec -it openstack-2026-2 bash -lc 'source /opt/openstack/adminrc && openstack server show volume-test-vm -f value -c addresses'
ssh -o PubkeyAcceptedAlgorithms=+ssh-rsa -i "$HOME/.ssh/openstack-lab" cirros@VM_IP
cat /mnt/cinder/read-write.txt
```

## VMライブマイグレーション

HVごとにインスタンスディスクが独立するため、移行時はブロックライブマイグレーションを使います。移行データは両HV間のlibvirt TCP/16509で転送します。`hv-net` 上のVMを指定したHVへ移動できます。移行先は `HOST` で指定し、省略時はHV2です。コマンドは移行後にNeutronポートが有効になるまで確認し、必要な場合は移行先のOVSエージェントを再同期します。

```sh
make migrate SERVER=VM_NAME HOST=openstack-hv2
make migrate SERVER=VM_NAME HOST=openstack-allinone
```
