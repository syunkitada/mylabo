# Cinder

Cinder は OpenStack のブロックストレージサービスです。ボリュームの作成・削除などのライフサイクルを管理し、作成したボリュームを仮想マシンへ接続できるようにします。Nova と連携して接続先のコンピュートホストからボリュームを利用します。論理サービス、ボリューム作成・接続の流れ、2026.2構成は[アーキテクチャ](./architecture.md)を参照してください。

## Index

| Path | Description |
| --- | --- |
| [architecture.md](./architecture.md) | CinderのAPI・スケジューラー・ボリュームサービスと、NFSバックエンド・Nova接続を説明します。 |

## このリポジトリでの構成

このリポジトリの 2026.2 構成では、プライマリコンテナで Cinder API、スケジューラー、ボリュームサービスを動かし、NFSv4 共有をストレージバックエンドとして使います。Cinder API のエンドポイントはポート 8776 の `/v3` です。`nfs` ボリューム種別を `Generic_NFS` バックエンドへ対応付け、NFS ドライバーは NFS 4.1 over TCP で共有をマウントします。この設定では NFS スナップショットを無効にしています。

共有は `openstack-allinone:/cinder` として指定されます。NFS サーバーもプライマリコンテナ内で動作し、共有ファイルはホスト側の `2026.2/_repos/cinder-nfs-root/cinder/` に保存されます。Nova がボリュームを接続する HV も NFS クライアントとして共有をマウントします。

この NFS は検証環境向けです。エクスポート先のクライアント範囲はコンテナのネットワークアドレスから決まり、`no_root_squash` によりクライアント側の root 権限が維持されます。NFS を外部ネットワークへ公開しないでください。また、接続済みボリュームを QEMU から参照できるよう、[setup-cinder-compute.sh](../../2026.2/opt/scripts/setup-cinder-compute.sh) は libvirt の QEMU マウント名前空間を無効にします。これは QEMU のマウント分離を弱めるため、信頼できる検証環境に限定してください。コンテナの DB とホストに残る NFS データは別々に保管されるため、バックアップや環境再作成では両方の整合性を保つ必要があります。

## 設定と構築

[cinder.conf](../../2026.2/opt/cinder/cinder.conf) で API 認証、DB、メッセージング、NFS バックエンドを設定し、[nfs_shares](../../2026.2/opt/cinder/nfs_shares) で共有先を指定します。[setup-cinder.sh](../../2026.2/opt/scripts/setup-cinder.sh) は NFS サーバーと Cinder の各サービス、サービスカタログ、`nfs` ボリューム種別を構成します。初期構築や既存環境への反映は[Makefile](../../2026.2/Makefile) の `make` または `make cinder` から実行できます。

ボリュームの作成・接続操作とデータ保持上の注意は[2026.2 構成情報](../../2026.2/configuration.md#cinder-nfs)、設定ファイル一覧は[2026.2 の Cinder 設定](../../2026.2/opt/cinder/README.md)を参照してください。
