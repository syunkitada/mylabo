.PHONY: all setup sync hv2 cinder ssh-access migrate clean

SSH_KEY_NAME ?= openstack-lab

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
	sudo docker exec -i openstack-2026-2 /opt/openstack/scripts/setup-cinder.sh
	sudo docker exec -i openstack-2026-2 /opt/openstack/scripts/setup-cinder-compute.sh
	@container_ip=$$(sudo docker inspect --format='{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' openstack-2026-2); \
	current_route=$$(ip route show 192.168.0.0/24); \
	case "$$current_route" in \
		*"via $$container_ip"*) ;; \
		"") sudo ip route add 192.168.0.0/24 via "$$container_ip" ;; \
		*) echo "Route conflict for 192.168.0.0/24: $$current_route" >&2; exit 1 ;; \
	esac
	@container_ip=$$(sudo docker inspect --format='{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' openstack-2026-2); \
	current_route=$$(ip route show 10.10.0.0/24); \
	case "$$current_route" in \
		*"via $$container_ip"*) ;; \
		"") sudo ip route add 10.10.0.0/24 via "$$container_ip" ;; \
		*) echo "Route conflict for 10.10.0.0/24: $$current_route" >&2; exit 1 ;; \
	esac

hv2: sync
	sudo docker exec -i openstack-2026-2 /opt/openstack/scripts/setup-hv2-endpoints.sh
	sudo docker compose --profile hv2 up -d --build --no-deps openstack-hv2
	sudo docker exec -i openstack-2026-2-hv2 /opt/openstack/scripts/setup-hv2.sh
	sudo docker exec -i openstack-2026-2-hv2 /opt/openstack/scripts/setup-cinder-compute.sh
	@container_ip=$$(sudo docker inspect --format='{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' openstack-2026-2); \
	current_route=$$(ip route show 10.10.0.0/24); \
	case "$$current_route" in \
		*"via $$container_ip"*) ;; \
		"") sudo ip route add 10.10.0.0/24 via "$$container_ip" ;; \
		*) echo "Route conflict for 10.10.0.0/24: $$current_route" >&2; exit 1 ;; \
	esac
	@for attempt in $$(seq 1 60); do \
		if sudo docker exec openstack-2026-2 bash -lc 'source /opt/openstack/envrc && openstack compute service list --host openstack-hv2 -f value -c State | grep -Fxq up && openstack network agent list --host openstack-hv2 -f value -c Alive | grep -Fxq True'; then \
			exit 0; \
		fi; \
		sleep 2; \
	done; \
	echo "HV2 did not register as a ready compute and network agent." >&2; exit 1

cinder: sync
	sudo docker exec -i openstack-2026-2 /opt/openstack/scripts/setup-cinder.sh
	sudo docker exec -i openstack-2026-2 /opt/openstack/scripts/setup-cinder-compute.sh
	@if [ "$$(sudo docker inspect --format='{{.State.Running}}' openstack-2026-2-hv2 2>/dev/null || true)" = true ]; then \
		sudo docker exec -i openstack-2026-2-hv2 /opt/openstack/scripts/setup-cinder-compute.sh; \
	fi

ssh-access:
	@test -n "$(SSH_PUBLIC_KEY)" || { echo "Usage: make ssh-access SSH_PUBLIC_KEY=/path/to/id_rsa.pub" >&2; exit 2; }
	@test -r "$(SSH_PUBLIC_KEY)" || { echo "SSH public key is not readable: $(SSH_PUBLIC_KEY)" >&2; exit 2; }
	sudo docker exec -i openstack-2026-2 /opt/openstack/scripts/setup-openstack-data.sh
	sudo docker exec -i openstack-2026-2 /opt/openstack/scripts/setup-cinder-compute.sh
	@if [ "$$(sudo docker inspect --format='{{.State.Running}}' openstack-2026-2-hv2 2>/dev/null || true)" = true ]; then \
		sudo docker exec -i openstack-2026-2-hv2 /opt/openstack/scripts/setup-cinder-compute.sh; \
	fi
	sudo docker exec -i openstack-2026-2 /opt/openstack/scripts/setup-ssh-access.sh "$(SSH_KEY_NAME)" < "$(SSH_PUBLIC_KEY)"

migrate:
	@test -n "$(SERVER)" || { echo "Usage: make migrate SERVER=<server> [HOST=openstack-hv2|openstack-allinone]" >&2; exit 2; }
	sudo ./migrate-vm.sh "$(SERVER)" "$(if $(HOST),$(HOST),openstack-hv2)"

sync:
	mygit sync

clean:
	rm -rf .venv
	@container_ip=$$(sudo docker inspect --format='{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' openstack-2026-2 2>/dev/null || true); \
	current_route=$$(ip route show 192.168.0.0/24); \
	if [ -n "$$container_ip" ] && printf '%s\n' "$$current_route" | grep -Fq "via $$container_ip "; then \
		sudo ip route del 192.168.0.0/24 via "$$container_ip"; \
	fi
	@container_ip=$$(sudo docker inspect --format='{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' openstack-2026-2 2>/dev/null || true); \
	current_route=$$(ip route show 10.10.0.0/24); \
	if [ -n "$$container_ip" ] && printf '%s\n' "$$current_route" | grep -Fq "via $$container_ip "; then \
		sudo ip route del 10.10.0.0/24 via "$$container_ip"; \
	fi
	sudo docker compose down --rmi all --volumes --remove-orphans
