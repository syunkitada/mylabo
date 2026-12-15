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

## CPU仮想化支援: Intel VT-xとAMD-V

x86 CPUには、OS上で仮想マシンを安全に実行するためのCPUモードと状態管理機構があります。Intelでは **VT-x（VMX）**、AMDでは **AMD-V（SVM）** と呼ばれます。製品や世代によって利用できる機能は異なりますが、どちらもゲスト実行への移行とホスト側への復帰をCPUが管理する点は共通です。

| 項目 | Intel | AMD | 役割 |
| --- | --- | --- | --- |
| CPU仮想化 | VT-x / VMX | AMD-V / SVM | ゲスト実行状態とホスト実行状態を切り替え、VM exitの理由をハイパーバイザーへ伝える |
| 仮想化遷移で参照する構造 | VMCS | VMCB | ゲスト状態や実行制御、exit情報などを保持する。ホスト状態の保存方法など、詳細は方式ごとに異なる |
| 二段階アドレス変換 | EPT | NPT（別名 RVI） | ゲスト物理アドレスをホスト物理アドレスへ変換する |
| デバイスDMAの変換 | VT-d | AMD-Vi | デバイスが行うDMAをIOMMUで制御する。CPUのEPT/NPTとは別の機能 |

KVMはVMCSやVMCBなどを使い、ゲストを実行してよい命令やイベントを設定します。ゲストの通常の命令はCPUが直接実行します。ゲストが設定された例外・割り込み条件に達したり、仮想化で処理が必要な命令を実行したりすると、CPUは **VM exit** してKVMへ制御を戻します。KVMがカーネル内で処理を完了できる場合もあれば、仮想デバイスの処理などでQEMUへ戻る場合もあります。

VT-xとAMD-VはCPUの実行機構の違いを示す名称です。EPT/NPTによるメモリー仮想化、VT-d/AMD-ViによるDMA制御は関連する機能ですが、それぞれ別の役割を持ちます。特にVT-d/AMD-Viは、デバイスをVMへ割り当てるパススルーなどで重要です。

## vCPUの実行

vCPUはゲストOSから見える論理CPUです。QEMUは各vCPUの構成を作ってKVM APIでvCPUを生成します。実行中のCPU状態はKVMが管理し、QEMUのvCPUスレッドがLinux上でスケジュールされると、そのスレッドはKVM APIの`KVM_RUN`を呼んでゲストを実行します。

```mermaid
sequenceDiagram
    participant S as Linuxスケジューラー
    participant Q as QEMUのvCPUスレッド
    participant K as KVM（カーネル）
    participant C as CPU
    S->>Q: vCPUスレッドを実行
    Q->>K: KVM_RUN
    K->>C: VM entry（ゲスト実行へ）
    C->>C: ゲスト命令を実行
    C-->>K: VM exit（処理が必要なイベント）
    alt KVM内で処理できる
        K->>C: ゲストへ再入
    else ユーザー空間の処理が必要
        K-->>Q: exit理由を返す
        Q->>Q: 仮想デバイスなどを処理
        Q->>K: KVM_RUNで再開
    end
```

VM exitが発生するたびに必ずQEMUへ戻るわけではありません。割り込みコントローラーなどKVMがカーネル内で扱える機能もあります。また、QEMUの`ioeventfd`などを使って通知経路を最適化するデバイスもあります。どのイベントがexitを起こし、どこで処理されるかはCPU機能とデバイス構成によります。

vCPUスレッドはホストOSのスケジューラーからCPU時間を割り当てられます。そのため、VMにvCPUを設定した数だけ専用の物理コアが確保されるとは限りません。CPU pinningやNUMA配置、CPU quotaなどの設定が、実際の配置や競合に影響します。

## メモリー仮想化

現代のx86 KVMで一般的な、EPT/NPTを使う構成では、ゲストのプログラムが使うアドレスを次の二段階で変換します。EPT/NPTを使えない環境では、KVMがshadow MMUを使う場合があります。ここではEPT/NPTを使う経路を説明します。

