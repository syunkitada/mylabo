# DHCP agentとmetadata agentの仕組み

NeutronのDHCP agentはゲストにIP設定などを配布します。Metadata agentはゲストからのインスタンス情報要求をNova metadata APIへ中継します。どちらもQEMUの中で動くものではなく、ゲストNICから届く通信をホスト側で扱うサービスです。

## DHCP agent

Neutronの従来型agent構成では、DHCP agentがネットワークごとの`qdhcp-<network-id>` network namespaceを作り、その中で`dnsmasq`を動かします。namespace内のDHCP portは、L2 agentが構成するネットワークへ接続されます。VMのDHCP broadcastは、ゲストNIC、QEMU/vhost、ホストVIF、Open vSwitchを通って`dnsmasq`へ届きます。

```mermaid
flowchart LR
    Guest[ゲストOSのDHCP client]
    Virtio[virtio-net]
    QEMU[QEMU / vhost backend]
    Tap[ホストVIF / TAP]
    OVS[Open vSwitch]
    Qdhcp[qdhcp namespace]
    Dnsmasq[dnsmasq]

    Guest --> Virtio --> QEMU --> Tap --> OVS --> Qdhcp --> Dnsmasq
    Dnsmasq -->|lease・gateway・DNS・route| Qdhcp
    Qdhcp --> OVS --> Tap --> QEMU --> Virtio --> Guest
```

`dnsmasq`はNeutronのportやsubnet情報に基づいて、MACアドレスに対応する固定IPやDHCP optionを返します。optionにはgateway、DNS server、domain、必要なhost routeなどが含まれます。DHCP agentのdriverは通常`dnsmasq`ですが、利用可能なdriverやoptionは設定で変わります。

## Metadata service

インスタンスは通常`http://169.254.169.254`へHTTP要求を送り、Novaが提供するinstance metadata、user data、vendor dataなどを取得します。Open vSwitchやLinux BridgeのNeutron構成では、要求はゲストのrouteに応じてrouter namespaceまたはDHCP namespaceのmetadata proxyへ届きます。

```mermaid
sequenceDiagram
    participant Guest as ゲストOS
    participant NsProxy as qrouter / qdhcp namespaceのproxy
    participant Agent as neutron-metadata-agent
    participant Server as neutron-server
    participant Nova as nova metadata API

    Guest->>NsProxy: GET 169.254.169.254
    NsProxy->>Agent: instance IPとnetwork / router情報を渡す
    Agent->>Server: port情報からinstanceを特定
    Server-->>Agent: instance IDなど
    Agent->>Nova: 署名付きinstance情報で転送
    Nova-->>Agent: metadata / user dataなど
    Agent-->>NsProxy: HTTP response
    NsProxy-->>Guest: HTTP response
```

Namespace内のproxyは要求にinstance IPとnetwork/router情報を付け、metadata agentへ渡します。Metadata agentはNeutronのport情報からinstanceを識別し、Nova metadata APIへ要求を転送します。Neutronは共有secretでinstance ID headerに署名し、Nova metadata APIがその署名を検証します。応答はmetadata agentとnamespace内のproxyを通ってゲストへ戻ります。

Routerがないisolated networkでは、DHCP agentの`enable_isolated_metadata`を使って、DHCP optionでmetadata addressへのhost routeをゲストへ配る構成があります。この経路ではDHCP namespace側のproxyが要求を扱います。ネットワークbackendやmetadata構成が違えば経路も変わります。

## このリポジトリでの状態

2026.2の[DHCP agent設定](../../2026.2/opt/neutron/dhcp_agent.ini)ではOVS interface driverとDnsmasq driverを指定し、[setup-compute.sh](../../2026.2/opt/scripts/setup-compute.sh)が`neutron-dhcp-agent`を起動します。このDHCP agentがNeutron構成でアドレスを配布します。[metadata agent設定](../../2026.2/opt/neutron/metadata_agent.ini)は空で、`neutron-metadata-agent`も起動しません。そのため、このページのDHCP agentの説明は2026.2構成にも当てはまり、metadata agentの説明はOpenStack一般の構成例です。

また、OVN backendではmetadata proxyの実装が`neutron-ovn-metadata-agent`や`neutron-ovn-agent`のmetadata extensionになる場合があります。ここでは、このリポジトリのML2設定に近いOpen vSwitch agent方式を中心に説明しました。

## 参考資料

- [Neutron 2026.2: ML2 agents](https://docs.openstack.org/neutron/2026.2/admin/config-ml2.html)
- [Neutron 2026.2: DHCP agent configuration](https://docs.openstack.org/neutron/2026.2/configuration/dhcp-agent.html)
- [Neutron 2026.2: Metadata agent configuration](https://docs.openstack.org/neutron/2026.2/configuration/metadata-agent.html)
- [Neutron 2026.2: Metadata service caching and lookup](https://docs.openstack.org/neutron/2026.2/admin/config-metadata-caching.html)
- [Nova 2026.2: Metadata service](https://docs.openstack.org/nova/2026.2/admin/metadata-service.html)
- [Nova metadataの仕組み](https://docs.openstack.org/nova/2026.2/user/metadata.html)
