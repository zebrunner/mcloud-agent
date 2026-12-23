#!/bin/bash
# The setup of the tests of the Ansible roles (tests/ansible*_test.sh), sourced after tests/lib.sh: the playbook folders
# of the roles with their example settings and devices (make_play, playbook) and the settings of the WireGuard tunnel;
# a test is skipped without ansible. Keep it compatible with the macOS system bash 3.2.
# shellcheck disable=SC2034
require_cmd ansible-playbook

# Facts are gathered by the first playbook of a test only and cached for the others: on the GitHub macOS runner
# socket.getfqdn() of the platform facts takes 70 seconds (two 35 seconds DNS timeouts of the VM).
export ANSIBLE_GATHERING=smart
export ANSIBLE_CACHE_PLUGIN=jsonfile
export ANSIBLE_CACHE_PLUGIN_CONNECTION="${WORK}/facts"

if [[ "$(uname)" == "Darwin" ]]; then
  OS_ROLE=mac-devices
else
  OS_ROLE=devices
fi

server_key="$(printf '%064d' 0 | tr 0 a)"
# the settings of the WireGuard tunnel of ./zebrunner.sh join with MCloud with the tunnel on
wireguard="{\"WG_ENABLED\": true, \"WG_PRIVATE_KEY\": \"$(printf '%042d' 0 | tr 0 P)A=\", \"WG_SERVER_PUBLIC_KEY\": \"$(printf '%042d' 0 | tr 0 S)A=\",
  \"WG_ADDRESS\": \"10.234.0.2\", \"WG_SERVER_ADDRESS\": \"10.234.0.1\", \"WG_ENDPOINT\": \"mcloud.example.com:51820\",
  \"WG_NETWORK\": \"10.234.0.0/24\", \"STF_PROVIDER_HOST\": \"10.234.0.2\"}"
secret_key="$(printf '%064d' 0 | tr 0 b)"
node_token="mcn1.host-2.$(printf '%043d' 0 | tr 0 A)"

# make_play <role>: a playbook dir using the role from the repo with the example settings and devices of the role in its
# config/ (as ./zebrunner.sh setup makes them), the obligatory settings of the node enrollment set as ./zebrunner.sh join
# sets them
make_play() {
  local dir="${WORK}/play-$1"
  local part
  mkdir -p "${dir}/roles/$1" "${dir}/config"
  for part in tasks templates files defaults meta; do
    [[ -d "${REPO}/roles/$1/${part}" ]] && ln -s "${REPO}/roles/$1/${part}" "${dir}/roles/$1/${part}"
  done
  # the dependency of the roles of the OS (meta/main.yml)
  [[ -d "${REPO}/roles/$1/meta" ]] && ln -s "${REPO}/roles/common" "${dir}/roles/common"
  if [[ -f "${REPO}/config/$1.yml.original" ]]; then
    cp "${REPO}/config/$1.yml.original" "${dir}/config/devices.yml"
    sed -e "s/^MCLOUD_NODE_TOKEN:.*/MCLOUD_NODE_TOKEN: \"${node_token}\"/" \
      -e 's/^STF_PROVIDER_HOST:.*/STF_PROVIDER_HOST: "192.168.77.2"/' -e 's/^PUBLIC_IP:.*/PUBLIC_IP: "mcloud.example.com"/' \
      -e 's|^STF_PROVIDER_CONNECT_SUB:.*|STF_PROVIDER_CONNECT_SUB: "tcp://192.168.88.2:7250"|' \
      -e 's|^STF_PROVIDER_CONNECT_PUSH:.*|STF_PROVIDER_CONNECT_PUSH: "tcp://192.168.88.2:7270"|' \
      -e 's/^SELENIUM_HUB_HOST:.*/SELENIUM_HUB_HOST: "192.168.88.2"/' -e 's/^SELENIUM_HUB_PORT:.*/SELENIUM_HUB_PORT: "4446"/' \
      -e "s/^STF_ZMQ_CURVE_SERVER_PUBLIC_KEY:.*/STF_ZMQ_CURVE_SERVER_PUBLIC_KEY: \"${server_key}\"/" \
      -e "s/^STF_ZMQ_CURVE_SECRET_KEY:.*/STF_ZMQ_CURVE_SECRET_KEY: \"${secret_key}\"/" \
      "${REPO}/config/settings.yml.original" > "${dir}/config/settings.yml"
  fi
  cat > "${dir}/play.yml" << EOF
- hosts: localhost
  connection: local
  gather_subset: [min]
  vars_files:
    - ${REPO}/versions.yml
    - [config/settings.yml, ${REPO}/versions.yml]
    - [config/devices.yml, ${REPO}/versions.yml]
  vars:
    agent_dir: ${REPO}
  roles:
    - $1
EOF
}

# playbook <role> <ansible-playbook arguments...>
playbook() {
  local role="$1"
  shift
  (cd "${WORK}/play-${role}" && env -u ZEBRUNNER_MCLOUD_AGENT_DIR PATH="${WORK}/bin:${PATH}" ansible-playbook play.yml "$@" < /dev/null 2>&1)
}

for role in devices mac-devices download; do
  make_play "$role"
done
