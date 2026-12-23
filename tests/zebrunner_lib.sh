#!/bin/bash
# The setup of the tests of zebrunner.sh (tests/zebrunner_test.sh and the zebrunner_*_test.sh sourcing this file),
# sourced after tests/lib.sh: zebrunner.sh runs on a copy of the repo with a temporary HOME (zbr); sudo, launchctl,
# docker, ansible-playbook, zebrunner-farm and uname (to test both Linux and macOS branches) are stubs, sudo only records
# its calls; fake_mcloud answers the enrollment of the join string. Keep it compatible with the macOS system bash 3.2.
# shellcheck disable=SC2034

AGENT="${WORK}/repo"
# a python with PyYAML for patch/settings.py: zbr runs zebrunner.sh without the PATH of the tests
YAML_PYTHON="$(command -v "$(source "${REPO}/patch/utility.sh" && yaml_python)")"
[[ -n "$YAML_PYTHON" ]] || {
  echo "no python3 with PyYAML (make test installs it into .venv)"
  exit 1
}
mkdir -p "$AGENT" "${WORK}/home"
(cd "$REPO" && tar --exclude=.git -cf - .) | (cd "$AGENT" && tar -xf -)
rm -rf "${AGENT}/backup/"bak_* "${AGENT}/config/"*.yml "${AGENT}/config/"*.yml.* "${AGENT}/roles/devices/vars" "${AGENT}/roles/mac-devices/vars"
mkdir -p "${AGENT}/config"
cp "${REPO}/config/"*.original "${AGENT}/config/"

# the stub body is expanded when the stub runs
# shellcheck disable=SC2016
stub uname 'echo "$FAKE_UNAME"'
# the stub body is expanded when the stub runs
# shellcheck disable=SC2016
stub ansible-playbook '(IFS="|"; echo "ansible-playbook|$*") >> "${STUB_DIR}/calls.log"
[[ "$1" == "--version" ]] && echo "ansible-playbook [core 2.21.5]"
exit "${ANSIBLE_EXIT:-0}"'
# the stub body is expanded when the stub runs
# shellcheck disable=SC2016
stub sudo '(IFS="|"; echo "sudo|$*") >> "${STUB_DIR}/calls.log"'
# the stub body is expanded when the stub runs
# shellcheck disable=SC2016
stub launchctl '(IFS="|"; echo "launchctl|$*") >> "${STUB_DIR}/calls.log"'
# the stub body is expanded when the stub runs
# shellcheck disable=SC2016
stub docker '(IFS="|"; echo "docker|$*") >> "${STUB_DIR}/calls.log"
# volume ls: the volumes of the agent and of other projects, FAKE_VOLUMES overrides them
[[ "$1 $2" == "volume ls" ]] && printf "%s\n" ${FAKE_VOLUMES-appium-storage-volume device-iPhone-0001-lockdown device-Old-0002 devimages_cache mcloud-key-volume mcloud_rethinkdb other-volume}
exit 0'
record_stub zebrunner-farm

# zbr <stdin text> <zebrunner.sh arguments...>: runs zebrunner.sh of the repo copy (unwrap: the messages on one line)
# without the user's
# environment; $OS sets uname, $AGENT_DIR the ZEBRUNNER_MCLOUD_AGENT_DIR variable of the shell when not empty (it is
# not used: zebrunner.sh knows its folder)
zbr() {
  local input="$1"
  shift
  printf '%b' "$input" | env -i HOME="${WORK}/home" PATH="${WORK}/bin:/usr/bin:/bin:/usr/sbin:/sbin" TERM=dumb \
    STUB_DIR="$WORK" ${FAKE_VOLUMES+FAKE_VOLUMES="$FAKE_VOLUMES"} FAKE_UNAME="${OS:-Linux}" ANSIBLE_EXIT="${ANSIBLE_EXIT:-0}" ZEBRUNNER_PYTHON="$YAML_PYTHON" \
    ${AGENT_DIR:+ZEBRUNNER_MCLOUD_AGENT_DIR=$AGENT_DIR} ZEBRUNNER_SIM_FIREWALL="${WORK}/sim-firewall" \
    /bin/bash "${AGENT}/zebrunner.sh" "$@" 2>&1 | unwrap
  return "${PIPESTATUS[1]}"
}

