# Neutron設定

Neutron API、ML2、Open vSwitchエージェントと追加Python依存パッケージの設定です。

## Index

| Path | Description |
| --- | --- |
| [dhcp_agent.ini](dhcp_agent.ini) | DHCPエージェントを設定します。 |
| [metadata_agent.ini](metadata_agent.ini) | メタデータエージェントを設定します。 |
| [ml2_conf.ini](ml2_conf.ini) | ML2プラグイン、ローカルネットワーク、VXLANオーバーレイを設定します。 |
| [neutron.conf](neutron.conf) | Neutron API、メッセージング、認証、データベースを設定します。 |
| [openvswitch_agent.ini](openvswitch_agent.ini) | Open vSwitchエージェントを設定します。 |
| [openvswitch_agent_hv2.ini](openvswitch_agent_hv2.ini) | HV2のVXLANトンネルIPを設定するテンプレートです。 |
| [neutron-hv2.conf](neutron-hv2.conf) | HV2のメッセージング先、認証先、エージェント名を設定します。 |
| [requirements.txt](requirements.txt) | Neutron用の追加Python依存パッケージです。 |
| [rootwrap.conf](rootwrap.conf) | Neutron rootwrapを設定します。 |
| [uwsgi.ini](uwsgi.ini) | Neutron APIのuWSGI起動設定です。 |
