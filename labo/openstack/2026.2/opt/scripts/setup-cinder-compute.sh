#!/bin/bash -xe

dnf install -y nfs-utils
install -o root -g root -m 0644 /opt/openstack/nova/nova.conf /etc/nova/nova.conf

# Nova mounts NFS shares when a volume is attached. QEMU's default private
# mount namespace cannot see those mounts if the guest was already running.
qemu_conf=/etc/libvirt/qemu.conf
if grep -Eq '^[[:space:]]*namespaces[[:space:]]*=' "${qemu_conf}"; then
	if ! grep -Eq '^[[:space:]]*namespaces[[:space:]]*=[[:space:]]*\[\][[:space:]]*$' "${qemu_conf}"; then
		sed -i -E 's|^[[:space:]]*namespaces[[:space:]]*=.*$|namespaces = []|' "${qemu_conf}"
		systemctl restart libvirtd
	fi
else
	printf '\nnamespaces = []\n' >> "${qemu_conf}"
	systemctl restart libvirtd
fi

restart_if_active() {
	local unit="$1"
	if systemctl is-active --quiet "${unit}"; then
		systemctl restart "${unit}"
	fi
}

case "$(hostname -s)" in
	openstack-hv2)
		restart_if_active nova-compute
		;;
	openstack-allinone)
		restart_if_active nova-api
		restart_if_active nova-scheduler
		restart_if_active nova-conductor
		restart_if_active nova-compute
		;;
	*)
		echo "Unexpected compute hostname: $(hostname -s)" >&2
		exit 1
		;;
esac
