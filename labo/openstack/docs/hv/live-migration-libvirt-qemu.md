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

## 参考資料

- [libvirt: Guest migration](https://www.libvirt.org/migration.html)
- [libvirt: Migration internals](https://libvirt.org/kbase/internals/migration.html)
- [QEMU: Migration framework](https://www.qemu.org/docs/master/devel/migration/main.html)
- [QEMU: Postcopy](https://www.qemu.org/docs/master/devel/migration/postcopy.html)
