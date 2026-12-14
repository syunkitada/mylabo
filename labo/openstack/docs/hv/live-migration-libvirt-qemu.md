# libvirt/QEMU視点のライブマイグレーション

ライブマイグレーションは、稼働中の仮想マシンを短い停止時間で別ホストへ移す処理です。libvirtは移行全体を調整し、QEMUはゲストのメモリーや仮想デバイスの実行状態を転送します。ゲストのディスクやネットワークが自動的に移るわけではなく、それぞれに別の準備が必要です。

## libvirtが進める移行フェーズ

libvirtのQEMU driverでは、移行を概ね次の段階に分けます。制御の呼び出し経路は、クライアントが送信元・移行先の両方を操作する方式と、送信元ホストが移行先へ接続する方式などで異なります。

| フェーズ | 処理 |
| --- | --- |
| Begin | 送信元側でdomainの定義と移行情報を用意する |
| Prepare | 移行先側で、受け入れるdomainやQEMU processを準備する |
| Perform | 送信元のQEMUがゲスト状態を移行先へ送る |
| Finish | 移行先が受信結果を確認し、domainを稼働可能な状態にする |
| Confirm | 成否に応じて送信元側を確定する。成功時は送信元の実行中VMを終了し、失敗時は送信元のゲストを再開する |

```mermaid
sequenceDiagram
    participant Manager as 管理クライアント
    participant SrcLibvirt as 送信元libvirt
    participant SrcQEMU as 送信元QEMU
    participant DstLibvirt as 移行先libvirt
    participant DstQEMU as 移行先QEMU

    Manager->>SrcLibvirt: Begin: domain情報を用意
    Manager->>DstLibvirt: Prepare: 受け入れ先を準備
    SrcLibvirt->>SrcQEMU: Perform: 移行開始
    loop Pre-copyの反復
        SrcQEMU->>DstQEMU: RAMページと反復転送するデバイス状態を送る
        Note over SrcQEMU: 稼働を続けながら更新されたページを記録
    end
    SrcQEMU->>SrcQEMU: vCPUを一時停止し、残りの状態を送る
    SrcQEMU->>DstQEMU: 最終RAMページとデバイス状態
    DstQEMU->>DstLibvirt: 受信完了
    DstLibvirt-->>Manager: Finish: 移行先を稼働状態にする
    SrcLibvirt-->>Manager: Confirm: 成功なら送信元を終了
```

この図は管理クライアントが両方のlibvirtへ接続する場合を簡略化しています。peer-to-peer方式では管理クライアントは送信元libvirtに依頼し、送信元側が移行先を制御します。QEMUの移行データは通常ホスト間を直接流れますが、libvirt接続をトンネルとして使う構成もあります。

## メモリーのpre-copy

通常のライブマイグレーションでは、最初にゲストRAMの大部分を移行先へ送り、送信中にゲストが書き換えたページを次の反復で送り直します。転送帯域がゲストのメモリー更新速度を上回れば、未転送ページが減って収束します。

最後に送信元のvCPUを短時間止め、残ったdirty pageとデバイス状態を送り切ります。移行先が受信を完了すると、そこでゲストを再開します。この切り替え中はゲストが一時停止するため、ライブマイグレーションは停止時間をなくす機能ではありません。

ゲストがメモリーを更新する速度が転送速度に近い、または上回ると、再送するページが減らず移行が収束しないことがあります。管理ソフトウェアが許可していれば、libvirt/QEMUのauto-convergeでゲストCPUを絞って更新速度を落とす方法や、途中からpost-copyへ切り替える方法があります。

## post-copy

post-copyでは、必要な初期状態を送った後、移行先でゲストを先に再開します。移行先にまだないRAMページへゲストがアクセスすると、QEMUが送信元へページを要求し、受信したページをゲストへ渡します。未転送メモリーをゲストの実行と並行して送るため、pre-copyで収束しない場合にも移行を進められます。

post-copy中は送信元と移行先の双方がゲスト状態を持っています。通信が途切れると、移行先が要求したページを受け取れずゲストが停止することがあります。障害時の回復がpre-copyより難しくなるため、post-copyは有効化とネットワーク条件を確認して使います。

## ディスクとデバイスの扱い

QEMUのメモリー移行だけでは、ゲストディスクの内容や外部デバイスの状態は移りません。

