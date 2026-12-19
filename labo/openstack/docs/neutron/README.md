# Neutron

Neutron は OpenStack のネットワークサービスです。仮想ネットワーク、サブネット、ポート、IP アドレスを管理し、Nova が作成する仮想マシンをネットワークへ接続します。サービス間の役割は[OpenStackの構成](../architecture.md)、VM作成時の連携は[サーバー作成の流れ](../request-flow.md)、Neutronの論理構成とこのリポジトリでの実装は[アーキテクチャ](./architecture.md)を参照してください。

## Index

| Path | Description |
| --- | --- |
| [architecture.md](./architecture.md) | Neutron API、ML2、Open vSwitchとDHCPの連携、および2026.2構成を説明します。 |

## このリポジトリでの構成

このリポジトリの 2026.2 構成では、Neutron API と RPC サーバーをプライマリコンテナに置きます。プライマリ HV では Open vSwitch エージェントと DHCP エージェントを動かし、任意の HV2 では Open vSwitch エージェントを動かします。Neutron API はポート 9696 で公開されます。

ML2 は `local` と `vxlan` のネットワーク種別を扱い、テナントネットワークには VXLAN を使います。メカニズムドライバーは Open vSwitch と `l2population`、拡張ドライバーは `port_security` です。VXLAN の VNI 範囲は 1〜1000 です。Open vSwitch エージェントは各 HV のアドレスを `local_ip` に設定して VXLAN トンネルを終端し、DHCP エージェントは dnsmasq でアドレスを配布します。

初期データとして、単一 HV 向けの `local-net`（`192.168.0.0/24`）と、HV 間接続の検証にも使う VXLAN テナントネットワーク `hv-net`（`10.10.0.0/24`）を作ります。`setup-compute.sh` はプライマリ HV に各ネットワーク用のゲートウェイインターフェースと NAT を設定します。HV2 のエージェントは別のホスト名と HV アドレスを使い、コントローラー側RabbitMQとのRPCでNeutron serverから状態を受け取ります。共通のNeutron設定にはデータベースやKeystoneの設定も含まれますが、エージェントはデータベースへ直接接続しません。

この構成では `hv-net` のポートセキュリティを無効にしています。セキュリティグループの制限が適用されない検証用ネットワークのため、信頼できる環境に限定してください。設定上の `service_plugins` は空であり、ルーターなどを提供する L3 サービスプラグインは構成されていません。

## 設定と構築

設定の中心は [neutron.conf](../../2026.2/opt/neutron/neutron.conf)、[ml2_conf.ini](../../2026.2/opt/neutron/ml2_conf.ini)、[Open vSwitch エージェント設定](../../2026.2/opt/neutron/openvswitch_agent.ini)、[DHCP エージェント設定](../../2026.2/opt/neutron/dhcp_agent.ini) です。HV2 用のホスト・接続先は [neutron-hv2.conf](../../2026.2/opt/neutron/neutron-hv2.conf) と [Open vSwitch エージェント設定テンプレート](../../2026.2/opt/neutron/openvswitch_agent_hv2.ini) にあります。

[setup-neutron.sh](../../2026.2/opt/scripts/setup-neutron.sh) は Neutron の導入、DB マイグレーション、API/RPC サーバー、サービスカタログを設定します。HV のエージェントとネットワークは [setup-compute.sh](../../2026.2/opt/scripts/setup-compute.sh) と [setup-openstack-data.sh](../../2026.2/opt/scripts/setup-openstack-data.sh) が構成します。HV2 を含む全体像とネットワークの注意点は[2026.2 構成情報](../../2026.2/configuration.md)を参照してください。
