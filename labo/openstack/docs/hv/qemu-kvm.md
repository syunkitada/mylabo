# QEMUとKVMの仕組み

QEMUはゲストから見えるマシンとデバイスを構成するユーザー空間のシステムエミュレーターです。Linux上では、CPU実行をKVMに任せる構成と、QEMUのソフトウェア変換で実行する構成があります。

## 役割

| 要素 | 役割 |
| --- | --- |
| QEMU | ゲストのマシンモデル、デバイス、I/Oバックエンドを提供する |
| KVM | LinuxカーネルからCPUの仮想化機能を使い、ゲストvCPUを実行する |
| TCG | QEMUに含まれるソフトウェアCPUエミュレーター。KVMを使わない場合に命令を変換して実行する |

KVMはQEMUの代わりに仮想マシン全体を作るものではありません。QEMUがVMやデバイスを組み立て、KVMを使う場合は`/dev/kvm`のAPIを通じてvCPUの実行をカーネルへ依頼します。CPU機能とカーネルモジュールが利用可能なら、ゲストの通常のCPU命令をハードウェア支援で実行できます。

```mermaid
flowchart LR
    subgraph UserSpace[ユーザー空間]
        QEMU[QEMU system emulator]
        Device[仮想デバイスモデル]
    end
    subgraph Kernel[Linuxカーネル]
        KVM[KVM APIとカーネルモジュール]
    end
    CPU[CPUの仮想化支援機能]
    Guest[ゲストvCPUとメモリ]

    QEMU -->|KVM API /dev/kvm| KVM
    KVM -->|vCPU実行| CPU
    CPU --> Guest
    Guest -->|VM exitなど| KVM
    KVM -->|処理が必要なexit| QEMU
    QEMU --> Device
    Device --> QEMU
```

ゲストが通常の命令を実行している間はCPUの仮想化機能を使います。デバイスI/Oやハイパーバイザー側の処理が必要なイベントでは、実行がQEMUやカーネル内のデバイスバックエンドへ戻ります。すべてのI/OをQEMUのユーザー空間で処理するわけではなく、vhostなどカーネル側で処理する構成もあります。

## KVMを使う構成とQEMUのソフトウェア実行

QEMUはTCGなどのアクセラレーターを持ち、QEMU system emulator単体でもゲストCPUをソフトウェアでエミュレートできます。KVMを使う場合は、CPUの仮想化機能、BIOS/UEFIでの有効化、`kvm`とCPU別モジュール、`/dev/kvm`へのアクセスが必要です。

OpenStack Novaのlibvirt driverでは、`[libvirt] virt_type = kvm`がKVMを使う構成、`virt_type = qemu`がQEMUによるソフトウェア実行を選びます。`qemu-kvm`パッケージをインストールしただけでは、NovaがKVMを選択したことにはなりません。

このリポジトリの[2026.2設定](../../2026.2/opt/nova/nova-compute.conf)は`compute_driver = libvirt.LibvirtDriver`と`virt_type = qemu`を指定しています。そのため、この設定で選ばれるドメイン種別は`qemu`です。[セットアップスクリプト](../../2026.2/opt/scripts/setup-compute.sh)は`qemu-kvm`パッケージも入れますが、実行方式の選択は`virt_type`で確認します。

## 参考資料

- [QEMU: About](https://www.qemu.org/docs/master/about/)
- [QEMU: System Emulation](https://www.qemu.org/docs/master/system/introduction.html)
- [Linux KVM API](https://docs.kernel.org/virt/kvm/api.html)
- [Nova 2026.2: KVM](https://docs.openstack.org/nova/2026.2/admin/configuration/hypervisor-kvm.html)
- [Nova 2026.2: QEMU](https://docs.openstack.org/nova/2026.2/admin/configuration/hypervisor-qemu.html)