| 構成 | 移行中のディスクの扱い |
| --- | --- |
| 共有ストレージ | 両ホストから同じディスクを利用する。通常、ディスク内容のコピーは不要 |
| 送信元ホストのローカルディスク | libvirtのnon-shared disk migrationなどで移行先へコピーする。ネットワークとストレージへの負荷が増える |
| ネットワーク上のボリューム | 移行先から同じボリュームを利用できるよう、接続先と権限を別途整える |

送信元と移行先では、同じ、または互換性のあるCPU機能・仮想デバイス・machine type・ファームウェア構成を使える必要があります。仮想NICの接続先も移行先で用意しなければ、ゲストOSの状態を移せてもネットワーク通信は続きません。GPUやPCI passthroughなどのデバイスは、デバイスとdriverの移行対応を個別に確認します。

## `virsh migrate`の主なオプション

libvirtのCLIでは、`virsh migrate`のフラグで移行の制御方法、ディスク転送、メモリー転送の動作などを指定します。利用可否や組み合わせはhypervisorとlibvirt/QEMUのバージョンによって異なります。

| 分類 | オプション | 説明 |
| --- | --- | --- |
| 基本 | `--live` | ゲストを稼働させたまま移行します。 |
| 制御経路 | `--p2p` | 送信元libvirtが移行先へ接続して、移行処理を制御します。指定しない通常のmanaged migrationでは、`virsh`が両ホストを操作します。 |
| 通信経路 | `--tunnelled` | 移行データをlibvirt接続の中継で運びます。`--p2p`と併用します。データコピーが増え、post-copy、並列転送、非共有ディスク転送などが使えない場合があります。 |
| domain定義 | `--persistent`、`--undefinesource`、`--suspend` | 移行先に永続定義を残す、成功後に送信元の定義を削除する、移行先のゲストを一時停止状態で残す、という指定です。 |
| ディスク | `--copy-storage-all`、`--copy-storage-inc`、`--migrate-disks` | 非共有ディスクを全量または共有ベースイメージとの差分で転送します。`--migrate-disks`では対象diskを指定します。移行先にも対応するdisk imageを用意します。 |
| 収束 | `--auto-converge` | 移行が収束しない場合、ゲストCPUを抑えてメモリー更新速度を下げます。ゲストの処理性能も低下します。 |
| post-copy | `--postcopy`、`--postcopy-after-precopy` | post-copyを許可します。移行はpre-copyで始まり、後者を指定すると初回pre-copy後に自動で切り替えます。 |
| 帯域・並列化 | `--bandwidth`、`--parallel --parallel-connections` | pre-copyの帯域上限や、メモリー転送に使う並列接続数を指定します。 |
| 圧縮 | `--compressed`、`--comp-methods` | 移行データを圧縮します。圧縮方法の対応とCPU負荷はhypervisorによって異なります。 |
| timeout | `--timeout`と`--timeout-suspend`または`--timeout-postcopy` | 指定時間を超えた場合にゲストを停止するか、post-copyへ切り替えるかを指定します。post-copyへの切り替えには`--postcopy`も必要です。 |
| TLS | `--tls`、`--tls-destination` | ホスト側で設定したTLSを使い、必要なら移行先証明書の期待ホスト名を指定します。両ホストの証明書設定が必要です。 |
| エラー・保護 | `--abort-on-error`、`--change-protection` | 転送中のsoft errorで中止する、または移行中の互換性のないdomain変更を防止する指定です。 |

`--postcopy`中に通信が切れた場合の再開には、対応する環境で`--postcopy-resume`を使います。`--unsafe`はlibvirtの安全確認を無視する指定で、データ破損の可能性があるため通常の調整には使いません。QEMU driverは`--direct`方式に対応しません。

これらは`virsh`から直接移行するときのオプションです。Novaが管理するインスタンスではNovaの設定を使い、`virsh migrate`で独立に移動させないでください。Nova側の設定は[OpenStack視点のページ](./live-migration-openstack.md#novaのlibvirt移行設定)を参照してください。

## 参考資料

- [libvirt: virsh migrate](https://www.libvirt.org/manpages/virsh.html)
- [libvirt: Domain migration flags](https://libvirt.org/html/libvirt-libvirt-domain.html)
- [libvirt: Guest migration](https://www.libvirt.org/migration.html)
- [libvirt: Migration internals](https://libvirt.org/kbase/internals/migration.html)
- [QEMU: Migration framework](https://www.qemu.org/docs/master/devel/migration/main.html)
- [QEMU: Postcopy](https://www.qemu.org/docs/master/devel/migration/postcopy.html)
