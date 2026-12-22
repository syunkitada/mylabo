# `vxlan` Network Type

`vxlan`型は、UDP上のVXLANカプセル化を使ってホスト間にオーバーレイL2ネットワークを作ります。VXLAN Network Identifier（VNI）がネットワークを識別し、各ホストのトンネル終端間でVMのL2通信を運びます。ホスト間のunderlayでトンネル通信ができ、カプセル化後のパケットを運べるMTUが必要です。

## 技術要素とパケット処理

VXLANはVMのEthernet frameをVXLAN header、UDP、外側のIP headerで包みます。24 bitのVNIがoverlay networkを識別し、IANAの既定UDP宛先portは4789です。トンネル終端（VTEP）が宛先HVでカプセル化を外し、元のframeをVMへ届けます。

```mermaid
flowchart LR
    subgraph HV_A[HV-A / compute host]
        subgraph VM_A[VM-A]
            VNIC_A[仮想NIC]
        end
        subgraph OVS_A[Open vSwitch]
            TAP_A[VM tap] --> INT_A[br-int]
            INT_A --> PT_A[patch-tun]
            PT_A --> TUN_A[br-tun / VTEP]
        end
        ROUTE_A[HV-A IP route]
        NIC_A[underlay用物理NIC<br/>この環境ではcontainer eth0]
        VNIC_A --> TAP_A
        TUN_A -->|Inner Ethernet + VXLAN VNI<br/>+ UDP dst 4789 + outer IP| ROUTE_A
        ROUTE_A --> NIC_A
    end

    IP[IP underlay]
    NIC_A --> IP

    subgraph HV_B[HV-B / compute host]
        NIC_B[underlay用物理NIC<br/>この環境ではcontainer eth0]
        ROUTE_B[HV-B IP route]
        subgraph OVS_B[Open vSwitch]
            TUN_B[br-tun / VTEP] --> PT_B[patch-int]
            PT_B --> INT_B[br-int]
            INT_B --> TAP_B[宛先VM tap]
        end
        subgraph VM_B[VM-B]
            VNIC_B[仮想NIC]
        end
        IP --> NIC_B
        NIC_B --> ROUTE_B
        ROUTE_B -->|VTEPでデカプセル化| TUN_B
        TAP_B --> VNIC_B
    end
```

応答は同じ経路を逆向きに通ります。OVSは同じHV内の宛先には`br-int`内で転送し、別HVの宛先にだけVXLAN tunnelへ流します。各HVの`local_ip`をVTEP addressとして使います。

## 設定

ML2で`vxlan`を有効にし、`[ml2_type_vxlan]`に利用するVNI範囲を設定します。Open vSwitch agentでは`tunnel_types = vxlan`と各ホストのトンネル終端アドレスを設定します。project networkの既定にVXLANを指定すると、利用者が作るネットワークにNeutronがVNIを割り当てます。ML2ではprovider network typeとしてVXLANも扱えますが、project networkのオーバーレイとして使う構成が一般的です。

## このリポジトリの2026.2構成

`vxlan`は有効で、`tenant_network_types = vxlan`によりproject networkの既定になっています。VNI範囲は1〜1000、Open vSwitch agentは`tunnel_types = vxlan`を使います。初期データの`hv-net`がVXLAN型で、プライマリHVと任意のHV2のVM間接続に使います。`l2population`を併用し、ホスト間でMAC転送先情報を配布します。

## 参考資料

- [ML2 plugin: VXLAN network type（Neutron 2026.2）](https://docs.openstack.org/neutron/2026.2/admin/config-ml2.html)
- [ML2 configuration reference（Neutron 2026.2）](https://docs.openstack.org/neutron/2026.2/configuration/ml2-conf.html)
- [このリポジトリのOpen vSwitch agent設定](../../2026.2/opt/neutron/openvswitch_agent.ini)
- [VXLAN仕様（RFC 7348）](https://www.rfc-editor.org/rfc/rfc7348.html)
- [Open vSwitch agent configuration reference（Neutron 2026.2）](https://docs.openstack.org/neutron/2026.2/configuration/openvswitch-agent.html)