# unwrapped <text>: the text as one line, without the bars of the callouts and the indents of the wrapped lines
unwrapped() {
  tr '\n' ' ' <<< "$1" | sed -E 's/ +\| / /g; s/ +/ /g'
}

# exports <profile>: the number of the lines of the variable of the earlier versions in the shell profile
exports() {
  grep -c "^export ZEBRUNNER_MCLOUD_AGENT_DIR=" "${WORK}/home/$1" 2> /dev/null || true
}

# fake_mcloud: a fake MCloud: curl records its arguments, its stdin (the body or the headers) goes to
# ${WORK}/mcloud/<call>_input, it answers ${WORK}/mcloud/<call>_answer with the code of <call>_code or exits with
# <call>_exit; <call> is enroll or self
fake_mcloud() {
  mkdir -p "${WORK}/mcloud"
  # the stub body is expanded when the stub runs
  # shellcheck disable=SC2016
  stub curl '(IFS="|"; echo "curl|$*") >> "${STUB_DIR}/calls.log"
case "$*" in
*/api/v1/nodes/enroll*) call=enroll ;;
*/api/v1/nodes/self*) call=self ;;
*) exit 0 ;;
esac
cat > "${STUB_DIR}/mcloud/${call}_input"
exit_code="$(cat "${STUB_DIR}/mcloud/${call}_exit" 2> /dev/null)"
if [[ "${exit_code:-0}" != "0" ]]; then
  echo "curl: (${exit_code}) SSL: public key does not match pinned public key" >&2
  exit "$exit_code"
fi
printf "%s\n%s" "$(cat "${STUB_DIR}/mcloud/${call}_answer")" "$(cat "${STUB_DIR}/mcloud/${call}_code")"'
}

# the settings of config/settings.yml and the join string of a host enrolled in the fake MCloud
vars="${AGENT}/config/settings.yml"
pin="$(printf '%043d' 0 | tr 0 Q)="
invite="mci1.$(printf '%043d' 0 | tr 0 i)"
node_token="mcn1.host-2.$(printf '%043d' 0 | tr 0 n)"
join_string="mcloud-join://192.168.88.2:443?label=host-2&grid=192.168.88.2:4446&pin=${pin//=/%3D}&token=${invite}"
server_key="$(printf '%064d' 0 | tr 0 c)"
# enroll_answer <token> <address>: the answer of the enrollment
enroll_answer() {
  printf '{"nodeToken":"%s","label":"host-2","address":"%s","serverPublicKey":"%s","stfUrl":"https://farm.example.com",' "$1" "$2" "$server_key"
  printf '"endpoints":{"sub":"tcp://192.168.88.2:7250","push":"tcp://192.168.88.2:7270","appDealer":"tcp://192.168.88.2:7160","devDealer":"tcp://192.168.88.2:7260"}}'
}

# the WireGuard tunnel of MCloud on (README.md#wireguard-tunnel): the address of the invite is the one of the host in
# the tunnel, the grid and ZeroMQ go to MCloud at its address there
wg_server_key="$(printf '%042d' 0 | tr 0 S)A="
# enroll_answer_wg <address> <server address> <network>: the answer of the enrollment of MCloud with the tunnel on
enroll_answer_wg() {
  enroll_answer "$node_token" "$1" | sed 's/}$//'
  printf ',"wireguard":{"endpoint":"farm.example.com:51820","publicKey":"%s","serverAddress":"%s","address":"%s",' "$wg_server_key" "$2" "$1"
  printf '"network":"%s","persistentKeepalive":25}}' "$3"
}
