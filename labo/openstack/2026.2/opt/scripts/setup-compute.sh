#!/bin/bash -xe

source /opt/openstack/envrc

HV_IP=$(ip -4 -o addr show dev eth0 | awk '{split($4, address, "/"); print address[1]}')
if [[ -z "${HV_IP}" ]]; then
	echo "Could not determine the primary HV address on eth0." >&2
	exit 1
fi

# ----------------------------------------------------------------------------------------------------
# neuton-openvswitch-agent
# ----------------------------------------------------------------------------------------------------

dnf install -y \
	https://mirror.stream.centos.org/SIGs/9-stream/nfv/x86_64/openvswitch-2/Packages/o/openvswitch3.1-3.1.0-65.el9s.x86_64.rpm \
	https://mirror.stream.centos.org/SIGs/9-stream/nfv/x86_64/openvswitch-2/Packages/o/openvswitch-selinux-extra-policy-1.0-31.el9s.noarch.rpm \
	dnsmasq

sed "s/__HV_IP__/${HV_IP}/g" \
	/opt/openstack/neutron/openvswitch_agent.ini \
	> /etc/neutron/plugins/ml2/openvswitch_agent.ini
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

configure_network_gateway() {
	local network_name="$1"
	local interface_name="$2"
	local subnet_cidr="$3"
	local gateway_ip="$4"
	local dhcp_agents dhcp_ports port_id port_name vlan_id

	dhcp_agents=$(openstack network agent list --network "${network_name}" -f value -c ID)
	if ! echo "${dhcp_agents}" | grep -Fqx "${DHCP_AGENT_ID}"; then
		openstack network agent add network --dhcp "${DHCP_AGENT_ID}" "${network_name}"
	fi

	# Wait for the DHCP port and its local OVS VLAN to become available.
	vlan_id=""
	for attempt in $(seq 1 30); do
		dhcp_ports=$(openstack port list --network "${network_name}" -f value -c ID)
		for port_id in ${dhcp_ports}; do
			port_name="tap${port_id:0:11}"
			if ovs-vsctl port-to-br "${port_name}" >/dev/null 2>&1; then
				vlan_id=$(ovs-vsctl get Port "${port_name}" tag)
				break
			fi
		done
		if [[ -n "${vlan_id}" ]]; then
			break
		fi
		sleep 1
	done

	if [[ -z "${vlan_id}" ]]; then
		echo "Could not find an OVS DHCP port for ${network_name}." >&2
		exit 1
	fi

	ovs-vsctl --may-exist add-port br-int "${interface_name}" -- set Interface "${interface_name}" type=internal
	ovs-vsctl set Port "${interface_name}" tag="${vlan_id}"
	ip link set "${interface_name}" up
	ip address replace "${gateway_ip}/${subnet_cidr#*/}" dev "${interface_name}"

	sysctl -w net.ipv4.ip_forward=1
	iptables -C FORWARD -i "${interface_name}" -o eth0 -s "${subnet_cidr}" -j ACCEPT ||
		iptables -I FORWARD 1 -i "${interface_name}" -o eth0 -s "${subnet_cidr}" -j ACCEPT
	iptables -C FORWARD -i eth0 -o "${interface_name}" -d "${subnet_cidr}" -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT ||
		iptables -I FORWARD 1 -i eth0 -o "${interface_name}" -d "${subnet_cidr}" -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
	iptables -t nat -C POSTROUTING -s "${subnet_cidr}" -o eth0 -j MASQUERADE ||
		iptables -t nat -A POSTROUTING -s "${subnet_cidr}" -o eth0 -j MASQUERADE
}

configure_network_gateway local-net os-gw0 192.168.0.0/24 192.168.0.1
configure_network_gateway hv-net os-gw-hv 10.10.0.0/24 10.10.0.1


# ----------------------------------------------------------------------------------------------------
# nova-compute
# ----------------------------------------------------------------------------------------------------

dnf config-manager --set-enabled crb
dnf clean all
dnf install -y genisoimage qemu-kvm libvirt libvirt-devel gcc nfs-utils

/opt/nova/bin/pip install libvirt-python

