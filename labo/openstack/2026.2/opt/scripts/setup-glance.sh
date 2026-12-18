#!/bin/bash -xe

source /opt/openstack/envrc

SERVICE_NAME="glance"
VENV_DIR=${VENV_DIR:-"/opt/${SERVICE_NAME}"}
REPO_DIR="/opt/osrepos/openstack_glance"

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
install -d -o "${SERVICE_NAME}" -g "${SERVICE_NAME}" -m 0750 "/var/lib/${SERVICE_NAME}/images"

cd "${REPO_DIR}"

pip install . \
	-c "/opt/osrepos/openstack_requirements/upper-constraints.txt" \
	-r requirements.txt \
	-r /opt/openstack/glance/requirements.txt

cp etc/glance-api-paste.ini /etc/glance/
cp /opt/openstack/glance/glance-api.conf /etc/glance/glance-api.conf

/opt/glance/bin/glance-manage db_sync

systemctl reset-failed glance-api || echo 'ignored'
systemctl status glance-api || systemd-run \
	--unit=glance-api \
	--service-type=notify \
	--property=KillSignal=SIGQUIT \
	--uid=glance \
	--gid=glance \
	-- \
	uwsgi --ini /opt/openstack/glance/uwsgi.ini
systemctl restart glance-api

service_list=$(openstack service list -f value -c 'Type')
if ! echo "$service_list" | grep -q image; then
	openstack service create --name glance --description "OpenStack Image" image
	openstack endpoint create --region region1 image public http://openstack-allinone:9292
	openstack endpoint create --region region1 image internal http://openstack-allinone:9292
	openstack endpoint create --region region1 image admin http://openstack-allinone:9292
fi
