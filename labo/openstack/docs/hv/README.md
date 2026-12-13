# HVから見る仮想化

ハイパーバイザーホスト上で、ゲストのCPU・デバイス・ネットワークがどのように動くかを説明します。OpenStack固有の操作手順ではなく、仮想化のコア技術と、NovaやNeutronがそれをどう使うかを扱います。

## 読む順番

1. [qemu-kvm.md](./qemu-kvm.md) — QEMU、KVM、CPU仮想化の関係
2. [libvirt-qemu.md](./libvirt-qemu.md) — libvirtがQEMUを管理する仕組み
3. [virtio.md](./virtio.md) — ゲストとホスト間の仮想デバイス通信
4. [nova-neutron-libvirt-qemu.md](./nova-neutron-libvirt-qemu.md) — Nova、Neutron、libvirt、QEMUの接続
5. [dhcp-metadata-agent.md](./dhcp-metadata-agent.md) — DHCPとインスタンスメタデータの経路

## Index

| パス | 役割 |
| --- | --- |
| [qemu-kvm.md](./qemu-kvm.md) | QEMUのシステムエミュレーションとKVMアクセラレーション |
| [virtio.md](./virtio.md) | virtioデバイス、virtqueue、ホスト側バックエンド |
| [libvirt-qemu.md](./libvirt-qemu.md) | libvirtの管理範囲とQEMUプロセスの関係 |
| [nova-neutron-libvirt-qemu.md](./nova-neutron-libvirt-qemu.md) | Computeホストでのインスタンス作成とネットワーク接続 |
| [dhcp-metadata-agent.md](./dhcp-metadata-agent.md) | Neutron DHCP agentとmetadata agentの処理 |

## このリポジトリでの前提

リポジトリの[2026.2構成](../../2026.2/README.md)では、`nova-compute.conf`の`virt_type`は`qemu`です。Open vSwitch agentとNova computeは同じコンテナで起動します。各ページでは、この構成上の設定と一般的なKVM構成を区別して説明します。
