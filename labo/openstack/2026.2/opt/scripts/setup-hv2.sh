#!/bin/bash -xe

HV_IP=$(ip -4 -o addr show dev eth0 | awk '{split($4, address, "/"); print address[1]}')
if [[ -z "${HV_IP}" ]]; then
	echo "Could not determine the HV2 address on eth0." >&2
	exit 1
fi

hostname openstack-hv2

dnf install -y \
	https://mirror.stream.centos.org/SIGs/9-stream/nfv/x86_64/openvswitch-2/Packages/o/openvswitch3.1-3.1.0-65.el9s.x86_64.rpm \
	https://mirror.stream.centos.org/SIGs/9-stream/nfv/x86_64/openvswitch-2/Packages/o/openvswitch-selinux-extra-policy-1.0-31.el9s.noarch.rpm \
	dnsmasq

dnf config-manager --set-enabled crb
dnf install -y genisoimage qemu-kvm libvirt libvirt-devel gcc nfs-utils

for service_name in neutron nova; do
	useradd "${service_name}" || echo "${service_name} already exists"
done

# The source checkouts are owned by the host user; allow root-run PBR builds to inspect these clones.
git config --global --add safe.directory /opt/osrepos/openstack_neutron
git config --global --add safe.directory /opt/osrepos/openstack_nova

prepare_build_tree() {
	local repository_path="$1"
	local build_path="/tmp/${repository_path##*/}-build"
	local commit

	commit=$(git -C "${repository_path}" rev-parse HEAD)
	rm -rf "${build_path}"
	git clone --shared --no-checkout "${repository_path}" "${build_path}"
	git -C "${build_path}" checkout --detach "${commit}"
	printf '%s\n' "${build_path}"
}

source_fingerprint() {
	local repository_path="$1"
	local requirements_path="$2"
	local repository_commit requirements_commit requirements_hash

	repository_commit=$(git -C "${repository_path}" rev-parse HEAD)
	requirements_commit=$(git -C /opt/osrepos/openstack_requirements rev-parse HEAD)
	requirements_hash=$(sha256sum "${requirements_path}" | awk '{print $1}')
	printf '%s:%s:%s\n' "${repository_commit}" "${requirements_commit}" "${requirements_hash}"
}

restart_unit_bounded() {
	local unit="$1"
	local state

	systemctl stop --no-block "${unit}" || true
	for attempt in $(seq 1 20); do
		state=$(systemctl show -p ActiveState --value "${unit}")
		if [[ "${state}" == inactive || "${state}" == failed ]]; then
			break
		fi
		sleep 1
	done
	if [[ "${state}" != inactive && "${state}" != failed ]]; then
		if [[ "${state}" == deactivating ]]; then
			# A graceful stop can hang here; kill only after a bounded stop wait.
			systemctl kill --kill-whom=main --signal=SIGKILL "${unit}" || true
		else
			echo "${unit} did not enter a stopped state (state=${state})." >&2
			return 1
		fi
		for attempt in $(seq 1 10); do
			state=$(systemctl show -p ActiveState --value "${unit}")
			if [[ "${state}" == inactive || "${state}" == failed ]]; then
				break
			fi
			sleep 1
		done
	fi
	if [[ "${state}" != inactive && "${state}" != failed ]]; then
		echo "Timed out waiting for ${unit} to stop before restarting it." >&2
		return 1
	fi
	systemctl reset-failed "${unit}" || true
	systemctl start "${unit}"
	for attempt in $(seq 1 30); do
		if systemctl is-active --quiet "${unit}"; then
			return 0
		fi
		sleep 1
	done
	echo "Timed out waiting for ${unit} to become active after restart." >&2
	return 1
}

NEUTRON_FINGERPRINT=$(source_fingerprint \
	/opt/osrepos/openstack_neutron /opt/openstack/neutron/requirements.txt)
