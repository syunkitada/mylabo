# Nova・Neutronとlibvirt・QEMUの関係

Computeホストでは、Novaが仮想マシンのライフサイクルを管理し、libvirt/QEMUがゲストを実行します。NeutronのOpen vSwitch agentはホストの仮想スイッチを構成します。両者は同じホスト上で連携しますが、Open vSwitch agentがQEMUを起動するわけではありません。

## ホスト上の制御経路とパケット経路

```mermaid
flowchart LR
    NovaCompute[Nova compute]
    Libvirt[libvirt API / daemon]
    QEMU[QEMU process]
    Guest[ゲストOSのvirtio-net]
    Backend[QEMU / vhost backend]
    OsVif[os-vif OVS plugin]
    Tap[ホスト側VIF / TAP]
    BrInt[Open vSwitch br-int]
    OvsAgent[neutron-openvswitch-agent]
    Neutron[Neutron server]
    OVSDB[OVSDB configuration database]
    Vswitchd[ovs-vswitchd / OpenFlow switch]
    Datapath[Kernel or userspace datapath]

    NovaCompute -->|domainの作成・操作| Libvirt
    Libvirt -->|QEMUを起動・管理| QEMU
    NovaCompute -->|VIFをplug / unplug| OsVif
    OsVif -->|ホスト側interfaceを接続| Tap
    Guest --> Backend
    Backend --> Tap
    Tap --> BrInt
    Neutron <-->|port情報・通知| OvsAgent
    OvsAgent -->|bridge・port設定| OVSDB
    OvsAgent -->|OpenFlow flowを設定| Vswitchd
    OVSDB -->|構成を提供| Vswitchd
    BrInt --> Datapath
    Vswitchd -->|flowを反映| Datapath
```

図は一般的なOpen vSwitch構成の役割を示します。VIF種別やbackendによってホスト側の接続点は変わり、TAPではなくvhost-user socketやSR-IOV VFを使う構成もあります。

## 各コンポーネントの役割

- **Nova compute**は、配置されたインスタンスの構築を受け持ちます。virt driverとしてlibvirt driverを使い、domainやゲストデバイスを作成・管理します。
- **libvirt**は、Novaから受けたdomain設定をQEMUに反映します。QEMU processはゲストCPUと仮想デバイスを提供し、必要ならKVMでCPU実行を加速します。
- **Neutron server**は、ネットワーク、port、MACアドレス、固定IP、security groupなどの論理状態を管理します。
- **neutron-openvswitch-agent**は、Neutronのport情報をもとにホストのOpen vSwitch bridgeやflowを設定します。OVSDBはbridgeやportなどの構成を保持し、`ovs-vswitchd`がその構成とOpenFlow flowを反映します。VMのpacketを転送するのはagent processではなく、kernelまたはuserspaceのOVS datapathです。
- **os-vif**は、Nova側から仮想interfaceをホストへ接続・切断するための共通ライブラリーです。OVS pluginのVIF種別には、OVS bridgeに直接接続するもの、TAPを経由するもの、vhost-userを使うものがあります。

一般的なTAP構成では、ゲストの`virtio-net`がQEMUまたはvhost backendを通じてホスト側TAPへ送受信し、そのTAPが`br-int`などのOVS bridgeに接続されます。Neutron OVS agentはbridge、port、flowを整え、Nova/libvirtはQEMU側のゲストNICとホストVIFを結びます。

## このリポジトリの構成

- [Nova compute設定](../../2026.2/opt/nova/nova-compute.conf)は`compute_driver = libvirt.LibvirtDriver`、`virt_type = qemu`です。現在の定義ではQEMUの`qemu` domainを選びます。
- [ML2設定](../../2026.2/opt/neutron/ml2_conf.ini)は`type_drivers = local,vxlan`、`tenant_network_types = vxlan`、`mechanism_drivers = openvswitch,l2population`、`extension_drivers = port_security`を指定します。[Open vSwitch agent設定](../../2026.2/opt/neutron/openvswitch_agent.ini)は`local_ip`、VXLAN、`l2_population`、ARP responderを設定し、セットアップスクリプトが`__HV_IP__`を各HVのアドレスへ置き換えます。
- [setup-compute.sh](../../2026.2/opt/scripts/setup-compute.sh)は、同じコンテナで`neutron-openvswitch-agent`と`nova-compute`を起動します。

## 参考資料

- [Nova 2026.2: Hypervisors](https://docs.openstack.org/nova/2026.2/admin/configuration/hypervisors.html)
- [Neutron 2026.2: Compute node with Open vSwitch](https://docs.openstack.org/neutron/2026.2/install/compute-install-option2-rdo.html)
- [os-vif 2026.2: Open vSwitch plugin](https://docs.openstack.org/os-vif/2026.2/user/plugins/ovs.html)
- [libvirt: QEMU/KVM hypervisor driver](https://libvirt.org/drvqemu.html)
- [virtioの仕組み](./virtio.md)
