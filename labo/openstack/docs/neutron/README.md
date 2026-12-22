# Neutron

Neutron は OpenStack のネットワークサービスです。仮想ネットワーク、サブネット、ポート、IP アドレスを管理し、Nova が作成する仮想マシンをネットワークへ接続します。サービス間の役割は[OpenStackの構成](../architecture.md)、VM作成時の連携は[サーバー作成の流れ](../request-flow.md)、このリポジトリの構成は[アーキテクチャ](./architecture.md)、ML2/OVNの仕組みは[OVN](./ovn.md)を参照してください。

以下の6ページは、ML2のnetwork type driverを個別に説明します。`provider network`と`project network`はネットワークの提供形態を表し、network typeとは別の分類です。Neutron 2026.2のML2資料はprovider network typesとしてflat、VLAN、GRE、VXLANを説明しています。GeneveはML2のtype driverとOVS/OVN対応表に含まれますが、同資料のprovider network type一覧には含まれていません。[ML2 plugin](https://docs.openstack.org/neutron/2026.2/admin/config-ml2.html)

network typeの各図は、パケットをどの要素が処理するかを示すML2/Open vSwitch構成例です。枠はHV、VM、Open vSwitchの境界を示し、VMの仮想NICとHVの物理NICを区別します。OVNではホスト上の実装経路が異なり、詳細は[OVN](./ovn.md)に記載します。

## Index

| Path | Description |
| --- | --- |
| [architecture.md](./architecture.md) | Neutron API、ML2、Open vSwitchとDHCPの連携、および2026.2構成を説明します。 |
| [ovn.md](./ovn.md) | ML2/OVNの構成要素、設定配布、パケット経路とGeneveの関係を説明します。 |
| [network-type-local.md](./network-type-local.md) | `local`型のホスト内転送とパケット経路を説明します。 |
| [network-type-flat.md](./network-type-flat.md) | `flat`型のタグなし物理ネットワークとOVSの経路を説明します。 |
| [network-type-vlan.md](./network-type-vlan.md) | 802.1Q VLANの仕組みとOVSのタグ変換を説明します。 |
| [network-type-gre.md](./network-type-gre.md) | GREのカプセル化とトンネル経路を説明します。 |
| [network-type-vxlan.md](./network-type-vxlan.md) | VXLANのVNI、UDPカプセル化とパケット経路を説明します。 |
| [network-type-geneve.md](./network-type-geneve.md) | GeneveのVNI、拡張optionとパケット経路を説明します。 |

## このリポジトリでの構成

このリポジトリの 2026.2 構成では、Neutron API と RPC サーバーをプライマリコンテナに置きます。プライマリ HV では Open vSwitch エージェントと DHCP エージェントを動かし、任意の HV2 では Open vSwitch エージェントを動かします。Neutron API はポート 9696 で公開されます。

ML2 は `local` と `vxlan` のネットワーク種別を扱い、テナントネットワークには VXLAN を使います。メカニズムドライバーは Open vSwitch と `l2population`、拡張ドライバーは `port_security` です。VXLAN の VNI 範囲は 1〜1000 です。Open vSwitch エージェントは各 HV のアドレスを `local_ip` に設定して VXLAN トンネルを終端し、DHCP エージェントは dnsmasq でアドレスを配布します。`flat_networks = provider` も設定されていますが、`flat` は `type_drivers` に含まれないため、この構成ではflat型を有効にしていません。

初期データとして、単一 HV 向けの `local-net`（`192.168.0.0/24`）と、HV 間接続の検証にも使う VXLAN テナントネットワーク `hv-net`（`10.10.0.0/24`）を作ります。`setup-compute.sh` はプライマリ HV に各ネットワーク用のゲートウェイインターフェースと NAT を設定します。HV2 のエージェントは別のホスト名と HV アドレスを使い、コントローラー側RabbitMQとのRPCでNeutron serverから状態を受け取ります。共通のNeutron設定にはデータベースやKeystoneの設定も含まれますが、エージェントはデータベースへ直接接続しません。

この構成では `hv-net` のポートセキュリティを無効にしています。セキュリティグループの制限が適用されない検証用ネットワークのため、信頼できる環境に限定してください。設定上の `service_plugins` は空であり、ルーターなどを提供する L3 サービスプラグインは構成されていません。

## 設定と構築

設定の中心は [neutron.conf](../../2026.2/opt/neutron/neutron.conf)、[ml2_conf.ini](../../2026.2/opt/neutron/ml2_conf.ini)、[Open vSwitch エージェント設定](../../2026.2/opt/neutron/openvswitch_agent.ini)、[DHCP エージェント設定](../../2026.2/opt/neutron/dhcp_agent.ini) です。HV2 用のホスト・接続先は [neutron-hv2.conf](../../2026.2/opt/neutron/neutron-hv2.conf) と [Open vSwitch エージェント設定テンプレート](../../2026.2/opt/neutron/openvswitch_agent_hv2.ini) にあります。

[setup-neutron.sh](../../2026.2/opt/scripts/setup-neutron.sh) は Neutron の導入、DB マイグレーション、API/RPC サーバー、サービスカタログを設定します。HV のエージェントとネットワークは [setup-compute.sh](../../2026.2/opt/scripts/setup-compute.sh) と [setup-openstack-data.sh](../../2026.2/opt/scripts/setup-openstack-data.sh) が構成します。HV2 を含む全体像とネットワークの注意点は[2026.2 構成情報](../../2026.2/configuration.md)を参照してください。
