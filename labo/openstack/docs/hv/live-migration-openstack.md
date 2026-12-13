# OpenStack視点のライブマイグレーション

OpenStackでは、Novaがインスタンスの移行を調整し、libvirt/QEMUがComputeホスト間でゲスト状態を移します。Novaは移行先の資源とインスタンス情報を管理し、Neutronは移行先の仮想NICを準備します。実際のRAMやデバイス状態を運ぶデータ経路は、通常、送信元と移行先のComputeホスト間にあります。

## Novaが調整する処理

```mermaid
sequenceDiagram
    participant Admin as 管理者 / API client
    participant API as nova-api
    participant Conductor as nova-conductor / scheduler
    participant Src as 送信元nova-compute
    participant Dst as 移行先nova-compute
    participant Neutron as Neutron
    participant OsVif as os-vif
    participant SrcLibvirt as 送信元libvirt
    participant DstLibvirt as 移行先libvirt
    participant SrcQEMU as 送信元QEMU
    participant DstQEMU as 移行先QEMU

    Admin->>API: ライブマイグレーション要求
    API->>Conductor: 移行処理を依頼
    Conductor->>Src: live_migration RPC
    Src->>Dst: pre_live_migration RPC
    Dst->>Neutron: port情報を取得
    Neutron-->>Dst: port情報
    Dst->>OsVif: 移行先VIFをplug
    OsVif-->>Dst: VIF準備完了
    Dst-->>Src: 事前準備完了
    Src->>Neutron: portに移行先情報を設定
    Src->>SrcLibvirt: libvirt driverから移行開始
    SrcLibvirt->>DstLibvirt: Prepare: 受け入れdomainを準備
    loop Pre-copy
        SrcQEMU->>DstQEMU: RAMページと一部のデバイス状態を転送
    end
    SrcQEMU->>DstQEMU: vCPU停止中に残りの状態を転送
    DstQEMU-->>Dst: 移行先でゲストを再開
    Src-->>Conductor: 成功・失敗を報告
    Src->>Dst: post_live_migration RPC
    Dst->>Neutron: port bindingを移行先hostへ切替
    Src->>OsVif: 送信元VIFをunplug
```

この図は、このリポジトリのML2/OVS構成に近い一般的なML2の流れです。移行先の`nova-compute`が先にVIFをplugし、その後、送信元の`nova-compute`がNeutronへ移行先情報を通知します。移行先libvirtの受け入れdomainは、送信元がlibvirtの移行を開始してから準備されます。ML2/OVNではport bindingの担当と手順が異なります。NovaのRPCやPlacementの更新順もリリースやAPIによって異なります。RAMとデバイス状態はNovaのメッセージキューではなく、libvirt/QEMUの移行streamで転送されます。

### 処理の段階

1. 管理者やAPI clientが、対象serverと移行先を指定してNova APIへ要求します。Novaは移行先hostと処理条件を決め、送信元の`nova-compute`へ移行を依頼します。
2. 送信元computeは移行先computeへ事前準備をRPC依頼します。移行先computeはNeutronからport情報を取得し、`os-vif`などを通じて移行先側のVIFをplugします。
3. 移行先VIFの準備後、送信元computeがNeutronへ移行先に関するport情報を設定します。network backendによっては、VIF plug完了イベントを受け取ってから次へ進みます。
4. 送信元computeがlibvirt driver経由で移行を始めると、移行先libvirtが受け入れdomainを準備し、QEMU間でRAMとデバイス状態を転送します。最後の切り替え時にはゲストのvCPUを短時間停止します。
5. 移行成功後、Novaはinstance情報やPlacement allocationを移行先に合わせて確定します。送信元computeは移行先computeへ成功を通知し、移行先computeがNeutronのport bindingを移行先hostへ切り替えます。送信元computeはdomainとVIFを後処理します。失敗時のrollbackは失敗段階やbackendに応じて行われます。

## インスタンスディスクの方式