1. ゲストOSのページテーブルが、**ゲスト仮想アドレス（GVA）**を**ゲスト物理アドレス（GPA）**へ変換する。
2. CPUのEPT（Intel）またはNPT（AMD）が、GPAを**ホスト物理アドレス（HPA）**へ変換する。

```text
GVA --ゲストOSのページテーブル--> GPA --EPT / NPT--> HPA
```

CPUのMMUは通常のメモリーアクセス時にこの変換を行い、変換結果をTLBにキャッシュします。TLBにない変換を調べる際は、CPUがゲスト側とEPT/NPT側のページテーブルをたどります。ゲスト側のページテーブルで解決できないアクセスは、通常ゲストOSへページフォルトとして通知されます。一方、EPT/NPTの権限違反や未設定のマッピングなどはVM exitとなり、KVMがマッピングを解決したり、必要な例外をゲストへ注入したりします。

QEMUはゲストRAMの領域をホストプロセスのメモリーとして用意し、KVMのメモリースロットに「このGPA範囲をこのホストプロセスの仮想アドレス（HVA）へ対応させる」という登録を行います。QEMUがそのメモリーへアクセスするときはホストOSのページテーブルがHVAを物理メモリーへ変換し、ゲストCPUがアクセスするときはKVMが設定するEPT/NPTがGPAをホスト物理アドレスへ変換します。ゲストから見える「物理メモリー」はホストの物理アドレスそのものではありません。

### ゲストRAMを支えるホストページ

EPT/NPTがアドレスを変換する仕組みとは別に、ホストがQEMUのゲストRAMをどの大きさのページで支えるかを選べます。x86 Linuxの基本ページは通常4 KiBです。ここでいう「ネイティブページ」は、この基本ページを指す説明上の呼び方です。QEMU/libvirt/Novaに共通する選択肢名として`native`があるわけではありません。ストレージの非同期I/O設定`io=native`とも別の話です。

| 方式 | 仕組み | 特徴と注意点 |
| --- | --- | --- |
| 通常ページ（base page。文脈によって「native」と呼ぶ場合がある） | 明示的にHugeTLBを指定せず、ホストの基本ページでゲストRAMを支える | 割り当てが細かく、一般用途で扱いやすい。大きなメモリーを頻繁に参照する負荷では、TLBやページテーブルの負荷が増えることがある。ホストのTHP設定が有効なら、対象メモリーが後からTHP化される場合がある |
| THP（Transparent Huge Pages） | Linuxカーネルが対象メモリーを見つけ、基本ページを大きなページへまとめたり、必要に応じて分割したりする | 事前予約なしに使えるが、確保はbest effortで、連続領域がなければ通常ページになる。カーネルの方針やメモリー状況で結果が変わり、ページの昇格・圧縮が遅延に影響する場合がある |
| HugeTLB / HugePages | ホストで決まったサイズの巨大ページを予約し、QEMU/libvirtに明示して使わせる | 2 MiBや1 GiBなどのページを事前に用意でき、割り当てを予測しやすい。予約分は通常ページ用に使えず、未使用分も他用途に回らない。NUMA nodeごとの確保量とゲスト配置を合わせる必要がある |

THPはホストカーネルが透過的に行う最適化で、QEMUに「このVMはHugeTLBで確保する」と指定する設定とは異なります。HugeTLBはホスト側で必要なページを確保してから使うため、起動時に必要量が不足するとインスタンスを起動できないことがあります。どちらも大きなページでTLB負荷を下げることがありますが、THPは可用性をカーネル任せにし、HugeTLBは確保量を管理者が計画するという違いがあります。

これはホスト側のゲストRAM backing の話です。ゲストOSがゲスト内で4 KiBページとHugePagesのどちらを使うかは別に決めます。ゲストが4 KiBページを使っていても、ホスト側でHugeTLBを使ってゲストRAMを支えられます。逆に、ホストのTHP化だけで、ゲストOS内のアプリケーションがHugePagesを使うようになるわけではありません。

