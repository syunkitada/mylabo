# セットアップスクリプト

Makefileから順番に呼び出され、コンテナ内でデータベース、メッセージング、OpenStackサービスと初期リソースを構築します。OpenStackサービスとrequirementsのソースは、ホスト上で `mygit sync` したリポジトリを `/opt/osrepos/` から読み込みます。

## Index

| Path | Description |
| --- | --- |
| [clean-db.sh](clean-db.sh) | OpenStack用データベースを削除します。 |
| [setup-common.sh](setup-common.sh) | mygit管理のrequirementsを使い、共通Python仮想環境とOpenStack CLIをインストールします。 |
| [setup-cinder-compute.sh](setup-cinder-compute.sh) | 各HVへNFSクライアントを導入し、NovaのCinderサービス認証/NFS設定とlibvirtのマウント名前空間設定を反映します。 |
| [setup-compute.sh](setup-compute.sh) | Neutron Open vSwitch/DHCPエージェント、local-netとhv-netのゲートウェイ/NAT、TCP移行待受、NFSクライアントを含むNovaコンピュートを起動します。 |
| [setup-cinder.sh](setup-cinder.sh) | mygit管理のCinderを導入し、NFSv4共有、データベース、API、スケジューラー、ボリュームサービス、サービスカタログを構成します。 |
| [setup-db.sh](setup-db.sh) | MariaDBを起動し、OpenStack用データベースを作成します。 |
| [setup-glance.sh](setup-glance.sh) | mygit管理のGlanceをインストールし、APIとサービスカタログを構成します。 |
| [setup-hv2-endpoints.sh](setup-hv2-endpoints.sh) | HV間通信に使うサービスカタログとNova cellの接続先をCompose内の名前に更新します。 |
| [setup-hv2.sh](setup-hv2.sh) | 2台目HVコンテナにNova compute、Neutron OVS agent、libvirtを構築します。 |
| [setup-keystone.sh](setup-keystone.sh) | mygit管理のKeystoneをインストールし、管理者とサービスユーザーを構成します。 |
| [setup-memcached.sh](setup-memcached.sh) | Memcachedをインストールして起動します。 |
| [setup-neutron.sh](setup-neutron.sh) | mygit管理のNeutronをインストールし、データベース、API、RPC、カタログを構成します。 |
| [setup-nova.sh](setup-nova.sh) | mygit管理のNovaをインストールし、データベース、API、スケジューラー、コンダクターを構成します。 |
| [setup-openstack-data.sh](setup-openstack-data.sh) | CirrOSイメージ、フレーバー、local-net、VXLAN tenant networkのhv-net、疎通用ICMPとホストからのSSHルールを作成します。 |
| [setup-placement.sh](setup-placement.sh) | mygit管理のPlacementをインストールし、APIとサービスカタログを構成します。 |
| [setup-rabbitmq.sh](setup-rabbitmq.sh) | RabbitMQをインストールし、サービス用のユーザーと仮想ホストを作成します。 |
| [setup-ssh-access.sh](setup-ssh-access.sh) | ホストから指定した公開鍵を登録し、新規VM起動用のkey pairを作成または照合します。 |