neutron_package_changed=0
if [[ ! -x /opt/neutron/bin/neutron-openvswitch-agent ]] ||
	[[ ! -f /opt/neutron/.openstack-source-fingerprint ]] ||
	[[ "$(cat /opt/neutron/.openstack-source-fingerprint)" != "${NEUTRON_FINGERPRINT}" ]]; then
	python3.12 -m venv --system-site-packages /opt/neutron
	/opt/neutron/bin/pip install -U pip
	NEUTRON_BUILD_DIR=$(prepare_build_tree /opt/osrepos/openstack_neutron)
	cd "${NEUTRON_BUILD_DIR}"
	/opt/neutron/bin/pip install --upgrade --force-reinstall . \
		-c /opt/osrepos/openstack_requirements/upper-constraints.txt \
		-r requirements.txt \
		-r /opt/openstack/neutron/requirements.txt
	printf '%s\n' "${NEUTRON_FINGERPRINT}" > /opt/neutron/.openstack-source-fingerprint
	neutron_package_changed=1
fi

NOVA_FINGERPRINT=$(source_fingerprint \
	/opt/osrepos/openstack_nova /opt/openstack/nova/requirements.txt)
nova_package_changed=0
if [[ ! -x /opt/nova/bin/nova-compute ]] ||
	[[ ! -f /opt/nova/.openstack-source-fingerprint ]] ||
	[[ "$(cat /opt/nova/.openstack-source-fingerprint)" != "${NOVA_FINGERPRINT}" ]]; then
	python3.12 -m venv --system-site-packages /opt/nova
	/opt/nova/bin/pip install -U pip
	NOVA_BUILD_DIR=$(prepare_build_tree /opt/osrepos/openstack_nova)
	cd "${NOVA_BUILD_DIR}"
	/opt/nova/bin/pip install --upgrade --force-reinstall . \
		-c /opt/osrepos/openstack_requirements/upper-constraints.txt \
		-r requirements.txt \
		-r /opt/openstack/nova/requirements.txt
	printf '%s\n' "${NOVA_FINGERPRINT}" > /opt/nova/.openstack-source-fingerprint
	nova_package_changed=1
fi

/opt/nova/bin/pip install libvirt-python

mkdir -p /etc/neutron/plugins/ml2 /etc/nova /var/log/neutron /var/log/nova
mkdir -p /var/lib/neutron /var/lib/nova/instances
chown nova:nova /var/lib/nova/instances

cp /opt/openstack/neutron/rootwrap.conf /etc/neutron/rootwrap.conf
cp /opt/openstack/neutron/neutron.conf /etc/neutron/neutron.conf
cp /opt/openstack/neutron/ml2_conf.ini /etc/neutron/plugins/ml2/ml2_conf.ini
cp /opt/openstack/neutron/openvswitch_agent.ini /etc/neutron/plugins/ml2/openvswitch_agent.ini
sed "s/__HV_IP__/${HV_IP}/g" \
	/opt/openstack/neutron/openvswitch_agent_hv2.ini \
	> /etc/neutron/plugins/ml2/openvswitch_agent_hv2.ini
cp /opt/openstack/neutron/neutron-hv2.conf /etc/neutron/neutron-hv2.conf

cp /opt/openstack/nova/rootwrap.conf /etc/nova/rootwrap.conf
cp /opt/openstack/nova/nova.conf /etc/nova/nova.conf
sed "s/__HV_IP__/${HV_IP}/g" \
	/opt/openstack/nova/nova-compute.conf \
	> /etc/nova/nova-compute.conf
sed "s/__HV_IP__/${HV_IP}/g" \
	/opt/openstack/nova/nova-hv2.conf \
	> /etc/nova/nova-hv2.conf
test -L /usr/bin/nova-rootwrap || ln -s /opt/nova/bin/nova-rootwrap /usr/bin/nova-rootwrap
usermod -aG libvirt nova
chown -R nova:nova /var/log/nova /var/lib/nova
cat > /etc/sudoers.d/nova-rootwrap <<'EOF'
Defaults:nova !requiretty
nova ALL=(root) NOPASSWD: /usr/bin/nova-rootwrap /etc/nova/rootwrap.conf *
EOF
chmod 0440 /etc/sudoers.d/nova-rootwrap
visudo -cf /etc/sudoers.d/nova-rootwrap

