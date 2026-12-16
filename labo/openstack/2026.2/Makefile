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
	@container_ip=$$(sudo docker inspect --format='{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' openstack-2026-2); \
	current_route=$$(ip route show 192.168.0.0/24); \
	case "$$current_route" in \
		*"via $$container_ip"*) ;; \
		"") sudo ip route add 192.168.0.0/24 via "$$container_ip" ;; \
		*) echo "Route conflict for 192.168.0.0/24: $$current_route" >&2; exit 1 ;; \
	esac

sync:
	mygit sync

clean:
	rm -rf .venv
	@container_ip=$$(sudo docker inspect --format='{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' openstack-2026-2 2>/dev/null || true); \
	current_route=$$(ip route show 192.168.0.0/24); \
	if [ -n "$$container_ip" ] && printf '%s\n' "$$current_route" | grep -Fq "via $$container_ip "; then \
		sudo ip route del 192.168.0.0/24 via "$$container_ip"; \
	fi
	sudo docker compose down --rmi all --volumes --remove-orphans
