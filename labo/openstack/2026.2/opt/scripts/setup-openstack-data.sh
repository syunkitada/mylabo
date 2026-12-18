#!/bin/bash -xe

source /opt/openstack/envrc

image_list=$(openstack image list -f value -c Name)
if ! echo "$image_list" | grep -q cirros; then
	curl -Lo /tmp/cirros-0.5.1-x86_64-disk.img http://download.cirros-cloud.net/0.5.1/cirros-0.5.1-x86_64-disk.img
	openstack image create --public --container-format bare --disk-format qcow2 --file /tmp/cirros-0.5.1-x86_64-disk.img cirros
fi

flavor_list=$(openstack flavor list -f value -c Name)
if ! echo "$flavor_list" | grep -q 1v-512M-1G; then
	openstack flavor create --id 1 --ram 512 --disk 1 --vcpus 1 1v-512M-1G
fi

network_list=$(openstack network list -f value -c Name)
if ! echo "$network_list" | grep -Fxq local-net; then
	openstack network create --provider-network-type local local-net
fi

subnet_list=$(openstack subnet list --network local-net -f value -c ID)
if [[ -z "$subnet_list" ]]; then
	openstack subnet create --network local-net local-net \
		--subnet-range 192.168.0.0/24 \
		--gateway 192.168.0.1 \
		--allocation-pool start=192.168.0.2,end=192.168.0.254 \
		--dns-nameserver 1.1.1.1 \
		--dns-nameserver 8.8.8.8
else
	openstack subnet set --no-dns-nameservers \
		--dns-nameserver 1.1.1.1 \
		--dns-nameserver 8.8.8.8 \
		"$subnet_list"
fi

if ! echo "$network_list" | grep -Fxq hv-net; then
	openstack network create --disable-port-security hv-net
fi
hv_port_security=$(openstack network show hv-net -f value -c port_security_enabled)
if [[ "$hv_port_security" != False && "$hv_port_security" != false ]]; then
	openstack network set --disable-port-security hv-net
fi

hv_subnet_list=$(openstack subnet list --network hv-net -f value -c ID)
if [[ -z "$hv_subnet_list" ]]; then
	openstack subnet create --network hv-net hv-net \
		--subnet-range 10.10.0.0/24 \
		--gateway 10.10.0.1 \
		--allocation-pool start=10.10.0.2,end=10.10.0.254 \
		--dns-nameserver 1.1.1.1 \
		--dns-nameserver 8.8.8.8
fi

icmp_rules=$(openstack security group rule list default -f value \
	-c "IP Protocol" -c Ethertype -c "IP Range" -c Direction)
if ! echo "$icmp_rules" | grep -Fqx 'icmp IPv4 0.0.0.0/0 ingress'; then
	openstack security group rule create --protocol icmp --ingress \
		--remote-ip 0.0.0.0/0 default
fi

host_gateway=$(ip -4 route show default | awk '/^default/ {print $3; exit}')
if [[ -z "$host_gateway" ]]; then
	echo "Could not determine the Docker host gateway for SSH access." >&2
	exit 1
fi
ssh_rules=$(openstack security group rule list default -f value \
	-c "IP Protocol" -c Ethertype -c "IP Range" -c "Port Range" -c Direction)
if ! echo "$ssh_rules" | grep -Fqx "tcp IPv4 ${host_gateway}/32 22:22 ingress"; then
	openstack security group rule create --protocol tcp --dst-port 22 \
		--ingress --remote-ip "${host_gateway}/32" default
fi
