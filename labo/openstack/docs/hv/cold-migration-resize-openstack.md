# Novaのコールドマイグレーションとリサイズ

Novaのコールドマイグレーションは、インスタンスを停止して別のCompute hostへ移す操作です。リサイズはflavorを変更する操作で、コールドマイグレーションと多くの処理を共有します。どちらも移動先でインスタンスを起動したあと、`VERIFY_RESIZE`で確定または取り消しを選べます。

ここでは、Novaの同一cell内での標準的な処理を説明します。ライブマイグレーションのようにRAMを転送しながらゲストを動かし続ける処理ではなく、ゲストのメモリー状態を移行先へ転送せずに停止・再起動します。Novaのlibvirt driverやストレージ・ネットワークbackendが関わる詳細な順序は、構成によって変わります。

## 2つの操作の違い

| 操作 | 目的 | flavor | インスタンスの停止 |
| --- | --- | --- | --- |
| コールドマイグレーション | hostを変更する | 変更しない | 停止して移動先で起動する |
| リサイズ | vCPU、メモリー、diskなどの構成を変更する | 変更する | 停止して新しい構成で起動する |

どちらも移動先は通常Nova schedulerが選びます。リサイズでは新しいflavorの資源量や制約が候補選びに使われます。コールドマイグレーションでは現在のflavorを満たすhostが必要です。移動先を指定するコールドマイグレーションはAPI microversion 2.56以降で利用できますが、hostを指定する権限はNova policyで管理されます。リサイズでは移動先hostを直接指定しません。

コールドマイグレーションとリサイズは、どちらも同じserverのゲストを移動先で起動し直すため、instance IDやmetadataなどは引き継がれます。ライブマイグレーションとは異なり、ゲストOSは停止するので、その間はサービスが利用できません。送信元Computeが故障したときに復旧するevacuationとも目的が異なり、コールドマイグレーションは送信元が処理できる状態で実行します。

## Nova内の処理の流れ

```mermaid
flowchart TD
    Request["API要求: 同じflavorで移動 / 新しいflavorへ変更"]
    API["nova-api: policyとinstance状態を確認"]
    Scheduler["nova-conductor / nova-scheduler: 移動先を選択"]
    Placement["Placement: 移動先の資源を確認・割り当て"]
    Source["送信元nova-compute: ゲスト停止、移動準備"]
    Destination["移動先nova-compute: ストレージとVIFを準備し、ゲストを起動"]
    Verify["VERIFY_RESIZE: 移動先を確認"]
    Confirm["confirm: 移動を確定し、送信元を後処理"]
    Revert["revert: 送信元と元のflavorへ戻す"]

    Request --> API --> Scheduler
    Scheduler <--> Placement
    Scheduler --> Source --> Destination --> Verify
    Verify -->|確定| Confirm
    Verify -->|取り消し| Revert
```

この図は同一cell内の処理を概念的に示しています。Novaの内部RPC、Placement更新、Neutron/Cinderとの連携順を厳密に表したものではありません。

1. `nova-api`が要求者の権限とinstanceの状態を確認し、`nova-conductor`とschedulerが移動先を選びます。Placementは移動先に必要な資源を確保できるか確認します。
2. 送信元の`nova-compute`がゲストを停止し、disk、volume、仮想NICを移動先へ切り替える準備をします。
3. 移動先の`nova-compute`が必要なstorageとVIFを用意し、コールドマイグレーションなら同じflavorで、リサイズなら変更後のflavorでゲストを起動します。
4. 処理が完了するとserverは`VERIFY_RESIZE`になります。移動先で動作を確認してからconfirmするか、問題があればrevertします。

NovaはPlacementのallocationも移行中の状態として管理します。移動先のallocationを作り、送信元側のallocationはmigration recordで保持します。confirmすると送信元側のallocationを解放し、revertすると送信元側を戻して移動先側を解放します。これにより、取り消しの判断中も資源の所有先を追跡できます。

## ストレージとネットワーク

コールドマイグレーションは移動先から共有ストレージが見えることを前提にしません。送信元と移動先が同じephemeral diskへアクセスできる場合はdisk copyが不要です。共有できずローカルdiskを移す場合は、root diskとephemeral diskのコピーが発生し、swap diskは移動先で作り直されることがあります。Compute間でdiskを転送する方式では、環境に応じてhost名解決、SSH認証、ネットワーク到達性などを事前に用意します。

Cinder volumeを接続したinstanceでは、移動先からvolumeを接続できる必要があります。volumeのデータ移動は、Novaによるローカルdiskのcopyとは別に、Cinder backendとvolume接続方式に従います。

