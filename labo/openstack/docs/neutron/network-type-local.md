# `local` Network Type

`local`型は、同じコンピュートホスト上にあるポート間だけでL2通信できるネットワークです。ホスト間をつなぐトンネルや物理ネットワークを使わないため、単一ホストでの検証に向いています。別ホストに配置されたVMへは、このネットワークを通じて通信できません。

## 技術要素とパケット処理

`local`は物理ネットワークへ出すためのタグやトンネルを持ちません。ホスト上のOVSが各VMの仮想NICに対応するtap portを`br-int`へ接続し、同じネットワークに属するポート間でEthernet frameを転送します。

```mermaid
flowchart LR
    subgraph HV[HV / compute host]
        subgraph VM1[VM-A]
            VNIC1[仮想NIC]
        end
        subgraph OVS[Open vSwitch]
            TAP1[VM-A tap] --> INT[br-int] --> TAP2[VM-B tap]
        end
        subgraph VM2[VM-B]
            VNIC2[仮想NIC]
        end
        VNIC1 -->|Ethernet frame| TAP1
        TAP2 --> VNIC2
    end
```

枠の中にある同じHVのVM間だけで転送します。宛先VMが別HVにあると、この経路を作れません。物理NICやunderlayへ出ず、応答パケットは逆向きに`br-int`を通ります。

## 設定

`[ml2]`の`type_drivers`に`local`を含めます。project networkの既定に指定するか、ネットワーク作成時に`provider:network_type=local`を指定して作成します。`local`型には、VLAN IDやトンネルIDの範囲、物理ネットワーク名の割り当てはありません。

## このリポジトリの2026.2構成

`local`は有効なtype driverです。[`setup-openstack-data.sh`](../../2026.2/opt/scripts/setup-openstack-data.sh)は`local-net`を`--provider-network-type local`で作成します。サブネットは`192.168.0.0/24`で、単一HV内のVM接続に使います。

この作成指定は`local`型を明示するためのものです。物理ネットワークへ接続するprovider networkを作っているわけではありません。

## 参考資料

- [ML2 configuration reference（Neutron 2026.2）](https://docs.openstack.org/neutron/2026.2/configuration/ml2-conf.html)
- [Open vSwitch agent configuration reference（Neutron 2026.2）](https://docs.openstack.org/neutron/2026.2/configuration/openvswitch-agent.html)
- [Neutronのアーキテクチャとネットワーク種別](./architecture.md)
