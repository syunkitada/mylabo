# libvirtとQEMU

libvirtは、QEMU/KVMなどの仮想化環境を共通APIから管理するライブラリーとサービス群です。QEMUはゲストマシンとデバイスを実行するプロセスであり、libvirtはその設定とライフサイクルを管理します。

## それぞれの担当

| 要素 | 主な担当 |
| --- | --- |
| libvirt API | VMを定義・起動・停止し、ホスト機能やデバイス構成を扱う共通インターフェース |
| QEMU driver / daemon | libvirtの要求をQEMU用の設定に変換し、QEMU processを管理する |
| QEMU process | ゲストCPU、仮想マシン、ディスク、NICなどのデバイスモデルを提供する |
| KVM | `virt_type = kvm`のとき、ゲストCPU実行をLinuxカーネルとCPU仮想化機能に任せる |

```mermaid
flowchart LR
    Client[管理クライアント / virsh / nova-compute]
    API[libvirt API]
    Daemon[libvirt daemon]
    XML[Domain XML]
    QEMU[QEMU process]
    KVM[KVM kernel interface]

    Client --> API
    API --> Daemon
    Daemon -->|定義を解釈して起動管理| XML
    Daemon -->|processとdeviceを管理| QEMU
    QEMU -->|KVM domainの場合| KVM
```

## Domain XMLが表すもの

libvirtのdomainは仮想マシンの定義単位です。Domain XMLには、仮想CPU数、メモリー、machine type、起動方式、ディスク、NIC、consoleなどを記述します。libvirtはXMLとホスト機能をもとにQEMUの起動引数や接続するbackendを構成し、ゲストの起動・停止・再起動などを扱います。

`virsh`はlibvirt APIを呼び出すクライアントの一つです。コマンドラインからdomainを確認・操作できます。ディストリビューションやlibvirtの世代によって、QEMU管理daemonが従来の`libvirtd`に統合されている場合と、`virtqemud`などに分割されている場合があります。

QEMU driverはソフトウェア実行の`qemu` domainと、KVMを使う`kvm` domainの両方を管理できます。libvirtがあればCPU実行まで高速になるわけではなく、KVMを使うかはdomain typeと利用可能なホスト機能で決まります。詳しくは[QEMUとKVMの仕組み](./qemu-kvm.md)を参照してください。

## OpenStackとの境界

Novaは`libvirt.LibvirtDriver`を通してdomainを作成し、サーバーの状態とホスト資源を管理します。QEMUやlibvirtはOpenStack以外の環境でも使えますが、Novaが管理するVMではNovaが制御情報の所有者です。`virsh`は調査や状態確認に使えますが、Novaの外からdomain設定を変更すると、Novaの管理状態と食い違うことがあります。

このリポジトリの[2026.2のNova設定](../../2026.2/opt/nova/nova-compute.conf)は`libvirt.LibvirtDriver`を指定し、[セットアップスクリプト](../../2026.2/opt/scripts/setup-compute.sh)は`libvirtd`を起動します。

## 参考資料

- [libvirt: QEMU/KVM hypervisor driver](https://libvirt.org/drvqemu.html)
- [libvirt: Domain XML format](https://www.libvirt.org/formatdomain.html)
- [libvirt: Libvirt daemons](https://www.libvirt.org/daemons.html)
- [QEMU: System emulation](https://www.qemu.org/docs/master/system/index.html)