QEMU/libvirtにはページサイズとは別に、RAM backing の種類もあります。たとえば通常のanonymous memory、file-backed memory、`memfd`などです。これはRAMをどのようにホストプロセスや外部プロセスと共有するかの選択です。QEMUではfile backendをHugeTLB filesystemに置いたり、memfd backendでhugetlbを指定したりできるため、QEMUの低レベル設定ではbackingの種類とページサイズは別の軸として考えます。

ただし、Novaの`[libvirt] file_backed_memory`機能はHugePagesと併用できません。これはNovaがfile-backed memory用にインスタンスRAMをファイルへ割り当てる機能についての制約です。QEMU単体でfile backendとHugeTLBを組み合わせられることから、Novaでも任意の組み合わせが使えるとは限りません。

OpenStack Novaのlibvirt/KVM driverでは、flavor extra specの`hw:mem_page_size`でホスト側のページサイズを要求します。

| 値 | 意味 |
| --- | --- |
| `small` | HugeTLBを明示せず、小さいページを使う。ホストTHPの動作を止める指定ではない |
| `large`またはサイズ指定 | 利用可能なHugeTLB page sizeを要求する。例: `2MB`、`1GB` |
| `any` | HugeTLBを使うかどうかをCompute driverに任せる |

NovaのHugePages機能はlibvirt/KVM向けです。Novaでページサイズを要求するとインスタンスにNUMA topologyが構成され、`NUMATopologyFilter`の有効化も必要になります。ホスト側に予約するHugeTLBのサイズとNUMA配置を、インスタンスの配置に合わせます。このリポジトリの設定は`virt_type = qemu`で、ページサイズ要求を指定していません。この設定ではNovaのHugePages機能による要求はなく、THPの有無はホストカーネルの設定に依存します。

このアドレス変換と、IOMMUによるデバイスDMAのアドレス変換は別です。通常のvCPUによるメモリーアクセスにはEPT/NPTが使われ、デバイスがメモリーへDMAする場合にはVT-d/AMD-Viが関係します。デバイスパススルーやデバイスのDMA構成では、この違いが重要です。

## ディスクI/O

ゲストに`virtio-blk`ディスクを見せる例では、I/O要求は概ね次の経路を通ります。`virtio-scsi`の場合は、ゲスト内でブロック層からSCSI層とvirtio-SCSIコントローラーを経由する部分が異なります。

```mermaid
flowchart LR
    App[ゲストのアプリケーション]
    FS[ゲストのファイルシステムとブロック層]
    Driver[virtio-blkドライバー]
    Queue[共有メモリー上のvirtqueue]
    QDev[QEMUのvirtioデバイス]
    Block[QEMU block layer]
    Backend[ホストファイル・ブロックデバイス・分散ストレージなど]

    App --> FS --> Driver
    Driver -->|要求とバッファーをdescriptorへ登録| Queue
    Queue -->|通知| QDev
    QDev --> Block --> Backend
    Backend -. 完了 .-> Block
    Block -. 完了通知 .-> QDev
    QDev -. used ring・割り込みなど .-> Queue
    Queue -. 完了を受け取る .-> Driver
```

ゲストドライバーは読み書き要求とデータバッファーの情報をvirtqueueへ登録し、デバイス側へ通知します。QEMUのvirtioデバイスが要求を受け取ると、QEMU block layerを通じてバックエンドへ処理を発行します。読み込みならデータをゲストへ返し、書き込みならバックエンドへの書き込み完了後にvirtqueueを通してゲストへ完了を通知します。

ここでの書き込み完了は、必ずしもデータが物理媒体へ永続化されたことを意味しません。ゲストのflush要求をどう扱うか、QEMUのwrite cacheとバックエンドのcache設定などで永続性が変わります。

