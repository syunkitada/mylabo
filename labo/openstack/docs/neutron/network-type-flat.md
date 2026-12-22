# `flat` Network Type

`flat`型は、VLANタグを付けずに既存の物理L2ネットワークへ接続するネットワークです。同じ物理ネットワークに接続したVMや物理機器は、同じL2ブロードキャストドメインを共有します。

## 技術要素とパケット処理

VMは通常のEthernet frameを送ります。OVSは`br-int`でネットワークを識別する内部タグを付け、`int-br-provider`と`phy-br-provider`のpatch portを通してprovider bridgeへ渡します。provider bridgeは内部タグを外し、物理NICからタグなしのframeを送信します。物理ネットワークから届いたframeは同じ経路を逆向きに進み、`br-int`で該当ネットワークへ分類されて宛先VMへ届きます。

```mermaid
flowchart LR
    subgraph HV_A[HV-A / compute host]
        subgraph VM_A[VM-A]
            VNIC_A[仮想NIC]
        end
        subgraph OVS_A[Open vSwitch]
            TAP_A[VM tap] --> INT_A[br-int<br/>内部ネットワークタグ]
            INT_A --> PINT_A[int-br-provider patch]
            PINT_A -->|patch link| PPHY_A[phy-br-provider patch]
            PPHY_A --> BR_A[br-provider<br/>内部タグを除去]
        end
        NIC_A[provider用物理NIC]
        VNIC_A --> TAP_A
        BR_A -->|タグなしEthernet| NIC_A
    end

    L2[物理L2ネットワーク / switch]
    NIC_A --> L2

    subgraph HV_B[HV-B / compute host]
        NIC_B[provider用物理NIC]
        subgraph OVS_B[Open vSwitch]
            BR_B[br-provider] --> PPHY_B[phy-br-provider patch]
            PPHY_B -->|patch link| PINT_B[int-br-provider patch]
            PINT_B --> INT_B[br-int<br/>内部ネットワークタグを付与]
            INT_B --> TAP_B[VM tap]
        end
        subgraph VM_B[VM-B]
            VNIC_B[仮想NIC]
        end
        NIC_B --> BR_B
        TAP_B --> VNIC_B
    end

    L2 --> NIC_B
```

`bridge_mappings = provider:br-provider`のように、各HVでNeutronの物理ネットワーク名をOVS provider bridgeへ結びます。矢印はVM-AからVM-Bへの送信方向です。物理ネットワークからVMへの通信も、HV-Bで同じ経路を逆向きに通ります。

## 設定

ML2で`flat`を有効にし、`[ml2_type_flat]`の`flat_networks`に物理ネットワーク名を登録します。さらに、Open vSwitchなどのmechanism driver側で、その物理ネットワーク名をホスト上のブリッジやNICへ対応づけます。NeutronのML2ではflat型はprovider networkとして使い、通常のproject network用セグメントとして割り当てることはできません。

## このリポジトリの2026.2構成

設定には`flat_networks = provider`がありますが、[`ml2_conf.ini`](../../2026.2/opt/neutron/ml2_conf.ini)の`type_drivers`に`flat`がありません。また、Open vSwitch agentにも物理ネットワークの`bridge_mappings`は設定されていません。そのため、flat型provider networkは有効ではなく、初期データにも作成していません。

## 参考資料

- [ML2 plugin: provider network types（Neutron 2026.2）](https://docs.openstack.org/neutron/2026.2/admin/config-ml2.html)
- [OpenStack Networkingのprovider networks（Neutron 2026.2）](https://docs.openstack.org/neutron/2026.2/admin/intro-os-networking.html)
- [Open vSwitch provider networkのパケット経路（Neutron 2026.2）](https://docs.openstack.org/neutron/2026.2/admin/deploy-ovs-provider.html)
