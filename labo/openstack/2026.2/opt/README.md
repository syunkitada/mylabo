# OpenStack設定とセットアップ

コンテナへ読み取り専用でマウントする設定、認証情報、構築スクリプトをまとめます。OpenStack各サービスのソースは `../_repos/` からコンテナの `/opt/osrepos/` へマウントされ、セットアップスクリプトがそこからインストールします。

## Index

| Path | Description |
| --- | --- |
| [adminrc](adminrc) | 管理者用OpenStack CLI環境設定です。 |
| [envrc](envrc) | OpenStackリリースブランチとCLI認証先を設定します。 |
| [common/](common/) | 共通Pythonパッケージ一覧です。詳細は[common/README.md](common/README.md)を参照してください。 |
| [cinder/](cinder/) | Cinder NFSバックエンド設定です。詳細は[cinder/README.md](cinder/README.md)を参照してください。 |
| [glance/](glance/) | Glance設定です。詳細は[glance/README.md](glance/README.md)を参照してください。 |
| [keystone/](keystone/) | Keystone設定です。詳細は[keystone/README.md](keystone/README.md)を参照してください。 |
| [neutron/](neutron/) | Neutron設定です。詳細は[neutron/README.md](neutron/README.md)を参照してください。 |
| [nova/](nova/) | Nova設定です。詳細は[nova/README.md](nova/README.md)を参照してください。 |
| [placement/](placement/) | Placement設定です。詳細は[placement/README.md](placement/README.md)を参照してください。 |
| [scripts/](scripts/) | データベースやOpenStackサービスの構築スクリプトです。詳細は[scripts/README.md](scripts/README.md)を参照してください。 |
