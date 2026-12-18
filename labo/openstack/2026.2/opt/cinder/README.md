# Cinder設定

CinderのAPI、スケジューラー、NFSボリュームサービスの設定です。NFSサーバーはプライマリHVコンテナで動作し、共有データはホストの `../_repos/cinder-nfs-root/cinder/` に保存します。初期構築と既存環境への反映は `../scripts/setup-cinder.sh` が行います。

## Index

| Path | Description |
| --- | --- |
| [cinder.conf](cinder.conf) | データベース、Keystone、RabbitMQ、NFSバックエンドとサービス認証を設定します。 |
| [nfs_shares](nfs_shares) | Cinderが利用するNFSv4共有を指定します。 |
| [requirements.txt](requirements.txt) | Cinderで使うMySQLおよびMemcached用Pythonドライバーを指定します。 |

このNFSは同一Dockerネットワーク内の検証用です。`cinder.conf` はボリュームファイルへのHVアクセスを許可するため、NFSを外部ネットワークへ公開しないでください。Cinder DBを含むコンテナを削除しても共有ファイルは残るため、DBとNFSデータを組にしてバックアップしてください。

`setup-cinder-compute.sh` は各HVのlibvirtでQEMUのマウント名前空間を無効にします。NovaがVM起動後にマウントするNFSボリュームをQEMUから参照するための検証環境向け設定です。これによりQEMUのマウント分離が弱まるため、信頼できるコンテナネットワーク内に限定してください。