| 方式 | Novaでの扱い | 主な考慮点 |
| --- | --- | --- |
| 共有ストレージ | sourceとdestinationから同じephemeral diskへアクセス | 両Computeから同一の保存先を利用できること |
| Block live migration | ローカルephemeral diskも移行先へコピー | コピー時間とネットワーク・ストレージ負荷が増える。read-only deviceなど利用できない構成がある |
| Volume-backed instance | Cinder volumeを移行先でも接続 | volume backendがdestinationから利用でき、Nova/Cinderでattachを移せること |

Block migrationはRAM転送に加えてディスクコピーを行います。共有ストレージまたは移行先から利用できるvolumeでは、ディスク内容自体は通常コピーしません。

## 移行成立の条件

- **移行先の資源:** 移行先Computeが稼働し、インスタンスに必要なCPU・メモリーなどを受け入れられること。通常、同じNova cell内のCompute間で移行します。
- **CPUと仮想デバイスの互換性:** 移行元・先のCPU機能、QEMU/libvirt、machine type、デバイス構成が互換であること。利用するNova virt driverと機能の対応状況も確認します。
- **ストレージ:** 共有ephemeral storage、block migration、または移行先から接続できるvolumeのいずれかを用意すること。
- **ネットワーク:** 移行先で同じNeutron portのVIFを準備し、移行完了時にbackendが通信を移行先へ向けられること。インスタンスのIPやportの同一性が保たれても、VIF plugやport bindingの準備に失敗すれば通信は継続できません。
- **ホスト間通信:** Computeホスト間で移行streamが届き、認証・暗号化・firewallの条件を満たすこと。NovaではQEMU-native TLSなどの設定を使えます。

## 中断時間と失敗しやすい条件

ライブマイグレーション中もゲストは多くの時間稼働しますが、最終切り替え時には短時間停止します。メモリー更新が多く転送が追いつかなければ完了までの時間が長くなり、Novaのtimeout設定によって中止またはforce-completeの対象になります。auto-convergeはゲストCPUを遅くして転送を収束させる方法です。post-copyは移行先でゲストを先に再開しますが、送信元との通信を失うとゲストの継続が難しくなります。

ライブマイグレーションは、故障したCompute hostからゲストを復旧する仕組みではありません。通常は送信元が稼働している間に、保守や負荷分散のためインスタンスを移します。停止を伴うcold migrationや、故障したhost上のインスタンスを別hostで復旧するevacuationとは目的と処理が異なります。

## このリポジトリでの状態

このリポジトリの[2026.2環境](../../2026.2/README.md)は、コンテナ1台で構築するall-in-oneです。[Nova compute設定](../../2026.2/opt/nova/nova-compute.conf)は`compute_driver = libvirt.LibvirtDriver`と`virt_type = qemu`を指定し、[setup-compute.sh](../../2026.2/opt/scripts/setup-compute.sh)は`nova-compute`を1つ起動します。この構成には別の移行先Compute hostがなく、共有ストレージやCompute間のmigration networkも設定していないため、そのままではライブマイグレーションを実行できません。

Nova 2026.2のFeature Support MatrixではLibvirt QEMU (x86)のhost間ライブマイグレーションが対応機能に含まれます。実行には、Novaの対応だけでなく、前述の複数Compute host、互換性、ストレージ、networkの条件を満たす必要があります。

## 参考資料

- [Nova 2026.2: Configure live migrations](https://docs.openstack.org/nova/2026.2/admin/configuring-migrations.html)
- [Nova 2026.2: Live-migrate instances](https://docs.openstack.org/nova/2026.2/admin/live-migration-usage.html)
- [Nova 2026.2: Feature Support Matrix](https://docs.openstack.org/nova/2026.2/user/support-matrix.html)
- [Nova 2026.2: Configuration options](https://docs.openstack.org/nova/2026.2/configuration/config.html)
- [Neutron 2026.2: ML2 live migration](https://docs.openstack.org/neutron/2026.2/contributor/internals/live_migration.html)
- [Nova・Neutronとlibvirt・QEMUの関係](./nova-neutron-libvirt-qemu.md)
- [libvirt/QEMU視点のライブマイグレーション](./live-migration-libvirt-qemu.md)
