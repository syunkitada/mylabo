#!/bin/bash -e

if [[ $# -lt 1 || $# -gt 2 ]]; then
	echo "Usage: $0 <server> [destination-host]" >&2
	exit 2
fi

server="$1"
destination_host="${2:-openstack-hv2}"
primary_container=openstack-2026-2
case "${destination_host}" in
	openstack-allinone)
	destination_container=openstack-2026-2
	;;
	openstack-hv2)
	destination_container=openstack-2026-2-hv2
	;;
	*)
		echo "Unsupported destination host: ${destination_host}" >&2
		exit 2
		;;
esac

run_openstack() {
	local command="$1"
	shift
	docker exec "${primary_container}" bash -lc "${command}" _ "$@"
}

echo "Migrating ${server} to ${destination_host}."
run_openstack 'source /opt/openstack/adminrc && openstack server migrate --live-migration --block-migration --host "$2" --wait "$1"' \
	"${server}" "${destination_host}"

server_details=$(run_openstack \
	'source /opt/openstack/adminrc && openstack server show "$1" -f value -c OS-EXT-SRV-ATTR:host -c status' \
	"${server}")
mapfile -t server_fields <<<"${server_details}"
server_host=${server_fields[0]:-}
server_status=${server_fields[1]:-}

if [[ "${server_status}" != ACTIVE || "${server_host}" != "${destination_host}" ]]; then
	echo "VM did not become ACTIVE on ${destination_host} (status=${server_status}, host=${server_host})." >&2
	exit 1
fi

port_ids=$(run_openstack \
	'source /opt/openstack/adminrc && openstack port list --server "$1" -f value -c ID' \
	"${server}")
if [[ -z "${port_ids}" ]]; then
	echo "VM is ACTIVE on ${destination_host}; it has no Neutron ports to check."
	exit 0
fi

ports_ready() {
	local port_id port_details admin_state binding_host status
	while IFS= read -r port_id; do
		[[ -n "${port_id}" ]] || continue
		port_details=$(run_openstack \
			'source /opt/openstack/adminrc && openstack port show "$1" -f value -c admin_state_up -c binding_host_id -c status' \
			"${port_id}")
		mapfile -t port_fields <<<"${port_details}"
		admin_state=${port_fields[0]:-}
		binding_host=${port_fields[1]:-}
		status=${port_fields[2]:-}
		if [[ "${binding_host}" != "${destination_host}" ]] ||
			{ [[ "${admin_state}" == True || "${admin_state}" == true ]] && [[ "${status}" != ACTIVE ]]; }; then
			return 1
		fi
	done <<<"${port_ids}"
	return 0
}

for attempt in $(seq 1 10); do
	if ports_ready; then
		echo "VM is ACTIVE on ${destination_host} and its Neutron ports are ready."
		exit 0
	fi
	sleep 1
done

echo "Neutron ports are still not active; resynchronizing the ${destination_host} OVS agent."
docker exec "${destination_container}" bash -lc '
	systemctl restart --no-block neutron-openvswitch-agent
	for attempt in $(seq 1 15); do
		agent_state=$(systemctl show -p ActiveState --value neutron-openvswitch-agent)
		if [[ "${agent_state}" != deactivating ]]; then
			break
		fi
		sleep 1
	done
	if [[ "${agent_state}" == deactivating ]]; then
		systemctl kill --kill-whom=main --signal=SIGKILL neutron-openvswitch-agent || true
	fi
'

for attempt in $(seq 1 30); do
	if ports_ready; then
		echo "VM is ACTIVE on ${destination_host} and its Neutron ports are ready."
		exit 0
	fi
	sleep 1
done

echo "Neutron ports for ${server} did not become ready after OVS agent resynchronization." >&2
exit 1
