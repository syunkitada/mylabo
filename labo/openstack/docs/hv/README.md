# HVから見る仮想化

ハイパーバイザーホスト上で、ゲストのCPU・デバイス・ネットワークがどのように動くかを説明します。OpenStack固有の操作手順ではなく、仮想化のコア技術と、NovaやNeutronがそれをどう使うかを扱います。

## 読む順番

1. [qemu-kvm.md](./qemu-kvm.md) — QEMU、KVM、CPU仮想化の関係
2. [libvirt-qemu.md](./libvirt-qemu.md) — libvirtがQEMUを管理する仕組み
3. [live-migration-libvirt-qemu.md](./live-migration-libvirt-qemu.md) — libvirt/QEMUがVMの状態を移す仕組み
4. [virtio.md](./virtio.md) — ゲストとホスト間の仮想デバイス通信
5. [nova-neutron-libvirt-qemu.md](./nova-neutron-libvirt-qemu.md) — Nova、Neutron、libvirt、QEMUの接続
6. [live-migration-openstack.md](./live-migration-openstack.md) — Novaがライブマイグレーションを調整する仕組み
7. [cold-migration-resize-openstack.md](./cold-migration-resize-openstack.md) — Novaのコールドマイグレーションとリサイズ
8. [dhcp-metadata-agent.md](./dhcp-metadata-agent.md) — DHCPとインスタンスメタデータの経路

## Index

| パス | 役割 |
| --- | --- |
| [qemu-kvm.md](./qemu-kvm.md) | QEMUのシステムエミュレーションとKVMアクセラレーション |
| [libvirt-qemu.md](./libvirt-qemu.md) | libvirtの管理範囲とQEMUプロセスの関係 |
| [live-migration-libvirt-qemu.md](./live-migration-libvirt-qemu.md) | libvirt/QEMUの移行フェーズ、pre-copy、post-copy |
| [virtio.md](./virtio.md) | virtioデバイス、virtqueue、ホスト側バックエンド |
| [nova-neutron-libvirt-qemu.md](./nova-neutron-libvirt-qemu.md) | Computeホストでのインスタンス作成とネットワーク接続 |
| [live-migration-openstack.md](./live-migration-openstack.md) | Nova、Neutron、Placementが連携するライブマイグレーション |
| [cold-migration-resize-openstack.md](./cold-migration-resize-openstack.md) | Nova視点のコールドマイグレーション、リサイズ、confirm/revert |
| [dhcp-metadata-agent.md](./dhcp-metadata-agent.md) | Neutron DHCP agentとmetadata agentの処理 |

## このリポジトリでの前提

リポジトリの[2026.2構成](../../2026.2/README.md)では、`nova-compute.conf`の`virt_type`は`qemu`です。Open vSwitch agentとNova computeは同じコンテナで起動します。各ページでは、この構成上の設定と一般的なKVM構成を区別して説明します。
