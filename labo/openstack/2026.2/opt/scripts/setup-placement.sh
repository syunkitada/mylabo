#!/bin/bash -xe

source /opt/openstack/envrc

SERVICE_NAME="placement"
VENV_DIR=${VENV_DIR:-"/opt/${SERVICE_NAME}"}
REPO_DIR="/opt/osrepos/openstack_placement"

if [[ ! -d "${REPO_DIR}/.git" ]]; then
	echo "Missing ${REPO_DIR}; run 'mygit sync' from 2026.2 first." >&2
	exit 1
fi

useradd "${SERVICE_NAME}" || echo "ignore because the user already exists"

python3.12 -m venv --system-site-packages "${VENV_DIR}"
export PATH="${VENV_DIR}/bin:${PATH}"
pip install -U pip

mkdir -p "/etc/${SERVICE_NAME}"
mkdir -p "/var/log/${SERVICE_NAME}"

cd "${REPO_DIR}"

pip install . \
	-c "/opt/osrepos/openstack_requirements/upper-constraints.txt" \
	-r requirements.txt \
	-r /opt/openstack/placement/requirements.txt

cp /opt/openstack/placement/placement.conf /etc/placement/placement.conf

/opt/placement/bin/placement-manage db sync

systemctl reset-failed placement-api || echo 'ignored'
systemctl status placement-api || systemd-run \
	--unit=placement-api \
    --service-type=notify \
    --property=KillSignal=SIGQUIT \
    --uid=placement \
    --gid=placement \
    -- \
    uwsgi --ini /opt/openstack/placement/uwsgi.ini
systemctl restart placement-api

service_list=$(openstack service list -f value -c 'Type')
if ! echo "$service_list" | grep -q placement; then
	openstack service create --name placement --description "OpenStack placement" placement
	openstack endpoint create --region region1 placement public http://openstack-allinone:8778
	openstack endpoint create --region region1 placement internal http://openstack-allinone:8778
	openstack endpoint create --region region1 placement admin http://openstack-allinone:8778
fi