バックエンドは、イメージファイル、ホストのブロックデバイス、ネットワークストレージなどです。イメージファイルを使う場合は、イメージ形式の処理に加えてホストのファイルシステムやストレージデバイスも経由します。分散ストレージでは、構成によって専用ライブラリーなどを経由するため、すべての構成がホストのローカルブロック層を通るとは限りません。

ここで`virtio-blk`はゲストに見せるデバイス形式、QEMU block layerのバックエンドはホスト側の保存先と処理方法です。両者は独立して選びます。virtqueueは共有メモリー上で要求を交換しますが、データコピーの有無や通知方法、処理スレッド数はQEMU・バックエンド・設定によって異なり、常にコピーがないとは限りません。ネットワークの`vhost-net`と同じように、通常のQEMU virtio-blk経路を一律にvhostが処理すると考えないでください。

## ネットワークI/O

ゲストに`virtio-net`を見せる構成では、ゲストのネットワークスタックからvirtioドライバーへ渡されたパケットが、共有メモリー上の送受信virtqueueを通ってホスト側のbackendへ届きます。ディスクI/Oと同じく、`virtio-net`はゲストから見えるNICの形式で、TAPやOpen vSwitchはホスト側の接続・転送を担います。KVM自体はパケットを転送する仮想スイッチではありません。

```mermaid
flowchart LR
    Guest[ゲストのアプリケーションとネットワークスタック]
    Driver[virtio-netドライバー]
    Queue[共有メモリー上のTX/RX virtqueue]
    QEMU[QEMUのvirtio-net backend]
    Vhost[vhost-net kernel backend]
    Tap[ホストのTAP interface]
    OVS[Open vSwitch bridgeとdatapath]
    Uplink[物理NIC・トンネル・別のVMなど]

    Guest <-->|送受信パケット| Driver
    Driver <-->|descriptor・ring・通知| Queue
    Queue -->|QEMUで処理する場合| QEMU
    Queue -->|vhost-netで処理する場合| Vhost
    QEMU <-->|TAP file descriptor| Tap
    Vhost <-->|TAPを含むカーネルネットワーク経路| Tap
    Tap <-->|Ethernet frame| OVS
    OVS <-->|flowに応じて転送| Uplink
```

ゲストから外へ送るときは、ゲストのアプリケーションとネットワークスタックがパケットを作り、`virtio-net`ドライバーがTX virtqueueへ送信バッファーを登録します。ホスト側backendがそれを取り出してTAP interfaceへ渡すと、TAPがホスト上のEthernet interfaceとしてパケットをLinuxネットワーク経路へ渡します。TAPがOVS bridgeに接続されている場合、OVS datapathが設定済みflowに従って、宛先VM、物理ネットワーク、トンネルなどへ転送します。

外からゲストへ届くパケットは逆向きに進みます。OVS datapathがTAP portへ転送し、QEMUまたはvhost-net backendがゲストのRX virtqueueへパケットを格納してゲストへ通知します。virtqueueの通知はまとめたり抑制したりできるため、必ずしもパケットごとにQEMUへのVM exitや割り込みが発生するわけではありません。実際の通知やコピーの有無はデバイス機能、backend、設定で異なります。

QEMUのユーザー空間でvirtqueueとTAPのI/Oを処理する構成に加えて、`vhost-net`を使うとvirtio-netのデータ処理の一部をLinuxカーネルへ移せます。QEMU/libvirtは引き続きデバイスの構成やVMの管理を行いますが、パケットごとの処理がQEMUユーザー空間へ往復する量を減らせます。vhost-netを使っても、TAPがOVSへ接続されている場合のOVS転送は別の層で続きます。

このTAP経由の流れは一般的な接続例です。構成によってホスト側の接続方式は異なります。