sed "s/__HV_IP__/${HV_IP}/g" \
	/opt/openstack/nova/nova-compute.conf \
	> /etc/nova/nova-compute.conf

test -L /usr/bin/nova-rootwrap || ln -s /opt/nova/bin/nova-rootwrap /usr/bin/

mkdir -p /etc/systemd/system/libvirtd-tcp.socket.d
libvirt_socket_tmp=$(mktemp)
cat > "${libvirt_socket_tmp}" <<EOF
[Socket]
ListenStream=
ListenStream=${HV_IP}:16509
EOF
libvirt_socket_changed=0
if ! cmp -s "${libvirt_socket_tmp}" /etc/systemd/system/libvirtd-tcp.socket.d/listen-primary.conf; then
	install -m 0644 "${libvirt_socket_tmp}" /etc/systemd/system/libvirtd-tcp.socket.d/listen-primary.conf
	libvirt_socket_changed=1
fi
rm -f "${libvirt_socket_tmp}"

libvirt_auth_tmp=$(mktemp)
if grep -Eq '^[[:space:]]*auth_tcp[[:space:]]*=' /etc/libvirt/libvirtd.conf; then
	sed -E 's/^[[:space:]]*auth_tcp[[:space:]]*=.*/auth_tcp = "none"/' \
		/etc/libvirt/libvirtd.conf > "${libvirt_auth_tmp}"
else
	cat /etc/libvirt/libvirtd.conf > "${libvirt_auth_tmp}"
	printf '\nauth_tcp = "none"\n' >> "${libvirt_auth_tmp}"
fi
libvirt_auth_changed=0
if ! cmp -s "${libvirt_auth_tmp}" /etc/libvirt/libvirtd.conf; then
	install -m 0644 "${libvirt_auth_tmp}" /etc/libvirt/libvirtd.conf
	libvirt_auth_changed=1
fi
rm -f "${libvirt_auth_tmp}"
systemctl daemon-reload
systemctl enable libvirtd-tcp.socket
if [[ "${libvirt_socket_changed}" == 1 ]] ||
	[[ "${libvirt_auth_changed}" == 1 ]] ||
	! systemctl is-active --quiet libvirtd-tcp.socket ||
	! systemctl is-active --quiet libvirtd; then
	# QEMU guests run independently of libvirtd; restart only the control daemon.
	systemctl stop --no-block libvirtd || true
	for attempt in $(seq 1 20); do
		libvirtd_state=$(systemctl show -p ActiveState --value libvirtd)
		if [[ "${libvirtd_state}" == inactive || "${libvirtd_state}" == failed ]]; then
			break
		fi
		sleep 1
	done
	if [[ "${libvirtd_state}" != inactive && "${libvirtd_state}" != failed ]]; then
		if [[ "${libvirtd_state}" == deactivating ]]; then
			# QEMU guests run independently of libvirtd; the daemon can be stuck in SIGTERM.
			systemctl kill --kill-whom=main --signal=SIGKILL libvirtd || true
		else
			echo "libvirtd did not enter a stopped state (state=${libvirtd_state})." >&2
			exit 1
		fi
		for attempt in $(seq 1 10); do
			libvirtd_state=$(systemctl show -p ActiveState --value libvirtd)
			if [[ "${libvirtd_state}" == inactive || "${libvirtd_state}" == failed ]]; then
				break
			fi
			sleep 1
		done
	fi
	if [[ "${libvirtd_state}" != inactive && "${libvirtd_state}" != failed ]]; then
		echo "Timed out waiting for libvirtd to stop before updating its TCP socket." >&2
		exit 1
	fi
	if [[ "${libvirt_socket_changed}" == 1 ]] || ! systemctl is-active --quiet libvirtd-tcp.socket; then
		systemctl restart libvirtd-tcp.socket
	fi
	systemctl start libvirtd
fi

systemctl reset-failed nova-compute || echo 'ignored'
systemctl status nova-compute ||
	systemd-run --unit nova-compute -- \
		/opt/nova/bin/nova-compute \
		--config-file /etc/nova/nova.conf \
		--config-file /etc/nova/nova-compute.conf
systemctl restart nova-compute

sleep 20

/opt/nova/bin/nova-manage cell_v2 discover_hosts
