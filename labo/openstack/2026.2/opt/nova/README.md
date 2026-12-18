# Nova設定

Nova API、コンピュートノードと追加Python依存パッケージの設定です。

## Index

| Path | Description |
| --- | --- |
| [nova-compute.conf](nova-compute.conf) | プライマリHVの識別子、移行用アドレス、libvirtコンピュートドライバーを設定します。 |
| [nova-hv2.conf](nova-hv2.conf) | 2台目HVの接続先、ホスト識別子、移行アドレスを設定するテンプレートです。 |
| [nova.conf](nova.conf) | Nova API、メッセージング、認証、データベース、config drive、Cinderサービス認証、NFSボリューム接続を設定します。 |
| [requirements.txt](requirements.txt) | Nova用の追加Python依存パッケージです。 |
| [rootwrap.conf](rootwrap.conf) | Nova rootwrapを設定します。 |
| [uwsgi.ini](uwsgi.ini) | Nova APIのuWSGI起動設定です。 |