| 接続方式 | パケット経路の特徴 |
| --- | --- |
| QEMU backend + TAP | QEMUユーザー空間がvirtqueueのI/Oを扱い、TAPからLinuxネットワークやOVSへ渡す |
| vhost-net + TAP | virtio-netのデータ処理の一部をカーネルへ移し、TAPやOVSへの接続は維持する |
| vhost-user | virtqueueを外部プロセスへ渡す。OVS-DPDKなどではTAPを経由しないデータパスを構成できる |
| SR-IOV VF passthrough | 物理NICのVFをゲストへ直接割り当てるため、通常のQEMU virtio-netとホストOVS datapathを迂回する |
| QEMU user networking | QEMU内のユーザーモードネットワークとNATを使う。TAP/OVSへ直接接続する構成とは別の方式 |

OpenStackの一般的なTAP/OVS構成では、Nova/libvirtがゲストNICとホストVIFを接続し、Neutron OVS agentがbridgeやflowを設定します。パケットごとの転送はagentやnova-computeのプロセスが行うのではなく、ホスト上のOVS datapathが担います。VIF種別によってはvhost-userやSR-IOVなど別の経路になります。詳しくは[Nova・Neutronとlibvirt・QEMUの関係](./nova-neutron-libvirt-qemu.md)を参照してください。