# Do not autostart libvirt's unused NAT network on this Neutron-backed compute.
mkdir -p /etc/libvirt/qemu/networks/autostart
rm -f /etc/libvirt/qemu/networks/autostart/default.xml
libvirt_config_tmp=$(mktemp)
cat > "${libvirt_config_tmp}" <<EOF
host_uuid = "6d92f26f-7257-4d40-bc45-25f42d900002"
listen_tcp = 1
listen_tls = 0
tcp_port = "16509"
listen_addr = "${HV_IP}"
auth_tcp = "none"
EOF
libvirt_config_changed=0
if ! cmp -s "${libvirt_config_tmp}" /etc/libvirt/libvirtd.conf; then
	install -m 0644 "${libvirt_config_tmp}" /etc/libvirt/libvirtd.conf
	libvirt_config_changed=1
fi
rm -f "${libvirt_config_tmp}"
mkdir -p /etc/systemd/system/libvirtd-tcp.socket.d
libvirt_socket_tmp=$(mktemp)
cat > "${libvirt_socket_tmp}" <<EOF
[Socket]
ListenStream=
ListenStream=${HV_IP}:16509
EOF
libvirt_socket_changed=0
if ! cmp -s "${libvirt_socket_tmp}" /etc/systemd/system/libvirtd-tcp.socket.d/listen-hv2.conf; then
	install -m 0644 "${libvirt_socket_tmp}" /etc/systemd/system/libvirtd-tcp.socket.d/listen-hv2.conf
	libvirt_socket_changed=1
fi
rm -f "${libvirt_socket_tmp}"
systemctl daemon-reload

systemctl start openvswitch
systemctl enable libvirtd-tcp.socket
if [[ "${libvirt_socket_changed}" == 1 ]] ||
	[[ "${libvirt_config_changed}" == 1 ]] ||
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

if ! systemctl is-active --quiet neutron-openvswitch-agent; then
	if systemctl cat neutron-openvswitch-agent >/dev/null 2>&1; then
		systemctl reset-failed neutron-openvswitch-agent || true
		systemctl start neutron-openvswitch-agent
	else
		systemd-run --unit neutron-openvswitch-agent -- \
			/opt/neutron/bin/neutron-openvswitch-agent \
			--config-file /etc/neutron/neutron.conf \
			--config-file /etc/neutron/plugins/ml2/ml2_conf.ini \
			--config-file /etc/neutron/plugins/ml2/openvswitch_agent.ini \
			--config-file /etc/neutron/neutron-hv2.conf \
			--config-file /etc/neutron/plugins/ml2/openvswitch_agent_hv2.ini
	fi
elif [[ "${neutron_package_changed}" == 1 ]]; then
	restart_unit_bounded neutron-openvswitch-agent
fi

for attempt in $(seq 1 30); do
	if ovs-vsctl br-exists br-int && ovs-vsctl br-exists br-tun; then
		break
	fi
	sleep 1
done
ovs-vsctl br-exists br-int
ovs-vsctl br-exists br-tun
ip link set br-int up
ip link set br-tun up

if ! systemctl is-active --quiet nova-compute; then
	if systemctl cat nova-compute >/dev/null 2>&1; then
		systemctl reset-failed nova-compute || true
		if ! systemctl start nova-compute; then
			systemctl reset-failed nova-compute || true
			systemd-run --unit nova-compute --uid=nova --gid=nova \
				--property=SupplementaryGroups=libvirt -- \
				/opt/nova/bin/nova-compute \
				--config-file /etc/nova/nova.conf \
				--config-file /etc/nova/nova-compute.conf \
				--config-file /etc/nova/nova-hv2.conf
		fi
	else
		systemd-run --unit nova-compute --uid=nova --gid=nova \
			--property=SupplementaryGroups=libvirt -- \
			/opt/nova/bin/nova-compute \
			--config-file /etc/nova/nova.conf \
			--config-file /etc/nova/nova-compute.conf \
			--config-file /etc/nova/nova-hv2.conf
	fi
elif [[ "${nova_package_changed}" == 1 ]]; then
	restart_unit_bounded nova-compute
fi

/opt/nova/bin/nova-manage \
	--config-file /etc/nova/nova.conf \
	--config-file /etc/nova/nova-compute.conf \
	--config-file /etc/nova/nova-hv2.conf \
	cell_v2 discover_hosts --verbose

rm -rf /tmp/openstack_neutron-build /tmp/openstack_nova-build
