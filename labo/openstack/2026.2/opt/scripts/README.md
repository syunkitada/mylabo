# セットアップスクリプト

Makefileから順番に呼び出され、コンテナ内でデータベース、メッセージング、OpenStackサービスと初期リソースを構築します。

## Index

| Path | Description |
| --- | --- |
| [clean-db.sh](clean-db.sh) | OpenStack用データベースを削除します。 |
| [setup-common.sh](setup-common.sh) | 共通Python仮想環境とOpenStack CLIをインストールします。 |
| [setup-compute.sh](setup-compute.sh) | Neutron Open vSwitchエージェントとNovaコンピュートを起動します。 |
| [setup-db.sh](setup-db.sh) | MariaDBを起動し、OpenStack用データベースを作成します。 |
| [setup-glance.sh](setup-glance.sh) | Glanceをインストールし、APIとサービスカタログを構成します。 |
| [setup-keystone.sh](setup-keystone.sh) | Keystoneをインストールし、管理者とサービスユーザーを構成します。 |
| [setup-memcached.sh](setup-memcached.sh) | Memcachedをインストールして起動します。 |
| [setup-neutron.sh](setup-neutron.sh) | Neutronをインストールし、データベース、API、RPC、カタログを構成します。 |
| [setup-nova.sh](setup-nova.sh) | Novaをインストールし、データベース、API、スケジューラー、コンダクターを構成します。 |
| [setup-openstack-data.sh](setup-openstack-data.sh) | CirrOSイメージ、フレーバー、ローカルネットワークを作成します。 |
| [setup-placement.sh](setup-placement.sh) | Placementをインストールし、APIとサービスカタログを構成します。 |
| [setup-rabbitmq.sh](setup-rabbitmq.sh) | RabbitMQをインストールし、サービス用のユーザーと仮想ホストを作成します。 |
