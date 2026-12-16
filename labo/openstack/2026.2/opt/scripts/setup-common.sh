#!/bin/bash -xe

source /opt/openstack/envrc

VENV_DIR="/opt/oscommon"
REPO_DIR="/opt/osrepos/openstack_requirements"

if [[ ! -d "${REPO_DIR}/.git" ]]; then
	echo "Missing ${REPO_DIR}; run 'mygit sync' from 2026.2 first." >&2
	exit 1
fi

if ! git config --global --get-all safe.directory | grep -Fqx '/opt/osrepos/*'; then
	git config --global --add safe.directory '/opt/osrepos/*'
fi

python3.12 -m venv --system-site-packages "${VENV_DIR}"
export PATH="${VENV_DIR}/bin:${PATH}"
pip install -U pip

pip install -c "${REPO_DIR}/upper-constraints.txt" -r "/opt/openstack/common/requirements.txt"

test -e /usr/local/bin/openstack || ln -s /opt/oscommon/bin/openstack /usr/local/bin/openstack
