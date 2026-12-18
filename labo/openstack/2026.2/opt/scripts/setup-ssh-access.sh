#!/bin/bash -xe

source /opt/openstack/envrc

KEY_NAME=${1:-openstack-lab}
if [[ ! "$KEY_NAME" =~ ^[a-zA-Z0-9._-]+$ ]]; then
	echo "Invalid key pair name: ${KEY_NAME}" >&2
	exit 1
fi

public_key_file=$(mktemp)
trap 'rm -f "${public_key_file}"' EXIT
cat > "${public_key_file}"
if ! ssh-keygen -lf "${public_key_file}" >/dev/null 2>&1; then
	echo "Provide one valid SSH public key on standard input." >&2
	exit 1
fi
provided_fingerprint=$(ssh-keygen -lf "${public_key_file}" -E md5 | awk '{print $2}' | sed 's/^MD5://')

if openstack keypair show "${KEY_NAME}" >/dev/null 2>&1; then
	registered_fingerprint=$(openstack keypair show "${KEY_NAME}" -f value -c fingerprint)
	if [[ "${registered_fingerprint}" != "${provided_fingerprint}" ]]; then
		echo "Key pair ${KEY_NAME} already exists with a different public key." >&2
		exit 1
	fi
	printf 'Key pair %s already matches the supplied public key.\n' "${KEY_NAME}"
else
	openstack keypair create --public-key "${public_key_file}" "${KEY_NAME}"
fi
