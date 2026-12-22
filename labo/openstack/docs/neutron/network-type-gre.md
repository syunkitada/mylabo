# `gre` Network Type

`gre`型は、GREカプセル化でホスト間にオーバーレイネットワークを作ります。ネットワークごとにトンネルIDを割り当てるため、物理ネットワーク上の同じIP基盤を使いながらL2ネットワークを分離できます。GREトンネルを終端するホスト間で、トンネル用IP通信ができる必要があります。

## 技術要素とパケット処理

GRE（Generic Routing Encapsulation）は、内側のパケットをGRE headerで包み、さらに外側のIP headerでトンネル相手へ運ぶ方式です。IPv4でGREを運ぶときはIP protocol number 47を使い、UDPやTCPのport番号は使いません。NeutronはGRE Key拡張のtunnel IDでoverlay networkを識別します。

```mermaid
flowchart LR
    subgraph HV_A[HV-A / compute host]
        subgraph VM_A[VM-A]
            VNIC_A[仮想NIC]
        end
        subgraph OVS_A[Open vSwitch]
            TAP_A[VM tap] --> INT_A[br-int]
            INT_A --> PT_A[patch-tun]
            PT_A --> TUN_A[br-tun / GRE tunnel endpoint]
        end
        ROUTE_A[HV-A IP route]
        NIC_A[underlay用物理NIC]
        VNIC_A --> TAP_A
        TUN_A -->|外側IP + GRE / tunnel ID| ROUTE_A
        ROUTE_A -->|IPv4 protocol 47| NIC_A
    end

    IP[IP underlay<br/>GRE protocol 47を転送]
    NIC_A --> IP

    subgraph HV_B[HV-B / compute host]
        NIC_B[underlay用物理NIC]
        ROUTE_B[HV-B IP route]
        subgraph OVS_B[Open vSwitch]
            TUN_B[br-tun / GRE tunnel endpoint] --> PT_B[patch-int]
            PT_B --> INT_B[br-int]
            INT_B --> TAP_B[宛先VM tap]
        end
        subgraph VM_B[VM-B]
            VNIC_B[仮想NIC]
        end
        NIC_B --> ROUTE_B
        ROUTE_B -->|GREを終端| TUN_B
        TAP_B --> VNIC_B
    end

    IP --> NIC_B
```

受信HVの`br-tun`がGREと外側IP headerを取り除き、内側のEthernet frameを宛先VMへ転送します。underlay上の経路やファイアウォールがIP protocol 47を通す必要があります。同一HV内のVM間通信は`br-int`内で完結し、応答は別HV間なら同じGRE tunnelを逆向きに通ります。

## 設定

ML2で`gre`を有効にし、project networkに使う場合は`[ml2_type_gre]`でトンネルID範囲を設定します。Open vSwitchを使う場合はagentの`tunnel_types`に`gre`を指定し、各ホストのトンネル終端アドレスを設定します。Neutron 2026.2のML2資料では、GREはprovider network typeとしても記載されています。

## このリポジトリの2026.2構成

`gre`は`type_drivers`に含まれず、Open vSwitch agentの`tunnel_types`も`vxlan`のみです。この構成ではGRE networkを作成しません。

## 参考資料

- [ML2 plugin: network type drivers（Neutron 2026.2）](https://docs.openstack.org/neutron/2026.2/admin/config-ml2.html)
- [ML2 configuration reference（Neutron 2026.2）](https://docs.openstack.org/neutron/2026.2/configuration/ml2-conf.html)
- [GREカプセル化仕様（RFC 2784）](https://www.rfc-editor.org/rfc/rfc2784.html)
- [GRE Key / Sequence Number拡張（RFC 2890）](https://www.rfc-editor.org/rfc/rfc2890.html)
- [Open vSwitch agent configuration reference（Neutron 2026.2）](https://docs.openstack.org/neutron/2026.2/configuration/openvswitch-agent.html)
