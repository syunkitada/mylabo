# `vlan` Network Type

`vlan`型は、802.1QタグでL2ネットワークを分離します。Neutronのnetworkは物理ネットワーク上のVLAN IDに対応し、同じVLANを許可したスイッチとホストの間で通信できます。VLANを使うprovider networkでは、物理ネットワーク上の機器とも同じL2セグメントで接続できます。

## 技術要素とパケット処理

IEEE 802.1QはEthernet frameに4 byteのVLAN tagを追加します。tag内の12 bitのVIDでVLANを識別し、通常使うVIDは1〜4094です。通常のVMポートではVM側はタグなしframeを使い、OVSが`br-int`の内部タグと物理回線に流すVLAN tagを対応づけます。

```mermaid
flowchart LR
    subgraph HV_A[HV-A / compute host]
        subgraph VM_A[VM-A]
            VNIC_A[仮想NIC<br/>タグなしframe]
        end
        subgraph OVS_A[Open vSwitch]
            TAP_A[VM tap] --> INT_A[br-int<br/>内部ネットワークタグ]
            INT_A --> PINT_A[int-br-provider patch]
            PINT_A --> PPHY_A[phy-br-provider patch]
            PPHY_A --> BR_A[br-provider<br/>内部タグをVID 120へ変換]
        end
        NIC_A[VLAN trunk用物理NIC]
        VNIC_A --> TAP_A
        BR_A -->|802.1Q tag / VID 120| NIC_A
    end

    SW[物理switch<br/>VLAN 120を転送]
    NIC_A --> SW

    subgraph HV_B[HV-B / compute host]
        NIC_B[VLAN trunk用物理NIC]
        subgraph OVS_B[Open vSwitch]
            BR_B[br-provider] --> PPHY_B[phy-br-provider patch]
            PPHY_B --> PINT_B[int-br-provider patch]
            PINT_B --> INT_B[br-int<br/>VID 120を内部タグへ変換]
            INT_B --> TAP_B[VM tap]
        end
        subgraph VM_B[VM-B]
            VNIC_B[仮想NIC<br/>タグなしframe]
        end
        NIC_B --> BR_B
        TAP_B --> VNIC_B
    end

    SW -->|802.1Q tag / VID 120| NIC_B
```

受信時は、NICから届いた802.1Q tagのVIDをOVSが内部タグへ対応づけ、宛先VMのtap portへ転送します。物理スイッチのtrunkでも対象VLANを許可する必要があります。図のVLAN ID 120は説明用の例です。矢印と逆向きの通信も同じVLAN経路を通ります。

## 設定

ML2で`vlan`を有効にし、`[ml2_type_vlan]`の`network_vlan_ranges`に物理ネットワーク名と利用するVLAN ID範囲を設定します。provider networkを作成するときは、物理ネットワーク名とVLAN IDを指定します。project networkとして使う場合は、Neutronが設定範囲からVLAN IDを割り当てます。

## このリポジトリの2026.2構成

`vlan`は`type_drivers`に含まれておらず、VLAN範囲や物理ネットワークへのマッピングも設定していません。この構成ではVLAN型ネットワークを作成しません。

## 参考資料

- [ML2 plugin: provider and project network types（Neutron 2026.2）](https://docs.openstack.org/neutron/2026.2/admin/config-ml2.html)
- [OpenStack Networkingのprovider networks（Neutron 2026.2）](https://docs.openstack.org/neutron/2026.2/admin/intro-os-networking.html)
- [Open vSwitch provider networkのパケット経路（Neutron 2026.2）](https://docs.openstack.org/neutron/2026.2/admin/deploy-ovs-provider.html)
- [IEEE 802.1Q VLAN IDの定義（RFC 4363）](https://www.rfc-editor.org/rfc/rfc4363.html)
