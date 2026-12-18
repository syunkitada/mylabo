#!/bin/bash -xe

source /opt/openstack/envrc

/opt/openstack/scripts/setup-db.sh

SERVICE_NAME="cinder"
VENV_DIR="/opt/${SERVICE_NAME}"
REPO_DIR="/opt/osrepos/openstack_cinder"

if [[ ! -d "${REPO_DIR}/.git" ]]; then
	echo "Missing ${REPO_DIR}; run 'mygit sync' from 2026.2 first." >&2
	exit 1
fi

dnf install -y nfs-utils
useradd --system --home-dir /var/lib/cinder --shell /sbin/nologin cinder || true
git config --global --add safe.directory "${REPO_DIR}"
CINDER_FINGERPRINT="$(git -C "${REPO_DIR}" rev-parse HEAD):$(git -C /opt/osrepos/openstack_requirements rev-parse HEAD):$(sha256sum /opt/openstack/cinder/requirements.txt | awk '{print $1}')"
if [[ ! -x "${VENV_DIR}/bin/cinder-api" ]] ||
	[[ ! -f "${VENV_DIR}/.openstack-source-fingerprint" ]] ||
	[[ "$(cat "${VENV_DIR}/.openstack-source-fingerprint")" != "${CINDER_FINGERPRINT}" ]]; then
	python3.12 -m venv --system-site-packages "${VENV_DIR}"
	"${VENV_DIR}/bin/pip" install -U pip
	cd "${REPO_DIR}"
	"${VENV_DIR}/bin/pip" install . \
		-c /opt/osrepos/openstack_requirements/upper-constraints.txt \
		-r requirements.txt \
		-r /opt/openstack/cinder/requirements.txt
	printf '%s\n' "${CINDER_FINGERPRINT}" > "${VENV_DIR}/.openstack-source-fingerprint"
fi

mkdir -p /etc/cinder/rootwrap.d /var/log/cinder /var/lib/cinder/mnt /var/lib/cinder/tmp
mkdir -p /opt/osrepos/cinder-nfs-root/cinder /etc/exports.d
chown -R cinder:cinder /var/log/cinder /var/lib/cinder /opt/osrepos/cinder-nfs-root
chmod 0755 /opt/osrepos/cinder-nfs-root
chmod 2775 /opt/osrepos/cinder-nfs-root/cinder

install -o root -g cinder -m 0640 /opt/openstack/cinder/cinder.conf /etc/cinder/cinder.conf
install -o root -g cinder -m 0640 /opt/openstack/cinder/nfs_shares /etc/cinder/nfs_shares
install -o root -g root -m 0644 "${REPO_DIR}/etc/cinder/api-paste.ini" /etc/cinder/api-paste.ini
install -o root -g root -m 0644 "${REPO_DIR}/etc/cinder/rootwrap.conf" /etc/cinder/rootwrap.conf
cp -a "${REPO_DIR}/etc/cinder/rootwrap.d/." /etc/cinder/rootwrap.d/
chown -R root:root /etc/cinder/rootwrap.d
chmod -R go-w /etc/cinder/rootwrap.d
test -L /usr/bin/cinder-rootwrap || ln -s /opt/cinder/bin/cinder-rootwrap /usr/bin/cinder-rootwrap
cat > /etc/sudoers.d/cinder-rootwrap <<'EOF'
Defaults:cinder !requiretty
cinder ALL=(root) NOPASSWD: /usr/bin/cinder-rootwrap /etc/cinder/rootwrap.conf *
EOF
chmod 0440 /etc/sudoers.d/cinder-rootwrap
visudo -cf /etc/sudoers.d/cinder-rootwrap

CINDER_INTERFACE=$(ip -4 -o addr show dev eth0 | awk '{print $4; exit}')
if [[ -z "${CINDER_INTERFACE}" ]]; then
	echo "Could not determine the Cinder/NFS address on eth0." >&2
	exit 1
