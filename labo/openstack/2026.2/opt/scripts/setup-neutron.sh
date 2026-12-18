#!/bin/bash -xe

source /opt/openstack/envrc

SERVICE_NAME="neutron"
VENV_DIR=${VENV_DIR:-"/opt/${SERVICE_NAME}"}
REPO_DIR="/opt/osrepos/openstack_neutron"

if [[ ! -d "${REPO_DIR}/.git" ]]; then
	echo "Missing ${REPO_DIR}; run 'mygit sync' from 2026.2 first." >&2
	exit 1
fi

useradd "${SERVICE_NAME}" || echo "ignore because the user already exists"

python3.12 -m venv --system-site-packages "${VENV_DIR}"
export PATH="${VENV_DIR}/bin:${PATH}"
pip install -U pip

mkdir -p /etc/neutron
mkdir -p /etc/neutron/plugins/ml2
mkdir -p /var/lib/neutron
mkdir -p /var/log/neutron

cd "${REPO_DIR}"

pip install . \
	-c "/opt/osrepos/openstack_requirements/upper-constraints.txt" \
	-r requirements.txt \
	-r /opt/openstack/neutron/requirements.txt

cp etc/neutron/api-paste.ini /etc/neutron/

cp /opt/openstack/neutron/rootwrap.conf /etc/neutron/rootwrap.conf
cp /opt/openstack/neutron/neutron.conf /etc/neutron/neutron.conf
cp /opt/openstack/neutron/ml2_conf.ini /etc/neutron/plugins/ml2/ml2_conf.ini

/opt/neutron/bin/neutron-db-manage --config-file /etc/neutron/neutron.conf \
	--config-file /etc/neutron/plugins/ml2/ml2_conf.ini upgrade head

systemctl reset-failed neutron-api-server || echo 'ignored'
systemctl status neutron-api-server || \
    systemd-run \
	--unit=neutron-api-server \
    --service-type=notify \
    --property=KillSignal=SIGQUIT \
    --uid=neutron \
    --gid=neutron \
    --setenv="NEUTRON_CONFIG_FILES=/etc/neutron/neutron.conf;/etc/neutron/plugins/ml2/ml2_conf.ini" \
    -- \
    uwsgi --ini /opt/openstack/neutron/uwsgi.ini
systemctl restart neutron-api-server

systemctl reset-failed neutron-rpc-server || echo 'ignored'
systemctl status neutron-rpc-server || \
    systemd-run \
	--unit=neutron-rpc-server \
    --uid=neutron \
    --gid=neutron \
    -- \
    /opt/neutron/bin/neutron-rpc-server --config-file /etc/neutron/neutron.conf --config-file /etc/neutron/plugins/ml2/ml2_conf.ini
systemctl restart neutron-rpc-server

service_list=$(openstack service list -f value -c 'Type')
if ! echo "$service_list" | grep -q network; then
	openstack service create --name neutron --description "OpenStack Network" network
	openstack endpoint create --region region1 network public http://openstack-allinone:9696
	openstack endpoint create --region region1 network internal http://openstack-allinone:9696
	openstack endpoint create --region region1 network admin http://openstack-allinone:9696
fi
