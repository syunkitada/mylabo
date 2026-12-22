# OVN

OVN（Open Virtual Network）は、複数ホスト上のOpen vSwitch（OVS）を制御し、論理スイッチや論理ルーターなどの仮想ネットワークを実現するシステムです。OpenStackではNeutronのML2/OVN mechanism driverがNeutronのネットワーク設定をOVNへ渡します。[OVN OpenStack tutorial](https://docs.ovn.org/en/stable/tutorials/ovn-openstack.html) [Neutron OVN installation](https://docs.openstack.org/neutron/latest/install/ovn/manual_install.html)

## 構成要素

```mermaid
flowchart TB
    subgraph CONTROL[制御プレーン：各サービスの物理配置は構成による]
        API[neutron-server<br/>ML2/OVN driver]
        NB[(Northbound DB)]
        NORTHD[ovn-northd]
        SB[(Southbound DB)]
        API -->|論理ネットワーク設定| NB
        NB --> NORTHD
        NORTHD -->|論理フロー・chassis情報| SB
    end

    subgraph DATAPLANE[データプレーン：OVN chassis]
        subgraph COMPUTE_A[Compute chassis A]
            VM_A[VM-A]
            OC_A[ovn-controller]
            OVS_A[OVS datapath<br/>br-int / logical flows]
            VM_A <-->|仮想NIC / tap| OVS_A
            OC_A -->|OpenFlow設定| OVS_A
        end

        subgraph COMPUTE_B[Compute chassis B]
            VM_B[VM-B]
            OC_B[ovn-controller]
            OVS_B[OVS datapath<br/>br-int / logical flows]
            VM_B <-->|仮想NIC / tap| OVS_B
            OC_B -->|OpenFlow設定| OVS_B
        end

        subgraph GATEWAY[Gateway chassis：専用またはcomputeと兼用]
            OC_G[ovn-controller]
            OVS_G[OVS datapath<br/>br-int / logical flows]
            BR_EX[provider bridge<br/>bridge mapping]
            NIC_G[外部ネットワーク用NIC]
            OC_G -->|OpenFlow設定| OVS_G
            OVS_G -->|localnet / provider network| BR_EX
            BR_EX --> NIC_G
        end
    end

    UNDERLAY[物理IP underlay network]
    PHYSNET[外部 / provider network<br/>物理スイッチ・ルーター]

    SB -.->|制御情報| OC_A
    SB -.->|制御情報| OC_B
    SB -.->|制御情報| OC_G

    OVS_A <-->|Geneve endpoint / TEP IP| UNDERLAY
    OVS_B <-->|Geneve endpoint / TEP IP| UNDERLAY
    OVS_G <-->|Geneve endpoint / TEP IP| UNDERLAY
    NIC_G <-->|物理ネットワーク| PHYSNET
```

実線はパケットの経路、破線は制御情報の配布を表します。Compute chassis AとBは同じIP underlayに接続し、両者のeast-west通信をGeneveトンネルで運びます。外部向け通信で集中処理が必要な場合は、compute chassisからgateway chassisへも同じunderlay上のGeneveトンネルを使い、gateway chassisから物理ネットワークへ出します。

図は役割を分けて示した構成例です。Neutron server、OVN DB、`ovn-northd`を同じノードに置くか分離するかはデプロイ構成によります。gateway chassisは専用ノードにすることも、compute chassisと兼用することもできます。[Neutron OVN manual installation](https://docs.openstack.org/neutron/latest/install/ovn/manual_install.html)

| 要素 | 役割 |
| --- | --- |
| Neutron ML2/OVN driver | Neutron APIで作成されたネットワーク、ポート、ルーターなどをOVNの論理ネットワーク設定に反映します。 |
| Northbound DB（NB DB） | 論理スイッチ、論理ルーター、ACLなど、管理者が扱うネットワーク構成を保持します。 |
| `ovn-northd` | NB DBの論理設定を、各ホストが使う論理フローへ変換してSouthbound DBに反映します。 |
| Southbound DB（SB DB） | 論理フロー、ホストの情報、論理ポートとホストの対応などを保持します。 |
| `ovn-controller` | 各計算ノードやゲートウェイノード（OVNのchassis）で動作します。SB DBを読み、担当する論理フローをローカルOVSのOpenFlowフローとして設定します。 |
| OVS datapath | VMの仮想NICを接続し、設定されたフローに従ってパケットを転送します。 |

NB DBとSB DBはOVSDBを使います。ネットワーク設定はNeutronからNB DB、`ovn-northd`、SB DBを経て各chassisへ配布されます。データプレーンのパケットは通常Neutron APIやデータベースを経由せず、各ホストのOVSが転送します。[OVN architecture](https://docs.ovn.org/en/stable/tutorials/ovn-openstack.html)

## パケットの経路

- 同じホスト上のVM間通信は、そのホストのOVS内で転送します。
- 別ホスト上のVMへの通信は、送信側OVSがGeneveでカプセル化し、IP underlayを通して宛先ホストへ送ります。宛先OVSがカプセル化を外してVMへ転送します。
- 論理ルーターはOVNの論理フローとして実装され、ルーティング処理を計算ノードに分散できます。外部ネットワークとの通信はゲートウェイchassisなどを通ります。具体的な経路はSNATやFloating IP、gateway chassisの設定で変わります。

OVNの論理ネットワークには論理スイッチとルーターのほか、ACLやDHCPなどの機能も設定できます。これらはNeutronから設定され、OVNが各OVS上のフローとして実装します。[Neutron ML2/OVN guide](https://docs.openstack.org/neutron/latest/admin/ovn/index.html)

## ML2/OVSとの違い

ML2/OVS構成では、Open vSwitch agentやDHCP agent、構成によってはL3 agentなどのNeutron agentが、Neutron serverとのRPCを使ってホストごとの設定を行います。ML2/OVNでは、Neutronの論理設定をOVNのNB/SB DB経由で配布し、各ホストの`ovn-controller`がローカルOVSを設定します。VMのパケット転送を行うのはどちらもホスト上のOVSです。[Neutron OVN FAQ（2026.2）](https://docs.openstack.org/neutron/2026.2/ovn/faq/index.html)

| 観点 | ML2/OVS | ML2/OVN |
| --- | --- | --- |
| ホストへの設定配布 | Neutron RPCと各種agent | OVN DBと`ovn-controller` |
| 論理ネットワークの実装 | Neutron agentがOVSやnetwork namespaceを設定 | `ovn-northd`が論理フローを作り、`ovn-controller`がOVSに設定 |
| パケット転送 | ホスト上のOVSなど | ホスト上のOVS datapath |
| overlayの例 | このリポジトリではVXLAN | Neutron OVNの標準的な構成例ではGeneve |

## GeneveとVXLAN

OVNのNeutron設定例ではGeneveをproject networkのtypeとして指定し、`ovn-controller`もGeneveを有効にします。OVNではVTEP gatewayを使う場合にVXLANも有効にします。[Neutron OVN manual installation](https://docs.openstack.org/neutron/latest/install/ovn/manual_install.html)

GeneveとVXLANはパケットを運ぶカプセル化方式であり、OVNはその上で論理スイッチやルーターを制御する仕組みです。GeneveのVNIもVXLANと同じ24ビットですが、Geneveには可変長のoption領域があります。実際に使うトンネル種別は、OVNの設定、ホストのソフトウェア、NICの対応状況に合わせます。[Geneve仕様（RFC 8926）](https://www.rfc-editor.org/rfc/rfc8926.html) [VXLAN仕様（RFC 7348）](https://www.rfc-editor.org/rfc/rfc7348.html)

## このリポジトリの構成

このリポジトリの2026.2構成はML2/OVNではなく、ML2/OVSとVXLANを使います。`ml2_conf.ini`では`mechanism_drivers = openvswitch,l2population`、`type_drivers = local,vxlan`を設定しています。OVNのNB/SB DB、`ovn-northd`、`ovn-controller`はこの構成では起動しません。[ML2設定](../../2026.2/opt/neutron/ml2_conf.ini) [OVS agent設定](../../2026.2/opt/neutron/openvswitch_agent.ini) [Neutron architecture](./architecture.md)

## 参考資料

- [OVN OpenStack tutorial](https://docs.ovn.org/en/stable/tutorials/ovn-openstack.html)
- [Neutron OVN administration guide](https://docs.openstack.org/neutron/latest/admin/ovn/index.html)
- [Neutron OVN manual installation](https://docs.openstack.org/neutron/latest/install/ovn/manual_install.html)
- [Neutron ML2/OVN FAQ（2026.2）](https://docs.openstack.org/neutron/2026.2/ovn/faq/index.html)
- [Geneve仕様（RFC 8926）](https://www.rfc-editor.org/rfc/rfc8926.html)
- [VXLAN仕様（RFC 7348）](https://www.rfc-editor.org/rfc/rfc7348.html)