fi
CINDER_IP=${CINDER_INTERFACE%/*}
NFS_CLIENT_CIDR=$(python3.12 -c 'import ipaddress,sys; print(ipaddress.ip_interface(sys.argv[1]).network)' "${CINDER_INTERFACE}")
sed "s/__CINDER_IP__/${CINDER_IP}/g" \
	/opt/openstack/cinder/cinder.conf > /etc/cinder/cinder.conf
chown root:cinder /etc/cinder/cinder.conf
chmod 0640 /etc/cinder/cinder.conf

exports_tmp=$(mktemp)
printf '%s %s(rw,sync,no_subtree_check,fsid=0,no_root_squash)\n' \
	/opt/osrepos/cinder-nfs-root "${NFS_CLIENT_CIDR}" > "${exports_tmp}"
if ! cmp -s "${exports_tmp}" /etc/exports.d/cinder-nfs.exports; then
	install -o root -g root -m 0644 "${exports_tmp}" /etc/exports.d/cinder-nfs.exports
fi
rm -f "${exports_tmp}"
systemctl enable nfs-server
if ! systemctl is-active --quiet nfs-server; then
	systemctl start nfs-server
fi
exportfs -ra

service_user_id=$(openstack user show service -f value -c id)
if [[ -z "${service_user_id}" ]]; then
	echo "Keystone service user was not found." >&2
	exit 1
fi
openstack role add --project service --user service service || true
openstack user create --domain default --password cinderpass cinder || true
openstack role add --project service --user cinder admin || true
openstack role add --project service --user cinder service || true

/opt/cinder/bin/cinder-manage --config-file /etc/cinder/cinder.conf db sync

ensure_service() {
	local unit="$1"
	shift
	if systemctl is-active --quiet "${unit}"; then
		systemctl restart "${unit}"
	else
		systemctl reset-failed "${unit}" || true
		systemd-run --unit="${unit}" "$@"
	fi
	for attempt in $(seq 1 30); do
		if systemctl is-active --quiet "${unit}"; then
			return 0
		fi
		sleep 1
	done
	echo "${unit} did not become active." >&2
	systemctl status "${unit}" --no-pager || true
	return 1
}

ensure_service cinder-api \
	--service-type=notify \
	--property=KillSignal=SIGQUIT \
	--uid=cinder --gid=cinder -- \
	/opt/cinder/bin/cinder-api --config-file /etc/cinder/cinder.conf
ensure_service cinder-scheduler \
	--uid=cinder --gid=cinder -- \
	/opt/cinder/bin/cinder-scheduler --config-file /etc/cinder/cinder.conf
ensure_service cinder-volume \
	--uid=cinder --gid=cinder -- \
	/opt/cinder/bin/cinder-volume --config-file /etc/cinder/cinder.conf

service_id=$(openstack service list -f value -c ID -c Type -c Name | awk '$2 == "block-storage" {print $1; exit}')
if [[ -z "${service_id}" ]]; then
	service_id=$(openstack service create --name cinder --description "OpenStack Block Storage" block-storage -f value -c id)
fi
for interface in public internal admin; do
	endpoint_url="http://openstack-allinone:8776/v3"
	endpoint_ids=$(openstack endpoint list --service "${service_id}" --interface "${interface}" -f value -c ID)
	if [[ -z "${endpoint_ids}" ]]; then
		openstack endpoint create --region region1 "${service_id}" "${interface}" "${endpoint_url}"
	fi
done

if ! openstack volume type show nfs >/dev/null 2>&1; then
	openstack volume type create nfs
fi
openstack volume type set --property volume_backend_name=Generic_NFS nfs

for attempt in $(seq 1 30); do
	if openstack volume service list --long -f value -c Binary -c State | \
		grep -F 'cinder-volume up' >/dev/null; then
		break
	fi
	if [[ "${attempt}" == 30 ]]; then
		echo "The Cinder volume service did not register as up." >&2
		openstack volume service list --long
		exit 1
	fi
	sleep 2
done
