# `geneve` Network Type

`geneve`型は、Geneveカプセル化を使うオーバーレイL2ネットワークです。VXLANと同様にVNIでネットワークを分離し、Geneveヘッダーのオプション領域で拡張情報を運べます。Neutron 2026.2のML2ではOpen vSwitchとOVNの両方がGeneveを扱えます。利用時はトンネル終端間の接続性と、Geneveのヘッダーを含めたMTUを考慮します。

Neutron 2026.2のML2資料ではGeneveはnetwork type driverとして定義されていますが、provider network typesの一覧には含まれていません。このページではproject networkのoverlay種別として説明します。

## 技術要素とパケット処理

GeneveはVMのEthernet frameをGeneve header、UDP、外側のIP headerで包みます。24 bitのVNIでoverlay networkを識別し、UDPの既定宛先portは6081です。Geneve headerには可変長のoptionを追加でき、トンネル終端がオプションの種類に応じて処理します。VXLANと同じく、別HVの宛先へ送るときにだけunderlayを通るトンネルを使います。

```mermaid
flowchart LR
    subgraph HV_A[HV-A / compute host]
        subgraph VM_A[VM-A]
            VNIC_A[仮想NIC]
        end
        subgraph OVS_A[Open vSwitch]
            TAP_A[VM tap] --> INT_A[br-int]
            INT_A --> PT_A[patch-tun]
            PT_A --> TUN_A[br-tun / Geneve endpoint]
        end
        ROUTE_A[HV-A IP route]
        NIC_A[underlay用物理NIC]
        VNIC_A --> TAP_A
        TUN_A -->|Inner Ethernet + VNI / options<br/>+ UDP dst 6081 + outer IP| ROUTE_A
        ROUTE_A --> NIC_A
    end

    IP[IP underlay]
    NIC_A --> IP

    subgraph HV_B[HV-B / compute host]
        NIC_B[underlay用物理NIC]
        ROUTE_B[HV-B IP route]
        subgraph OVS_B[Open vSwitch]
            TUN_B[br-tun / Geneve endpoint] --> PT_B[patch-int]
            PT_B --> INT_B[br-int]
            INT_B --> TAP_B[宛先VM tap]
        end
        subgraph VM_B[VM-B]
            VNIC_B[仮想NIC]
        end
        NIC_B --> ROUTE_B
        ROUTE_B -->|Geneveを終端| TUN_B
        TAP_B --> VNIC_B
    end

    IP --> NIC_B
```

宛先HVで外側IP、UDP、Geneve headerを取り除き、内側のEthernet frameをVMへ渡します。header optionの分だけpacket sizeが増えるため、Geneveの最大header sizeとMTUを合わせます。同一HV内のVM間通信は`br-int`内で完結し、応答は逆向きに処理します。

## 設定

ML2で`geneve`を有効にし、`[ml2_type_geneve]`の`vni_ranges`に利用範囲を設定します。Open vSwitch agentで使う場合は`tunnel_types`に`geneve`と各ホストのトンネル終端アドレスを設定します。OVNではGeneveがネットワーク間のカプセル化に使われます。

## このリポジトリの2026.2構成

`geneve`は`type_drivers`に含まれておらず、Open vSwitch agentの`tunnel_types`も`vxlan`のみです。この構成ではGeneve networkを作成しません。

## 参考資料

- [ML2 plugin support matrix（Neutron 2026.2）](https://docs.openstack.org/neutron/2026.2/admin/config-ml2.html)
- [ML2 configuration reference（Neutron 2026.2）](https://docs.openstack.org/neutron/2026.2/configuration/ml2-conf.html)
- [Geneve仕様（RFC 8926）](https://www.rfc-editor.org/rfc/rfc8926.html)
- [Open vSwitch agent configuration reference（Neutron 2026.2）](https://docs.openstack.org/neutron/2026.2/configuration/openvswitch-agent.html)
