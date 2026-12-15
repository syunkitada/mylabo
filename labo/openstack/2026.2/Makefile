.PHONY: all setup sync clean

all: setup

setup: sync
	sudo docker compose up -d
	sudo modprobe openvswitch
	sudo docker exec -i openstack-2026-2 /opt/openstack/scripts/setup-db.sh
	sudo docker exec -i openstack-2026-2 /opt/openstack/scripts/setup-memcached.sh
	sudo docker exec -i openstack-2026-2 /opt/openstack/scripts/setup-rabbitmq.sh
	sudo docker exec -i openstack-2026-2 /opt/openstack/scripts/setup-common.sh
	sudo docker exec -i openstack-2026-2 /opt/openstack/scripts/setup-keystone.sh
	sudo docker exec -i openstack-2026-2 /opt/openstack/scripts/setup-glance.sh
	sudo docker exec -i openstack-2026-2 /opt/openstack/scripts/setup-neutron.sh
	sudo docker exec -i openstack-2026-2 /opt/openstack/scripts/setup-placement.sh
	sudo docker exec -i openstack-2026-2 /opt/openstack/scripts/setup-nova.sh
	sudo docker exec -i openstack-2026-2 /opt/openstack/scripts/setup-openstack-data.sh
	sudo docker exec -i openstack-2026-2 /opt/openstack/scripts/setup-compute.sh

sync:
	mygit sync

clean:
	rm -rf .venv
	sudo docker compose down --rmi all --volumes --remove-orphans
