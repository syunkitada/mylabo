# virtioの仕組み

virtioは、ゲストOSのデバイスドライバーと仮想化ホスト側のデバイス実装が通信するための標準です。物理NICやディスクの回路全体を再現する代わりに、仮想マシン向けの共通インターフェースを使います。

## ゲストからホストまで

ゲストOSには`virtio-net`や`virtio-blk`などのvirtioドライバーが見えます。多くの構成では、PCIなどのtransportを通じてデバイスを検出し、ドライバーとデバイス実装は共有メモリ上の`virtqueue`を使ってデータを渡します。

```mermaid
flowchart LR
    Guest[ゲストOSのvirtio driver]
    Queue[共有メモリ上のvirtqueue]
    QEMU[QEMUのデバイスbackend]
    Vhost[カーネル内vhost backend]
    Host[ホスト側のI/O先]

    Guest <-->|descriptorと通知| Queue
    Queue -->|選択するbackend| QEMU
    Queue -->|選択するbackend| Vhost
    QEMU --> Host
    Vhost --> Host
```

virtqueueには、読み書きするバッファーを示すdescriptorと、処理対象を渡すringがあります。ゲストドライバーが送信データを登録してデバイスへ通知し、backendが処理を終えると完了を通知します。virtioではこのデータ交換を使うため、ゲストとホストが実際の物理デバイスのレジスター操作を再現する必要がありません。

QEMUがデバイス処理を担当する構成のほか、ネットワークなど一部のデータパスをLinuxカーネルの`vhost`へ移す構成や、`vhost-user`で外部プロセスへ渡す構成があります。どれを使うかはデバイス種類とホスト設定によります。

## ネットワークとストレージ

| ゲストから見えるデバイス | 主な役割 | ホスト側で接続するものの例 |
| --- | --- | --- |
| `virtio-net` | 仮想NIC | TAP、Open vSwitch、vhost-user socket |
| `virtio-blk` | 仮想ブロックデバイス | QEMU block backend、イメージやボリューム |
| `virtio-scsi` | virtio transportを使うSCSI controller | QEMUのSCSI device backend |

virtioのデバイスモデルは、ホスト側の保存形式やネットワーク方式そのものではありません。たとえばゲストからvirtioのディスクに見えても、ホスト側ではファイル、ブロックデバイス、分散ストレージなど異なるbackendを使えます。また、ゲストイメージに対応するvirtioドライバーがなければ、ゲストOSがデバイスを利用できない場合があります。

OpenStackでは、Novaとlibvirtがゲストに見せるデバイスを構成します。ネットワークでは、QEMUのvirtio NICとホスト側のTAPやOpen vSwitch portが接続されます。詳しくは[Nova・Neutronとホストの接続](./nova-neutron-libvirt-qemu.md)を参照してください。

## 参考資料

- [Linux Kernel: Virtio on Linux](https://docs.kernel.org/driver-api/virtio/virtio.html)
- [QEMU: VirtIO Devices](https://www.qemu.org/docs/master/system/devices/virtio/index.html)
- [QEMU: Network emulation](https://www.qemu.org/docs/master/system/devices/net.html)
- [libvirt: Domain XML format](https://www.libvirt.org/formatdomain.html)