`virtio-net`のmultiqueueは、TX/RX queue pairを複数用意して複数CPUでパケットを並行処理できるようにする機能です。スループット向上に役立つ場合がありますが、ゲスト・QEMU・backend側の設定と対応が必要で、ホストやゲストのCPU消費も増えます。OpenStackでの設定例は[NovaのNetworking with Neutron](https://docs.openstack.org/nova/2026.2/admin/networking.html#virtio-net-multiqueue)を参照してください。

## GPU

GPUの仮想化では、ゲストに見せるGPUデバイスと、描画や計算を実際に処理するホスト側の仕組みを分けて考えます。QEMUの仮想ディスプレイは、ゲストOSに画面出力用のデバイスを見せる仕組みです。物理GPUをゲストへ割り当てたり、そのGPUの機能を使わせたりすることとは別です。VNCやSPICEは画面の表示・操作を運ぶ仕組みであり、それ自体がGPUアクセラレーションを提供するわけではありません。

virtio-gpuの3D accelerationは、主にOpenGLやVulkanなどの描画APIを仮想化する仕組みです。CUDAやROCmなどのGPU計算を使う場合は、目的のAPIとguest driverに対応したPCI passthroughまたはvGPUが必要です。

| 方式 | ゲストに見えるもの | GPU処理の場所と特徴 |
| --- | --- | --- |
| 仮想ディスプレイ | QEMUの仮想VGAなど | 基本的な画面出力用デバイス。通常、物理GPUの機能をゲストへ直接提供しない |
| virtio-gpu 2D | virtio-gpuデバイス | QEMUが2D操作を処理する。3D描画にはゲスト内のソフトウェアrendererが必要 |
| virtio-gpu 3D | virtio-gpuと対応するゲストdriver | ゲストの描画要求をホスト側rendererへ渡す。ホスト側の構成によって物理GPUを描画に使えるが、ゲストにPCI GPUそのものを見せるわけではない |
| PCI passthrough | 割り当てられた物理GPU | VFIOとIOMMUを介してGPUをゲストへ直接割り当てる。GPUの利用は基本的にそのゲストが占有する |
| vGPU | ベンダーが提供する仮想GPU・mediated device・SR-IOV VFなど | 対応GPUとベンダーdriverがGPU資源を分割し、複数ゲストで共有する。利用可能なprofileや機能は製品ごとに異なる |

### virtio-gpu

ゲストのアプリケーションはゲストOSのgraphics stackとvirtio-gpu driverを通じて、共有virtqueueへ描画要求やresource情報を渡します。QEMUのvirtio-gpu backendは要求と画面出力を扱い、表示内容をQEMUのdisplay backendへ渡します。2D backendは基本的な2D操作を処理し、3D描画はゲスト内のソフトウェアrendererが担当します。3D accelerationを構成した場合は、たとえばvirglrendererがゲストのOpenGL要求をホスト側rendererへ橋渡しします。対応する構成では、Venus protocolを使ったVulkanの経路もあります。ホスト側rendererは物理GPUを利用する構成と、ソフトウェアrendererを使う構成があります。

この方式ではゲストにvirtio-gpuが見え、ホスト側rendererが描画要求を処理します。rendererが物理GPUを使うかsoftware rendererを使うかはホストの構成によります。GPUのPCI deviceをゲストに直接割り当てるPCI passthroughとは異なります。3D accelerationはゲストからの描画要求をホスト側graphics stackへ渡すため、QEMUは信頼できるゲストでのみ使うよう注意を促しています。QEMUにはgraphics stackを別プロセスで動かすvhost-user backendもありますが、分離の効果はそのプロセスの権限や隔離設定にもよります。

### PCI passthroughとvGPU

**PCI passthrough**では、ホスト上のGPUをVFIOでゲストへ割り当て、ゲストOSは通常のGPU driverでデバイスを使います。GPUのDMAはIOMMUで制御し、IntelではVT-d、AMDではAMD-Viがその基盤になります。ホスト側でIOMMUを有効にし、割り当てるGPUをホストの通常driverから切り離せることが前提です。割り当て中は一般にホスト側でそのGPUを同時利用できません。IOMMU group、GPUの関連PCI function（音声functionなど）、device reset対応やファームウェアも、割り当て可能性に影響します。

**vGPU**は、GPUとベンダーsoftwareが提供する方法で物理GPUの資源を仮想化し、複数の仮想デバイスとしてゲストへ提供します。Linux mediated device frameworkを使う方式では、ホスト上のGPU driverが対応するdevice typeを提供し、libvirt/QEMUがそのdeviceをゲストへ接続します。SR-IOV対応GPUではVirtual Functionを作ってゲストへ割り当てる方式もあります。どの方式が使えるか、GPUメモリー量や性能をどう割り当てるか、ライセンスや移行に対応するかはGPU製品とdriverに依存します。

| 経路 | 概略 |
| --- | --- |
| virtio-gpu | ゲストgraphics stack → virtio-gpu driver/virtqueue → QEMUまたはgraphics backend → ホストrenderer/GPU → 仮想画面 |
| PCI passthrough | ゲストGPU driver → VFIOで割り当てたPCI device → IOMMUでDMAを制御 → 物理GPU |
| vGPU | ゲストGPU driver → 割り当てられたvGPU device → GPU vendorの仮想化backend → 物理GPUの共有資源 |

OpenStackでは、物理PCI deviceの割り当てとvGPUの割り当てを別のresourceとしてNovaに構成します。物理PCI passthroughではCompute上のPCI deviceを登録し、aliasなどでインスタンスから要求します。vGPUでは利用可能なGPU typeを登録し、要求されたtypeに合うGPU資源をスケジュールします。詳しい設定は[NovaのPCI passthrough](https://docs.openstack.org/nova/2026.2/admin/pci-passthrough.html)と[Novaのvirtual GPU](https://docs.openstack.org/nova/2026.2/admin/virtual-gpu.html)を参照してください。

Nova 2026.2のvGPU機能はlibvirt/KVM driver向けです。このリポジトリで参照しているNova設定は`virt_type = qemu`で、PCI deviceやvGPUの割り当ても定義していません。そのため、この設定はGPU割り当ての構成例ではありません。PCI deviceやvGPUのライブマイグレーション可否は一律ではなく、GPU、driver、QEMU/libvirt、Novaの対応条件を個別に確認します。[libvirt/QEMUのライブマイグレーション](./live-migration-libvirt-qemu.md)も参照してください。

## KVMを使う構成とQEMUのソフトウェア実行

QEMUはTCGなどのアクセラレーターを持ち、QEMU system emulator単体でもゲストCPUをソフトウェアでエミュレートできます。KVMを使う場合は、CPUの仮想化機能、BIOS/UEFIでの有効化、`kvm`とCPU別モジュール、`/dev/kvm`へのアクセスが必要です。

OpenStack Novaのlibvirt driverでは、`[libvirt] virt_type = kvm`がKVMを使う構成、`virt_type = qemu`がQEMUによるソフトウェア実行を選びます。`qemu-kvm`パッケージをインストールしただけでは、NovaがKVMを選択したことにはなりません。

このリポジトリの[2026.2設定](../../2026.2/opt/nova/nova-compute.conf)は`compute_driver = libvirt.LibvirtDriver`と`virt_type = qemu`を指定しています。そのため、この設定で選ばれるドメイン種別は`qemu`です。[セットアップスクリプト](../../2026.2/opt/scripts/setup-compute.sh)は`qemu-kvm`パッケージも入れますが、実行方式の選択は`virt_type`で確認します。

## 参考資料

- [QEMU: About](https://www.qemu.org/docs/master/about/)
- [QEMU: System Emulation](https://www.qemu.org/docs/master/system/introduction.html)
- [Intel: 64 and IA-32 Architectures Software Developer Manuals](https://www.intel.com/content/www/us/en/developer/articles/technical/intel-sdm.html)
- [AMD: AMD64 Architecture Programmer's Manual, Volume 2: System Programming](https://www.amd.com/content/dam/amd/en/documents/processor-tech-docs/programmer-references/24593.pdf)
- [Linux Kernel: KVM for x86 systems](https://docs.kernel.org/virt/kvm/x86/index.html)
- [Linux Kernel: Transparent Hugepage Support](https://docs.kernel.org/admin-guide/mm/transhuge.html)
- [Linux KVM API](https://docs.kernel.org/virt/kvm/api.html)
- [QEMU: VirtIO Devices](https://www.qemu.org/docs/master/system/devices/virtio/index.html)
- [QEMU: VirtIO GPU](https://www.qemu.org/docs/master/system/devices/virtio/virtio-gpu.html)
- [QEMU: Network emulation](https://www.qemu.org/docs/master/system/devices/net.html)
- [Linux Kernel: TUN/TAP device driver](https://docs.kernel.org/networking/tuntap.html)
- [libvirt: Host device management](https://www.libvirt.org/drvnodedev.html)
- [libvirt: Domain XML format](https://www.libvirt.org/formatdomain.html)
- [QEMU: Block device options](https://www.qemu.org/docs/master/system/invocation.html#block-device-options)
- [QEMU: Memory backend options](https://www.qemu.org/docs/master/system/invocation.html#generic-object-creation)
- [QEMU: Disk cache options](https://www.qemu.org/docs/master/system/qemu-manpage.html)
- [Nova 2026.2: Huge pages](https://docs.openstack.org/nova/2026.2/admin/huge-pages.html)
- [Nova 2026.2: File-backed memory](https://docs.openstack.org/nova/2026.2/admin/file-backed-memory.html)
- [Nova 2026.2: `hw:mem_page_size`](https://docs.openstack.org/nova/2026.2/configuration/extra-specs.html#hw-mem-page-size)
- [virtioの仕組み](./virtio.md)
- [Nova・Neutronとlibvirt・QEMUの関係](./nova-neutron-libvirt-qemu.md)
- [Nova 2026.2: Networking with Neutron](https://docs.openstack.org/nova/2026.2/admin/networking.html)
- [Nova 2026.2: PCI passthrough](https://docs.openstack.org/nova/2026.2/admin/pci-passthrough.html)
- [Nova 2026.2: Virtual GPU](https://docs.openstack.org/nova/2026.2/admin/virtual-gpu.html)
- [Nova 2026.2: KVM](https://docs.openstack.org/nova/2026.2/admin/configuration/hypervisor-kvm.html)
- [Nova 2026.2: QEMU](https://docs.openstack.org/nova/2026.2/admin/configuration/hypervisor-qemu.html)
