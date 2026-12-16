# セットアップスクリプト

Makefileから順番に呼び出され、コンテナ内でデータベース、メッセージング、OpenStackサービスと初期リソースを構築します。OpenStackサービスとrequirementsのソースは、ホスト上で `mygit sync` したリポジトリを `/opt/osrepos/` から読み込みます。

## Index

| Path | Description |
| --- | --- |
| [clean-db.sh](clean-db.sh) | OpenStack用データベースを削除します。 |
| [setup-common.sh](setup-common.sh) | mygit管理のrequirementsを使い、共通Python仮想環境とOpenStack CLIをインストールします。 |
| [setup-compute.sh](setup-compute.sh) | Neutron Open vSwitch/DHCPエージェント、ローカルネットワークのゲートウェイ/NAT、Novaコンピュートを起動します。 |
| [setup-db.sh](setup-db.sh) | MariaDBを起動し、OpenStack用データベースを作成します。 |
| [setup-glance.sh](setup-glance.sh) | mygit管理のGlanceをインストールし、APIとサービスカタログを構成します。 |
| [setup-keystone.sh](setup-keystone.sh) | mygit管理のKeystoneをインストールし、管理者とサービスユーザーを構成します。 |
| [setup-memcached.sh](setup-memcached.sh) | Memcachedをインストールして起動します。 |
| [setup-neutron.sh](setup-neutron.sh) | mygit管理のNeutronをインストールし、データベース、API、RPC、カタログを構成します。 |
| [setup-nova.sh](setup-nova.sh) | mygit管理のNovaをインストールし、データベース、API、スケジューラー、コンダクターを構成します。 |
| [setup-openstack-data.sh](setup-openstack-data.sh) | CirrOSイメージ、フレーバー、DNSを設定したローカルネットワークを作成します。 |
| [setup-placement.sh](setup-placement.sh) | mygit管理のPlacementをインストールし、APIとサービスカタログを構成します。 |
| [setup-rabbitmq.sh](setup-rabbitmq.sh) | RabbitMQをインストールし、サービス用のユーザーと仮想ホストを作成します。 |