Neutron portは同じinstanceのportとして扱われ、IPやMACなどのport情報は維持されます。一方、移動先hostでVIFを準備し、移行後にport bindingを切り替える必要があります。ゲストを停止している間は通信も止まります。

## CLIでの操作

コールドマイグレーションは`openstack server migrate`で要求します。`--live-migration`を付けないこの操作では、Novaはインスタンスを停止して移します。

```sh
openstack server migrate SERVER
openstack server show SERVER
openstack server migrate confirm SERVER
```

`openstack server show`でserverの状態を確認し、問題がなければconfirmします。移動先hostも確認する場合は、host属性を参照できる権限が必要です。Novaの既定policyでは`OS-EXT-SRV-ATTR:host`は管理者向けで、環境のpolicy設定によって表示可否が変わります。取り消す場合は次のようにします。

```sh
openstack server migrate revert SERVER
```

リサイズは、変更先のflavorを指定します。

```sh
openstack server resize --flavor NEW_FLAVOR SERVER
openstack server show SERVER
openstack server resize confirm SERVER
```

リサイズの動作に問題があれば、次で元のflavorへ戻します。

```sh
openstack server resize revert SERVER
```

resize時は通常、ゲストOSに制御されたshutdownを行う時間を与えてから停止します。Novaの`shutdown_timeout`とimage metadataの`os_shutdown_timeout`で待ち時間を調整できます。

## `VERIFY_RESIZE`での確定と取り消し

`VERIFY_RESIZE`では、移動先で起動したinstanceを確認できます。この状態でconfirmすると移動先を正式な配置とし、送信元のinstanceや一時的なmigration情報を後処理します。revertすると移動先を破棄し、元のhostとflavorへ戻します。

管理者は`resize_confirm_window`で自動confirmまでの時間を設定できます。既定値の`0`は自動confirmを無効にします。自動confirmが有効な環境では、確認を待っている間に期限が切れると元へ戻せなくなるため、移動先で確認する時間を確保してください。

## 実行時に確認する条件

- **移動先の資源:** flavor、NUMA、CPU、PCI deviceなど、instanceの要件を満たすhostが必要です。Placementの資源が不足する場合、schedulerは移動先を選べません。
- **disk:** 共有storageの有無、root/ephemeral diskのcopy可否、転送経路を確認します。特に大きなローカルdiskは停止時間とネットワーク負荷に影響します。
- **volumeとnetwork:** Cinder volumeを移動先から接続できること、Neutronが移動先のVIFを準備してport bindingを切り替えられることを確認します。
- **同一hostへのresize:** `allow_resize_to_same_host`の既定値は`False`です。有効にすると同じCompute hostもresize先候補になります。hostをまたぐcold migrationとは挙動が異なります。
- **cell:** このページでは同じcell内の処理を扱います。cross-cell resize/cold migrationは`compute:servers:resize:cross_cell` policyで既定では無効です。利用するにはComputeのversionやNeutronのport binding APIなど追加要件を満たす必要があります。
- **権限:** 実行可否やhost指定可否はNova policyで決まります。環境のpolicy設定を確認してください。

## このリポジトリの構成

このリポジトリの[2026.2環境](../../2026.2/README.md)は、`nova-compute`を1つだけ起動するall-in-one構成です。そのままではhost間のコールドマイグレーションやリサイズに必要な移動先Computeがありません。また、`allow_resize_to_same_host`を明示しておらず、Novaの既定値は`False`のため、同じhostへのresizeも候補になりません。

## 参考資料

- [Nova 2026.2: Migrate instances](https://docs.openstack.org/nova/2026.2/admin/migration.html)
- [Nova 2026.2: Resize an instance](https://docs.openstack.org/nova/2026.2/user/resize.html)
- [Nova 2026.2: Configuration options](https://docs.openstack.org/nova/2026.2/configuration/config.html)
- [Nova 2026.2: Policies](https://docs.openstack.org/nova/2026.2/configuration/policy.html)
- [Nova 2026.2: Cross-cell resize](https://docs.openstack.org/nova/2026.2/admin/configuration/cross-cell-resize.html)
- [Nova 2026.2: Resize and cold migrate internals source](https://opendev.org/openstack/nova/src/branch/stable/2026.2/doc/source/contributor/resize-and-cold-migrate.rst)
- [NovaとNeutron、libvirt、QEMUの関係](./nova-neutron-libvirt-qemu.md)
- [Nova視点のライブマイグレーション](./live-migration-openstack.md)
- [libvirt/QEMU視点のライブマイグレーション](./live-migration-libvirt-qemu.md)
