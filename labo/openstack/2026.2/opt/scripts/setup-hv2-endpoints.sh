#!/bin/bash -xe

source /opt/openstack/envrc

declare -A endpoint_urls=(
	[identity]="http://openstack-allinone:5000/v3/"
	[image]="http://openstack-allinone:9292"
	[network]="http://openstack-allinone:9696"
	[placement]="http://openstack-allinone:8778"
	[compute]="http://openstack-allinone:8774/v2.1"
)

for service_type in "${!endpoint_urls[@]}"; do
	endpoint_ids=$(openstack endpoint list --service "${service_type}" -f value -c ID)
	for endpoint_id in ${endpoint_ids}; do
		openstack endpoint set --url "${endpoint_urls[${service_type}]}" "${endpoint_id}"
	done
done

cell0_uuid=$(mysql --protocol=tcp -uadmin -padminpass -N -e \
	"SELECT uuid FROM nova_api.cell_mappings WHERE name = 'cell0'")
cell1_uuid=$(mysql --protocol=tcp -uadmin -padminpass -N -e \
	"SELECT uuid FROM nova_api.cell_mappings WHERE name = 'cell1'")
if [[ -z "${cell0_uuid}" || -z "${cell1_uuid}" ]]; then
	echo "Could not find both Nova cell mappings." >&2
	exit 1
fi

/opt/nova/bin/nova-manage --config-file /etc/nova/nova.conf cell_v2 update_cell \
	--cell_uuid "${cell0_uuid}" \
	--database_connection "mysql+pymysql://admin:adminpass@openstack-allinone:3306/nova_cell0" \
	--transport-url "none:/"
/opt/nova/bin/nova-manage --config-file /etc/nova/nova.conf cell_v2 update_cell \
	--cell_uuid "${cell1_uuid}" \
	--database_connection "mysql+pymysql://admin:adminpass@openstack-allinone:3306/nova" \
	--transport-url "rabbit://admin:adminpass@openstack-allinone:5672//nova"
