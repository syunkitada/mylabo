#!/bin/bash -xe

source /opt/openstack/envrc

# ----------------------------------------------------------------------------------------------------
# neuton-openvswitch-agent
# ----------------------------------------------------------------------------------------------------

dnf install -y \
	https://mirror.stream.centos.org/SIGs/9-stream/nfv/x86_64/openvswitch-2/Packages/o/openvswitch3.1-3.1.0-65.el9s.x86_64.rpm \
	https://mirror.stream.centos.org/SIGs/9-stream/nfv/x86_64/openvswitch-2/Packages/o/openvswitch-selinux-extra-policy-1.0-31.el9s.noarch.rpm \
	dnsmasq

cp /opt/openstack/neutron/openvswitch_agent.ini /etc/neutron/plugins/ml2/openvswitch_agent.ini
cp /opt/openstack/neutron/metadata_agent.ini /etc/neutron/plugins/ml2/metadata_agent.ini
cp /opt/openstack/neutron/dhcp_agent.ini /etc/neutron/plugins/ml2/dhcp_agent.ini

mkdir -p /var/lib/neutron/dhcp

systemctl start openvswitch

systemctl reset-failed neutron-openvswitch-agent || echo 'ignored'
systemctl status neutron-openvswitch-agent ||
	systemd-run --unit neutron-openvswitch-agent -- \
		/opt/neutron/bin/neutron-openvswitch-agent \
		--config-file /etc/neutron/neutron.conf \
		--config-file /etc/neutron/plugins/ml2/ml2_conf.ini \
		--config-file /etc/neutron/plugins/ml2/openvswitch_agent.ini
systemctl restart neutron-openvswitch-agent

systemctl reset-failed neutron-dhcp-agent || echo 'ignored'
systemctl status neutron-dhcp-agent ||
	systemd-run --unit neutron-dhcp-agent -- \
		/opt/neutron/bin/neutron-dhcp-agent \
		--config-file /etc/neutron/neutron.conf \
		--config-file /etc/neutron/plugins/ml2/ml2_conf.ini \
		--config-file /etc/neutron/plugins/ml2/dhcp_agent.ini
systemctl restart neutron-dhcp-agent

DHCP_AGENT_ID=""
for attempt in $(seq 1 30); do
	DHCP_AGENT_ID=$(openstack network agent list --agent-type dhcp -f value -c ID | head -n 1)
	if [[ -n "${DHCP_AGENT_ID}" ]]; then
		break
	fi
	sleep 1
done

if [[ -z "${DHCP_AGENT_ID}" ]]; then
	echo "No Neutron DHCP agent is available." >&2
	exit 1
fi

ASSIGNED_DHCP_AGENTS=$(openstack network agent list --network local-net -f value -c ID)
if ! echo "${ASSIGNED_DHCP_AGENTS}" | grep -Fqx "${DHCP_AGENT_ID}"; then
	openstack network agent add network --dhcp "${DHCP_AGENT_ID}" local-net
fi

# Give the Neutron DHCP agent time to create the local-net DHCP port.
for attempt in $(seq 1 30); do
	DHCP_PORTS=$(openstack port list --network local-net -f value -c ID)
	LOCAL_VLAN_ID=""
	for port_id in ${DHCP_PORTS}; do
		port_name="tap${port_id:0:11}"
		if ovs-vsctl port-to-br "${port_name}" >/dev/null 2>&1; then
			LOCAL_VLAN_ID=$(ovs-vsctl get Port "${port_name}" tag)
			break
		fi
	done
	if [[ -n "${LOCAL_VLAN_ID}" ]]; then
		break
	fi
	sleep 1
done

if [[ -z "${LOCAL_VLAN_ID}" ]]; then
	echo "Could not find an OVS port for local-net; DHCP network setup failed." >&2
	exit 1
fi

ovs-vsctl --may-exist add-port br-int os-gw0 -- set Interface os-gw0 type=internal
ovs-vsctl set Port os-gw0 tag="${LOCAL_VLAN_ID}"
ip link set os-gw0 up
ip address replace 192.168.0.1/24 dev os-gw0

sysctl -w net.ipv4.ip_forward=1
iptables -C FORWARD -i os-gw0 -o eth0 -s 192.168.0.0/24 -j ACCEPT ||
	iptables -I FORWARD 1 -i os-gw0 -o eth0 -s 192.168.0.0/24 -j ACCEPT
iptables -C FORWARD -i eth0 -o os-gw0 -d 192.168.0.0/24 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT ||
	iptables -I FORWARD 1 -i eth0 -o os-gw0 -d 192.168.0.0/24 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
iptables -t nat -C POSTROUTING -s 192.168.0.0/24 -o eth0 -j MASQUERADE ||
	iptables -t nat -A POSTROUTING -s 192.168.0.0/24 -o eth0 -j MASQUERADE


# ----------------------------------------------------------------------------------------------------
# nova-compute
# ----------------------------------------------------------------------------------------------------

dnf config-manager --set-enabled crb
dnf clean all
dnf install -y genisoimage qemu-kvm libvirt libvirt-devel gcc

/opt/nova/bin/pip install libvirt-python

cp /opt/openstack/nova/nova-compute.conf /etc/nova/nova-compute.conf

test -L /usr/bin/nova-rootwrap || ln -s /opt/nova/bin/nova-rootwrap /usr/bin/

systemctl start libvirtd

systemctl reset-failed nova-compute || echo 'ignored'
systemctl status nova-compute ||
	systemd-run --unit nova-compute -- \
		/opt/nova/bin/nova-compute \
		--config-file /etc/nova/nova.conf \
		--config-file /etc/nova/nova-compute.conf
systemctl restart nova-compute

sleep 20

/opt/nova/bin/nova-manage cell_v2 discover_hosts
