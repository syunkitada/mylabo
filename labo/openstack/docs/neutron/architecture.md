# Neutron Architecture

Neutron はネットワーク、サブネット、ポートをAPIで管理し、仮想マシンの仮想NICをネットワークへ接続するサービスです。NeutronのAPIやエージェントはネットワーク構成を保存・配布し、実際のパケット転送はコンピュートホスト上のOpen vSwitchなどが行います。[Neutronの構成要素とRPC](https://docs.openstack.org/neutron/2026.2/admin/intro-os-networking.html)

## 論理構成

| 要素 | 役割 |
| --- | --- |
| `neutron-server` API | ネットワーク、サブネット、ポートなどのREST APIを提供します。2026.2ではWSGIサーバー（このリポジトリではuWSGI）から起動します。 |
| ML2 core plugin | ネットワークの種類を扱うtype driverと、そのネットワークをホスト上で実現するmechanism driverを組み合わせます。`port_security`などのextension driverでポート属性も拡張します。 |
| Neutron database | ネットワーク、サブネット、ポート、IP割り当て、エージェント状態などの制御情報を保持します。エージェントが直接DBへ接続するのではなく、サーバーとのRPCを使います。 |
| `neutron-rpc-server` / RabbitMQ | NeutronサーバーとOVS、DHCPなどのエージェント間でRPCメッセージを中継します。RPCサーバーはAPIプロセスと別のサービスとして動かせます。 |
| Open vSwitch agent | 各コンピュートホストの仮想NICをOVSへ接続し、ML2から受け取ったネットワーク設定を反映します。VXLANネットワークではホスト間のトンネルを設定します。 |
| DHCP agent / `dnsmasq` | 担当ネットワークのDHCP応答やIPアドレス配布を行います。DHCP agentは同じホスト上のL2 agentと連携します。 |
| L3 / metadata agent | Neutron router、外部ネットワークへの経路、Floating IPなどを提供するL3 agentや、インスタンスのmetadata要求を中継するmetadata agentを追加できます。このリポジトリでは起動しません。 |
| Keystone / Policy | Keystone middlewareがAPI要求のトークンを検証し、NeutronのPolicyが要求された操作を認可します。 |
| Nova | インスタンスを起動するときにNeutron APIへポートを要求します。Neutronはポート状態や属性の変更をNovaへ通知できます。 |

ML2のtype driverはネットワークの技術的な種類やセグメントを定め、mechanism driverはその情報をOVSなどに適用します。`l2population`は単独でポートを接続する仕組みではなく、OVS mechanism driverと併用し、VXLANなどのoverlayで転送先情報を配布して不要なbroadcastを減らします。[ML2 plugin](https://docs.openstack.org/neutron/2026.2/admin/config-ml2.html)

## ポート作成から通信まで

```mermaid
flowchart LR
    User[利用者 / CLI] -->|ネットワーク・ポート要求| API[Neutron API<br/>uWSGI / ML2]
    Nova[Nova API] -->|インスタンス用ポート要求| API
    API -->|トークン検証| Keystone[Keystone]
    Keystone -->|認証結果| API
    API --> DB[(Neutron database<br/>network / subnet / port / IPAM)]
    API -->|agent RPC通知| MQ[RabbitMQ]
    RPC[neutron-rpc-server] <-->|agent RPC / 状態報告| MQ
    MQ <-->|agent RPC| OVS[各HVのOpen vSwitch agent]
    MQ <-->|agent RPC| DHCP[DHCP agent<br/>primary HVのみ]
    OVS --> Bridge[OVS br-int / br-tun]
    VM[VMの仮想NIC] <-->|データプレーン| Bridge
    Bridge <-->|VXLAN tunnel| Peer[別HVのOVS]
    DHCP --> DNS[dnsmasq in DHCP namespace]
    Bridge <-->|DHCP packets via qdhcp port| DNS
```

概略の流れは次のとおりです。

1. クライアントやNovaがNeutron APIへネットワーク、サブネット、またはインスタンス用ポートを要求します。Keystone middlewareがトークンを検証し、NeutronがPolicyと要求内容を確認します。
2. ML2がネットワーク種別とセグメントを決め、Neutronサーバーが管理情報をDBに保存します。エージェントが必要な処理はRabbitMQ上のRPCで各ホストへ通知されます。
3. 配置先ホストのOVS agentがポートを`br-int`へ接続し、VXLANの場合はホストのトンネル終端間で転送できるようにします。`l2population`はVXLANのMAC転送先情報を配布して不要なfloodingを減らし、ARP responderは学習済みの情報を使ってARP要求に応答します。
4. DHCP対象ネットワークでは、割り当てられたDHCP agent上の`dnsmasq`がVMへアドレスなどを配布します。VMの通常のパケット転送はNeutron APIを通らず、ホスト上のOVSやトンネルが担当します。

図は主要コンポーネントを示す簡略図です。RPC処理やポートbindingの細部、メッセージの順序は操作やバージョンによって異なります。Neutron APIとRPC workerは、WSGI APIとエージェント通信を担当する別プロセスとして構成できます。[Neutron server-side processes](https://docs.openstack.org/neutron/2026.2/admin/config-neutron-server-processes.html)

## このリポジトリの2026.2構成

Neutron APIと`neutron-rpc-server`はプライマリの`openstack-2026-2`コンテナで動きます。APIはuWSGI上の`neutron.wsgi.api:application`としてポート9696で待ち受け、RPCにはRabbitMQ、管理情報にはMySQLの`neutron` databaseを使います。[`neutron.conf`](../../2026.2/opt/neutron/neutron.conf)、[`uwsgi.ini`](../../2026.2/opt/neutron/uwsgi.ini)、[`setup-neutron.sh`](../../2026.2/opt/scripts/setup-neutron.sh)

ML2ではtype driverに`local`と`vxlan`、project networkの既定に`vxlan`、mechanism driverに`openvswitch`と`l2population`、extension driverに`port_security`を設定しています。VXLANのVNI範囲は1〜1000です。`flat_networks = provider`も記載されていますが、`flat`が`type_drivers`に含まれていないためflat型ネットワークは有効ではありません。設定ファイルは旧名の`tenant_network_types`を使っており、Neutron 2026.2の設定資料では`project_network_types`が新しいオプション名として案内されています。[`ml2_conf.ini`](../../2026.2/opt/neutron/ml2_conf.ini) [ML2 configuration reference](https://docs.openstack.org/neutron/2026.2/configuration/ml2-conf.html)

| ネットワーク | 設定と役割 |
| --- | --- |
| `local-net` | `local`型、`192.168.0.0/24`。単一ホスト向けです。Neutronの`local`型はホスト間の接続を提供しないため、この環境ではプライマリHV内での検証に使います。 |
| `hv-net` | project networkの既定に従うVXLAN型、`10.10.0.0/24`。プライマリHVと任意のHV2にいるVM間のL2接続に使います。VNIは設定範囲から割り当てられます。 |

プライマリHVでは[`setup-compute.sh`](../../2026.2/opt/scripts/setup-compute.sh)がOVS agentとDHCP agentを起動します。DHCP agentは`local-net`と`hv-net`の両方を担当し、`dnsmasq`を使います。任意の`openstack-2026-2-hv2`コンテナでは[`setup-hv2.sh`](../../2026.2/opt/scripts/setup-hv2.sh)がOVS agentを起動し、別の`local_ip`でVXLAN終端を設定します。両HVの`local_ip`は各コンテナの`eth0`アドレスで、VXLANはComposeのコンテナネットワークをunderlayとして使います。HV2にDHCP agentは起動しません。

Neutronの`service_plugins`は空で、Neutron L3 router serviceやNeutron L3 agentは構成されていません。代わりに、プライマリHVの`setup-compute.sh`がOVS internal interface `os-gw0` / `os-gw-hv`を作り、各サブネットのgateway IPを設定します。さらにLinux IP forwardingとiptables MASQUERADEを設定して外向き通信を行います。これはNeutron routerによる経路・NAT管理ではなく、この検証環境専用のHV内設定です。`metadata_agent.ini`は空でmetadata agentも起動しません。Novaではconfig driveを有効にしており、インスタンスへのmetadata提供はNeutron metadata agentに依存しません。[Nova設定](../../2026.2/opt/nova/nova.conf)

`setup-openstack-data.sh`は`hv-net`でport securityを無効にします。そのネットワークではセキュリティグループによる通信制限やport securityの保護が適用されないため、信頼できる検証ネットワークに限定してください。また、`local-net`は複数ホストをまたぐネットワークとして使わず、HV間通信にはVXLANの`hv-net`を使います。[2026.2構成情報](../../2026.2/configuration.md)

## 参考資料

- [OpenStack Networking overview（Neutron 2026.2）](https://docs.openstack.org/neutron/2026.2/admin/intro-os-networking.html)
- [ML2 plugin（Neutron 2026.2）](https://docs.openstack.org/neutron/2026.2/admin/config-ml2.html)
- [Neutron server-side processes（Neutron 2026.2）](https://docs.openstack.org/neutron/2026.2/admin/config-neutron-server-processes.html)
- [Agents and Services（Neutron 2026.2）](https://docs.openstack.org/neutron/2026.2/admin/config-services-agent.html)
- [ML2 configuration reference（Neutron 2026.2）](https://docs.openstack.org/neutron/2026.2/configuration/ml2-conf.html)
- [このリポジトリのNeutron設定README](./README.md)
- [Neutron server設定](../../2026.2/opt/neutron/neutron.conf)
- [ML2設定](../../2026.2/opt/neutron/ml2_conf.ini)
- [Open vSwitch agent設定](../../2026.2/opt/neutron/openvswitch_agent.ini)
- [DHCP agent設定](../../2026.2/opt/neutron/dhcp_agent.ini)
- [Neutronのセットアップスクリプト](../../2026.2/opt/scripts/setup-neutron.sh)
- [コンピュートホストのNeutron設定スクリプト](../../2026.2/opt/scripts/setup-compute.sh)
- [HV2のNeutron設定スクリプト](../../2026.2/opt/scripts/setup-hv2.sh)
- [ネットワーク作成スクリプト](../../2026.2/opt/scripts/setup-openstack-data.sh)
- [2026.2構成情報](../../2026.2/configuration.md)
