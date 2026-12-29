#!/bin/bash
# `./zebrunner.sh doctor` (README.md#doctor): checks the host, the settings of the agent, the deployment, the network to
# the MCloud server and the devices, and tells what to fix. Sourced by zebrunner.sh after patch/utility.sh and
# patch/ui.sh; never prints the secrets of the settings. The network probes are the ones of patch/netcheck.py.

# the counts of the summary: the failed, the warning and the passed checks
DOCTOR_PROBLEMS=0
DOCTOR_WARNINGS=0
DOCTOR_PASSED=0
DOCTOR_VARS=""
DOCTOR_DEVICE_LIST=""
DOCTOR_ROLE=""
# NAME=value of the settings: the values by default of the roles, versions.yml, config/settings.yml (patch/settings.py)
DOCTOR_SETTINGS=""
DOCTOR_FARM="${DOCTOR_FARM:-/usr/local/bin/zebrunner-farm}"
# the settings of zebrunner-farm, rendered by the deploy
DOCTOR_FARM_ENV="${DOCTOR_FARM_ENV:-/usr/local/etc/zebrunner-farm.env}"
DOCTOR_DEVICES="${DOCTOR_DEVICES:-/usr/local/bin/mcloud-devices.txt}"
# the folder of wg-quick of macOS: <interface>.name has the utun of the interface
DOCTOR_WG_RUN_DIR="${DOCTOR_WG_RUN_DIR:-/var/run/wireguard}"
# the service of the WireGuard tunnel the deploy sets up, by default the one of the OS: the settings of
# wg-quick@mcloud-node (Linux), the launch daemon com.zebrunner.wireguard (macOS)
DOCTOR_WG_SERVICE="${DOCTOR_WG_SERVICE:-}"
# true when WG_ENABLED is true and the deploy has not set up the tunnel yet: the checks through it wait for the deploy
DOCTOR_WG_PENDING=""
# the firewall of the iOS simulators of macOS, deployed by the mac-devices role
DOCTOR_SIM_FIREWALL="${DOCTOR_SIM_FIREWALL:-/usr/local/bin/zebrunner-sim-firewall}"

# doctor_ok <message>: a passed check
doctor_ok() {
  DOCTOR_PASSED=$((DOCTOR_PASSED + 1))
  ui_ok "$1"
}

# doctor_info <message>: a fact for the person, not a problem
doctor_info() {
  ui_info "$1"
}

# doctor_warn <message> [fix]: a check that may break the farm
doctor_warn() {
  DOCTOR_WARNINGS=$((DOCTOR_WARNINGS + 1))
  ui_warn "$1" "${2:-}"
}

# doctor_fail <message> [fix]: a check that breaks the farm
doctor_fail() {
  DOCTOR_PROBLEMS=$((DOCTOR_PROBLEMS + 1))
  ui_fail "$1" "${2:-}"
}

# doctor_section <title> [detail]: the title of a group of checks, the detail (e.g. the file of the checks) under it
doctor_section() {
  ui_section "$1" "" "${2:-}"
}

# setting <name>: the value of a setting as the playbooks load it (DOCTOR_SETTINGS of doctor_settings)
setting() {
  sed -n "s/^$1=//p" <<< "$DOCTOR_SETTINGS" | head -n 1
}

# probe <netcheck.py arguments...>: a network probe of patch/netcheck.py
probe() {
  python3 patch/netcheck.py "$@" 2>&1
}

# first_address <host>: the first IPv4 address of the host, nothing when it is not resolved
first_address() {
  probe resolve "$1" 2> /dev/null | head -n 1 | grep -E '^[0-9.]+$'
}

# is_local_container <name>: 0 when the name is a container of this host (e.g. mcloud-grid of mcloud on the same host)
is_local_container() {
  [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*$ ]] && docker inspect --type container "$1" > /dev/null 2>&1
}

# check_endpoint <description> <host> <port> <fix>: the host is resolved and its port accepts connections
check_endpoint() {
  local description="$1"
  local host="$2"
  local port="$3"
  local fix="$4"
  local output
  if [[ -z "$host" || -z "$port" ]]; then
    doctor_fail "${description}: no host or port" "$fix"
  elif is_local_container "$host"; then
    doctor_ok "${description}: ${host}:${port} is a container of this host"
  elif [[ -z "$(first_address "$host")" ]]; then
    doctor_fail "${description}: ${host} is not resolved" "a DNS name or the address of the MCloud server, or the line of the name in /etc/hosts"
  elif output="$(probe tcp "$host" "$port" 5)"; then
    doctor_ok "${description}: ${host}:${port} ($(first_address "$host")) accepts connections"
  else
    doctor_fail "${description}: ${host}:${port} ($(first_address "$host")) does not accept connections: ${output}" "$fix"
  fi
}

#### Checks

# doctor_host: the tools of the agent
doctor_host() {
  doctor_section "Host"
  if ! command -v docker > /dev/null 2>&1; then
    doctor_fail "docker is not installed" "install Docker (README.md#software-prerequisites)"
  elif ! docker info > /dev/null 2>&1; then
    doctor_fail "docker does not answer to $(whoami)" "start Docker; Linux: sudo usermod -aG docker $(whoami) and log in again"
  else
    doctor_ok "docker $(docker version --format '{{.Server.Version}}' 2> /dev/null) answers"
  fi
  if command -v ansible-playbook > /dev/null 2>&1; then
    doctor_ok "$(ansible-playbook --version 2> /dev/null | head -n 1)"
  else
    doctor_fail "ansible-playbook is not installed" "install Ansible (README.md#software-prerequisites)"
  fi
  if command -v python3 > /dev/null 2>&1; then
    doctor_ok "python3 (the CURVE key and the network checks)"
  else
    doctor_fail "python3 is not installed: the CURVE key and the network checks need it" "install Python 3"
  fi
  if [[ "$(uname)" == "Linux" ]] && ! command -v lsusb > /dev/null 2>&1; then
    doctor_warn "lsusb is not installed: zebrunner-farm does not find the USB devices" "sudo apt install usbutils"
  fi
  if [[ "$(uname)" == "Darwin" ]]; then
    case "$(rosetta_state)" in
    missing | docker-off) doctor_warn "Rosetta 2 is not used by Docker Desktop: appium runs under QEMU" "./zebrunner.sh setup prints the steps" ;;
    esac
  fi
}

# doctor_settings: the obligatory settings of config/settings.yml and their format, the checks of the devices of
# config/devices.yml of the deploy
doctor_settings() {
  doctor_section "Settings" "$DOCTOR_VARS"
  if [[ ! -f "$DOCTOR_VARS" ]]; then
    doctor_fail "${DOCTOR_VARS} does not exist" "./zebrunner.sh setup"
    return 1
  fi
  local python
  if ! python="$(yaml_python)"; then
    doctor_fail "no python3 with PyYAML: the settings are not checked" "install ansible (README.md#software-prerequisites), its python has PyYAML"
    return 1
  fi
  if ! DOCTOR_SETTINGS="$("$python" patch/settings.py dump roles/common/defaults/main.yml "roles/${DOCTOR_ROLE}/defaults/main.yml" \
    versions.yml "$DOCTOR_VARS" 2>&1)"; then
    doctor_fail "$DOCTOR_SETTINGS" "fix the YAML of ${DOCTOR_VARS} (e.g. the quotes of a value with ':' or '#')"
    DOCTOR_SETTINGS=""
    return 1
  fi
  local legacy
  legacy="$(legacy_settings_file)"
  if [[ -f "$legacy" ]]; then
    doctor_fail "${legacy} of an earlier version overrides ${DOCTOR_VARS}" \
      "./zebrunner.sh migrate moves its settings to ${DOCTOR_VARS} and its devices: to ${DOCTOR_DEVICE_LIST} (README.md#settings)"
  fi
  local name
  local value
  local missing=()
  # the settings of ./zebrunner.sh join
  for name in MCLOUD_URL MCLOUD_TLS_PIN MCLOUD_NODE_TOKEN STF_PROVIDER_HOST PUBLIC_IP PUBLIC_IP_PORT PUBLIC_IP_PROTOCOL \
    STF_PROVIDER_CONNECT_SUB STF_PROVIDER_CONNECT_PUSH SELENIUM_HUB_HOST SELENIUM_HUB_PORT STF_ZMQ_CURVE_SERVER_PUBLIC_KEY \
    STF_ZMQ_CURVE_SECRET_KEY; do
    [[ -n "$(setting "$name")" ]] || missing+=("$name")
  done
  if [[ "$(count_values "${missing[@]}")" -gt 0 ]]; then
    doctor_fail "this host is not enrolled, empty: ${missing[*]}" \
      "./zebrunner.sh join with the join string of ./zebrunner.sh node-invite of mcloud (README.md#node-enrollment)"
  fi
  doctor_private "$DOCTOR_VARS" "the settings" "chmod 600 ${DOCTOR_VARS}"
  value="$(setting MCLOUD_NODE_TOKEN)"
  if [[ -n "$value" && ! "$value" =~ ^mcn1\.([a-z0-9][a-z0-9-]{0,39})\.[A-Za-z0-9_-]{43}$ ]]; then
    doctor_fail "MCLOUD_NODE_TOKEN is not a token of ./zebrunner.sh join" "./zebrunner.sh join with a new join string of ./zebrunner.sh node-invite of mcloud"
  fi
  for name in STF_ZMQ_CURVE_SERVER_PUBLIC_KEY STF_ZMQ_CURVE_SECRET_KEY; do
    value="$(setting "$name")"
    if [[ -n "$value" && ! "$value" =~ ^[0-9a-fA-F]{64}$ ]]; then
      doctor_fail "${name} is not a key of 64 hex characters" "./zebrunner.sh join with a new join string (README.md#node-enrollment)"
    fi
  done
  if [[ "$(setting WG_ENABLED)" == "true" ]]; then
    for name in WG_PRIVATE_KEY WG_SERVER_PUBLIC_KEY; do
      if [[ ! "$(setting "$name")" =~ ^[A-Za-z0-9+/]{42}[AEIMQUYcgkosw048]=$ ]]; then
        doctor_fail "${name} is not a WireGuard key of ./zebrunner.sh join" "./zebrunner.sh join with a new join string (README.md#wireguard-tunnel)"
      fi
    done
    for name in WG_ADDRESS WG_SERVER_ADDRESS WG_ENDPOINT; do
      [[ -n "$(setting "$name")" ]] || doctor_fail "WG_ENABLED is true, ${name} is empty" "./zebrunner.sh join with a new join string (README.md#wireguard-tunnel)"
    done
  fi
  # an access token of an admin of STF of an earlier version: appium updates its device with the node token now
  if [[ -n "$(setting STF_AUTH_TOKEN)" ]]; then
    doctor_warn "STF_AUTH_TOKEN is not used: appium marks its device Unhealthy with the node token of this host" \
      "remove STF_AUTH_TOKEN from ${DOCTOR_VARS} and delete its access token in STF (Settings, Keys)"
  fi
  # the checks of the deploy (roles/common/files/devices.py): the number of the devices or their problems, the ports of
  # DEVICE_PORTS assigned as the deploy assigns them
  local count
  local farm_os=linux
  [[ "$DOCTOR_ROLE" == "mac-devices" ]] && farm_os=macos
  if [[ ! -f "$DOCTOR_DEVICE_LIST" ]]; then
    doctor_fail "${DOCTOR_DEVICE_LIST} does not exist" "./zebrunner.sh setup"
  elif ! count="$("$python" roles/common/files/devices.py file "$farm_os" "$DOCTOR_DEVICE_LIST" "$(setting DEVICE_PORTS)" "$DOCTOR_DEVICES" 2>&1)"; then
    local problem
    while IFS= read -r problem; do
      doctor_fail "$problem" "fix the devices of ${DOCTOR_DEVICE_LIST} (README.md#run-ansible-playbook)"
    done <<< "$count"
  elif [[ "$count" -gt 0 ]]; then
    doctor_ok "${count} devices are declared, their settings are valid"
  else
    doctor_warn "no device is declared" "the devices of ${DOCTOR_DEVICE_LIST} (README.md#run-ansible-playbook)"
  fi
}

# farm_setting <name>: the value of the deployed settings of zebrunner-farm (DOCTOR_FARM_ENV), empty when they are not
# readable or have no such line
farm_setting() {
  sed -n "s/^${1}=//p" "$DOCTOR_FARM_ENV" 2> /dev/null | tail -n 1 | tr -d "'"
}

# doctor_enrollment: what MCloud knows about this host: GET /api/v1/nodes/self of MCLOUD_URL with the token of this host,
# over HTTPS to the pinned TLS key, or for a certificate of a public CA (MCLOUD_TLS_PUBLIC of the deploy) to the name
# PUBLIC_IP with the CAs of the system (mcloud_tls of patch/utility.sh); the token goes to curl on stdin, never in its
# arguments
doctor_enrollment() {
  doctor_section "Enrollment in MCloud"
  local url pin token answer code report
  url="$(setting MCLOUD_URL)"
  pin="$(setting MCLOUD_TLS_PIN)"
  token="$(setting MCLOUD_NODE_TOKEN)"
  if [[ -z "$url" || -z "$pin" || -z "$token" ]]; then
    doctor_fail "this host is not enrolled" "./zebrunner.sh join (README.md#node-enrollment)"
    return 0
  fi
  if ! command -v curl > /dev/null 2>&1 || ! command -v python3 > /dev/null 2>&1; then
    doctor_warn "the enrollment is not checked without curl and python3"
    return 0
  fi
  local public
  public="$(farm_setting MCLOUD_TLS_PUBLIC)"
  mcloud_tls "$url" "$pin" "$public" "$(setting PUBLIC_IP)" "$(setting PUBLIC_IP_PORT)"
  if ! answer="$(printf 'Authorization: Bearer %s\n' "$token" | curl -sS "${MCLOUD_TLS_ARGS[@]}" --max-time 15 \
    -H @- "${MCLOUD_TLS_BASE}/api/v1/nodes/self" -w '\n%{http_code}' 2>&1)"; then
    if [[ "$public" == "true" && ("$answer" == *"SSL"* || "$answer" == *"certificate"* || "$answer" == *"(60)"*) ]]; then
      doctor_fail "the certificate of MCloud ${MCLOUD_TLS_BASE} (on ${url}) is not valid with the CAs of this host: ${answer}" \
        "the deploy found a certificate of a public CA: a wrong MCLOUD_URL or a man in the middle; a self-signed certificate of MCloud now: ./zebrunner.sh ansible (README.md#tls-of-mcloud)"
    elif [[ "$answer" == *"pinned public key"* || "$answer" == *"(90)"* ]]; then
      doctor_fail "the TLS key of MCloud ${url} is not the pinned one" "a wrong MCLOUD_URL or a man in the middle; a new TLS key of MCloud needs a new join string"
    else
      doctor_fail "MCloud ${url} does not answer: ${answer}" "the network to MCloud (MCLOUD_URL is the address of the join string)"
    fi
    return 0
  fi
  code="${answer##*$'\n'}"
  answer="${answer%$'\n'*}"
  case "$code" in
  200) ;;
  401)
    doctor_fail "MCloud does not know the token of this host" "./zebrunner.sh join with a new join string of ./zebrunner.sh node-invite of mcloud"
    return 0
    ;;
  403)
    doctor_fail "MCloud revoked this host" "the administrator of MCloud invites it again (./zebrunner.sh node-invite), then ./zebrunner.sh join"
    return 0
    ;;
  *)
    doctor_fail "MCloud answers ${code} to the check of this host" "MCloud with the node enrollment (README.md#node-enrollment)"
    return 0
    ;;
  esac
  report="$(python3 -c '
import json, sys
node = json.load(sys.stdin)
print("label=%s" % node.get("label", ""))
print("address=%s" % node.get("address", ""))
for device in node.get("devices") or []:
    print("device=%s|%s|%s|%s" % (device.get("serial", ""), device.get("platform", ""), str(bool(device.get("present"))).lower(), str(bool(device.get("bound"))).lower()))
' <<< "$answer" 2> /dev/null)" || {
    doctor_fail "MCloud answers no valid JSON to the check of this host"
    return 0
  }
  local label address line serial platform present bound devices=0 bound_count=0
  label="$(sed -n 's/^label=//p' <<< "$report")"
  address="$(sed -n 's/^address=//p' <<< "$report")"
  doctor_ok "this host is enrolled and active in MCloud as ${label}"
  if [[ "$(tr '[:upper:]' '[:lower:]' <<< "$address")" != "$(setting STF_PROVIDER_HOST | tr '[:upper:]' '[:lower:]')" ]]; then
    doctor_fail "STF_PROVIDER_HOST $(setting STF_PROVIDER_HOST) is not the address of this host in MCloud (${address}): STF refuses its devices" \
      "./zebrunner.sh join with a new join string (it writes the address of the invite)"
  fi
  while IFS='|' read -r line; do
    [[ "$line" == device=* ]] || continue
    IFS='|' read -r serial platform present bound <<< "${line#device=}"
    devices=$((devices + 1))
    if [[ "$bound" == "true" ]]; then
      bound_count=$((bound_count + 1))
    else
      doctor_warn "STF refuses the device ${serial} (${platform}) of this host: it is not bound to it" \
        "STF_PROVIDER_HOST must be the address of the invite, zebrunner-farm restart ${serial} after ./zebrunner.sh ansible"
    fi
    [[ "$present" == "true" ]] || doctor_info "STF knows the device ${serial} (${platform}), it is not connected now"
  done <<< "$report"
  if [[ "$devices" -eq 0 ]]; then
    doctor_info "STF knows no device of this host yet: zebrunner-farm start"
  else
    doctor_ok "STF knows ${devices} devices of this host, ${bound_count} bound to it"
  fi
}

# file_mode <file>: the permissions of the file in octal (e.g. 600)
file_mode() {
  stat -c '%a' "$1" 2> /dev/null || stat -f '%Lp' "$1" 2> /dev/null
}

# doctor_private <file> <description> <fix>: the file with secrets is not readable by the group and the others
doctor_private() {
  local mode
  mode="$(file_mode "$1")"
  [[ -n "$mode" ]] || return 0
  if [[ "${mode: -2}" != "00" ]]; then
    doctor_warn "${2} (${1}) have secrets and are readable by other users (mode ${mode})" "$3"
  fi
}

# doctor_deployment: zebrunner-farm and the containers made with the current settings
doctor_deployment() {
  doctor_section "Deployment"
  if [[ ! -f "$DOCTOR_FARM" ]]; then
    doctor_warn "zebrunner-farm is not deployed" "./zebrunner.sh ansible"
    return 0
  fi
  # the settings zebrunner-farm runs with: the env file of the deploy, sourced as zebrunner-farm does
  local deployed
  # $1 is expanded by the shell that sources the settings
  # shellcheck disable=SC2016
  if [[ ! -r "$DOCTOR_FARM_ENV" ]] || ! deployed="$(env -i PATH=/usr/bin:/bin /bin/bash -c 'set -a && source "$1" && env' _ "$DOCTOR_FARM_ENV" 2> /dev/null)"; then
    doctor_warn "the settings of zebrunner-farm (${DOCTOR_FARM_ENV}) are not readable by $(whoami)" "./zebrunner.sh ansible"
    return 0
  fi
  # zebrunner-farm runs the scripts and the ssh key of the folder of its deploy
  local farm_dir
  farm_dir="$(sed -n 's/^ZEBRUNNER_MCLOUD_AGENT_DIR=//p' <<< "$deployed")"
  if [[ "$farm_dir" != "$MCLOUD_AGENT_DIR_VALUE" ]]; then
    doctor_warn "zebrunner-farm is deployed from another folder: ${farm_dir}" "./zebrunner.sh ansible of this folder ${MCLOUD_AGENT_DIR_VALUE}"
  fi
  # the scripts zebrunner-farm sources and runs: the copies of the deploy owned by root, the same as the ones of this folder
  local lib script
  local stale_scripts=()
  lib="$(sed -n 's/^ZEBRUNNER_FARM_LIB=//p' <<< "$deployed")"
  lib="${lib:-/usr/local/lib/zebrunner-farm}"
  for script in utility.sh ui.sh usb_stats.py usb_map.py metrics.py; do
    cmp -s "${lib}/${script}" "patch/${script}" || stale_scripts+=("$script")
  done
  if [[ "$(count_values "${stale_scripts[@]}")" -gt 0 ]]; then
    doctor_warn "the scripts zebrunner-farm sources (${lib}) are missing or not the ones of this folder: ${stale_scripts[*]}" \
      "./zebrunner.sh ansible copies them"
  fi
  local line
  local name
  local changed=()
  while IFS= read -r line; do
    name="${line%%=*}"
    # the settings of config/: the deployed value of every setting the env file has
    grep -q "^${name}=" <<< "$DOCTOR_SETTINGS" || continue
    [[ "${line#*=}" == "$(setting "$name")" ]] || changed+=("$name")
  done <<< "$deployed"
  local mode
  mode="$(file_mode "$DOCTOR_FARM_ENV")"
  if [[ -n "$mode" && "${mode: -1}" != "0" ]]; then
    doctor_warn "the settings of zebrunner-farm have the secrets of the host and are readable by every user (mode ${mode})" "./zebrunner.sh ansible deploys them readable by this user only"
  fi
  if [[ "$(count_values "${changed[@]}")" -gt 0 ]]; then
    doctor_warn "zebrunner-farm is deployed with other values of ${changed[*]}" \
      "./zebrunner.sh ansible, then zebrunner-farm restart recreates the containers with them"
  else
    doctor_ok "zebrunner-farm is deployed with the current settings"
  fi

  local container
  local host
  local stale=0
  local provider_host
  provider_host="$(setting STF_PROVIDER_HOST)"
  while IFS= read -r container; do
    [[ -n "$container" ]] || continue
    host="$(docker inspect --format '{{range .Config.Env}}{{println .}}{{end}}' "$container" 2> /dev/null | sed -n 's/^STF_PROVIDER_HOST=//p')"
    [[ "$host" == "$provider_host" ]] || stale=$((stale + 1))
  done <<< "$(docker ps -a --filter name=device- --format '{{.Names}}' 2> /dev/null | grep -- '-stf$')"
  if [[ "$stale" -gt 0 ]]; then
    doctor_warn "${stale} devices run with another STF_PROVIDER_HOST than ${provider_host}" "zebrunner-farm restart (after ./zebrunner.sh ansible)"
  fi
}

# doctor_container_env: the variables of the containers (README.md#container-variables): the maps of the settings and
# env of the devices checked as the deploy checks them (roles/common/files/container_env.py), their values with their
# sources, and the env files zebrunner-farm runs with (ZEBRUNNER_FARM_ENV_DIR of its deployed settings)
doctor_container_env() {
  local python
  local folder=""
  local output
  local status
  local line
  if [[ ! -f "$DOCTOR_DEVICE_LIST" ]] || ! python="$(yaml_python)"; then
    return 0
  fi
  doctor_section "Container variables"
  if [[ -r "$DOCTOR_FARM_ENV" ]]; then
    folder="$(farm_setting ZEBRUNNER_FARM_ENV_DIR)"
    [[ -n "$folder" ]] || doctor_warn "the deploy of an earlier version has no variables of the containers" \
      "./zebrunner.sh ansible, then zebrunner-farm restart --rolling creates the containers with them"
  fi
  output="$("$python" roles/common/files/container_env.py file "$DOCTOR_DEVICE_LIST" "$folder" roles/common/defaults/main.yml \
    "roles/${DOCTOR_ROLE}/defaults/main.yml" versions.yml "$DOCTOR_VARS" 2>&1)"
  status=$?
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    if [[ "$status" -ne 0 ]]; then
      doctor_fail "$line" "the map of ${DOCTOR_VARS} or env of the device in ${DOCTOR_DEVICE_LIST} without it (README.md#container-variables)"
      continue
    fi
    case "$line" in
    "ok "*) doctor_ok "${line#ok }" ;;
    "warn "*) doctor_warn "${line#warn }" "./zebrunner.sh ansible, then zebrunner-farm restart --rolling creates the containers with them" ;;
    *) doctor_info "${line#info }" ;;
    esac
  done <<< "$output"
}

# boot_stopped_devices: the names of the deployed devices nothing starts after a reboot without the autostart, separated
# by ', ': udev starts the USB devices of Linux, the devices listener the iOS USB devices of macOS at the login
boot_stopped_devices() {
  local macos=""
  [[ "$(uname)" == "Darwin" ]] && macos=1
  device_list_fields name os connection | awk -F '|' -v macos="$macos" '
    $1 == "" { next }
    { connection = ($3 == "" ? "usb" : tolower($3)) }
    connection != "usb" || (macos && $2 != "ios") { names = names (names == "" ? "" : ", ") $1 }
    END { print names }'
}

# doctor_autostart: the autostart of the containers of the devices after a boot (README.md#autostart): its state, the
# devices that stay stopped after a reboot without it, and AUTOSTART of the settings the next deploy applies
doctor_autostart() {
  local value
  local names
  value="$(setting AUTOSTART | tr '[:upper:]' '[:lower:]')"
  names="$(boot_stopped_devices)"
  if autostart_enabled; then
    doctor_info "autostart of the devices after a boot: on ($(autostart_file))"
    if [[ "$value" == "false" ]]; then
      doctor_warn "AUTOSTART: false of ${DOCTOR_VARS}: the next deploy removes the autostart" \
        "AUTOSTART: true keeps it; ./zebrunner.sh autostart disable removes it now"
    fi
    return 0
  fi
  doctor_info "autostart of the devices after a boot: off"
  if [[ "$value" == "true" ]]; then
    doctor_warn "AUTOSTART: true of ${DOCTOR_VARS}, but the autostart is not installed" "./zebrunner.sh ansible installs it"
  elif [[ -n "$names" ]]; then
    doctor_warn "the autostart is off: after a reboot the containers of ${names} stay stopped until zebrunner-farm start (only the USB devices start by themselves)" \
      "./zebrunner.sh autostart enable (it writes AUTOSTART: true to ${DOCTOR_VARS})"
  fi
}

# wireguard_handshake: the seconds since the last handshake with MCloud of the interface mcloud-node (wg show
# latest-handshakes: 0 is none), nothing when wg cannot tell: it needs root (sudo without a password only) and on macOS
# the utun of the interface (<name>.name of wg-quick)
wireguard_handshake() {
  local interface=mcloud-node
  local output
  if [[ "$(uname)" == "Darwin" ]]; then
    interface="$(cat "${DOCTOR_WG_RUN_DIR}/mcloud-node.name" 2> /dev/null)"
    [[ -n "$interface" ]] || return 0
  fi
  command -v wg > /dev/null 2>&1 || return 0
  output="$(wg show "$interface" latest-handshakes 2> /dev/null || sudo -n wg show "$interface" latest-handshakes 2> /dev/null)"
  output="$(awk 'NR == 1 { print $2 }' <<< "$output")"
  [[ "$output" =~ ^[0-9]+$ ]] || return 0
  if [[ "$output" -eq 0 ]]; then
    echo "never"
  else
    echo "$(($(date +%s) - output))"
  fi
}

# wireguard_deployed: the deploy set up the tunnel to MCloud (its service exists) or its interface is up
wireguard_deployed() {
  local service="$DOCTOR_WG_SERVICE"
  if [[ -z "$service" && "$(uname)" == "Darwin" ]]; then
    service=/Library/LaunchDaemons/com.zebrunner.wireguard.plist
  elif [[ -z "$service" ]]; then
    service=/etc/systemd/system/wg-quick@mcloud-node.service.d/zebrunner.conf
  fi
  [[ -e "$service" ]] || probe local "$(setting WG_ADDRESS)" > /dev/null 2>&1
}

# through_pending_tunnel <host>: the host is MCloud in the tunnel the deploy has not set up yet
through_pending_tunnel() {
  [[ "$DOCTOR_WG_PENDING" == "true" && -n "$1" && "$1" == "$(setting WG_SERVER_ADDRESS)" ]]
}

# doctor_wireguard: the WireGuard tunnel to MCloud of WG_ENABLED (README.md#wireguard-tunnel): the interface mcloud-node
# has WG_ADDRESS, a handshake with MCloud within 3 minutes (MCloud sends one every 2 minutes on a used tunnel, the node
# keeps it with PersistentKeepalive), mcloud-grid answers at the address of MCloud in the tunnel. Before the first
# deploy (./zebrunner.sh join, then doctor) the tunnel does not exist yet: one warning, the checks through it wait
doctor_wireguard() {
  [[ "$(setting WG_ENABLED)" == "true" ]] || return 0
  doctor_section "WireGuard tunnel" "the interface mcloud-node to MCloud $(setting WG_ENDPOINT)"
  local address server handshake restart
  address="$(setting WG_ADDRESS)"
  server="$(setting WG_SERVER_ADDRESS)"
  if [[ "$(uname)" == "Darwin" ]]; then
    restart="sudo launchctl kickstart -k system/com.zebrunner.wireguard (its log: /var/log/zebrunner-wireguard.log); ./zebrunner.sh ansible sets it up"
  else
    restart="sudo systemctl restart wg-quick@mcloud-node (its log: journalctl -u wg-quick@mcloud-node); ./zebrunner.sh ansible sets it up"
  fi
  if ! command -v python3 > /dev/null 2>&1; then
    doctor_warn "the tunnel is not checked without python3"
    return 0
  fi
  if ! wireguard_deployed; then
    DOCTOR_WG_PENDING="true"
    doctor_warn "the WireGuard tunnel to MCloud is not deployed yet: the interface mcloud-node, the handshake and mcloud-grid and the ZeroMQ of STF at WG_SERVER_ADDRESS ${server} are checked after the deploy" \
      "./zebrunner.sh ansible sets it up, then ./zebrunner.sh doctor again"
  elif probe local "$address" > /dev/null 2>&1; then
    doctor_ok "the interface mcloud-node is up with WG_ADDRESS ${address}"
  else
    doctor_fail "the interface mcloud-node is down: WG_ADDRESS ${address} is not an address of this host, the devices cannot publish their ports" "$restart"
  fi
  if [[ "$DOCTOR_WG_PENDING" == "true" ]]; then
    doctor_wireguard_address "$address"
    return 0
  fi
  handshake="$(wireguard_handshake)"
  if [[ -z "$handshake" ]]; then
    doctor_info "the handshake is not checked: wg show needs root (sudo wg show mcloud-node on Linux, sudo wg show on macOS)"
  elif [[ "$handshake" == "never" ]]; then
    doctor_fail "no handshake with MCloud ${server} yet" "the UDP of $(setting WG_ENDPOINT) from this host (the firewall of MCloud: NODES_WG_PORT), the key of this host in MCloud (./zebrunner.sh join again)"
  elif [[ "$handshake" -lt 180 ]]; then
    doctor_ok "the last handshake with MCloud ${server} was ${handshake} seconds ago"
  else
    doctor_fail "the last handshake with MCloud ${server} was ${handshake} seconds ago (more than 3 minutes)" "the UDP of $(setting WG_ENDPOINT) from this host (the firewall of MCloud: NODES_WG_PORT), MCloud revoked this host or knows another key of it (./zebrunner.sh join again)"
  fi
  check_endpoint "mcloud-grid through the tunnel (WG_SERVER_ADDRESS)" "$server" "$(setting SELENIUM_HUB_PORT | grep . || echo 4446)" "the tunnel to MCloud (above) and NODES_WIREGUARD=true of mcloud"
  doctor_wireguard_address "$address"
}

# doctor_wireguard_address <WG_ADDRESS>: MCloud connects to this host through the tunnel, at STF_PROVIDER_HOST
doctor_wireguard_address() {
  if [[ "$(setting STF_PROVIDER_HOST)" != "$1" ]]; then
    doctor_fail "STF_PROVIDER_HOST $(setting STF_PROVIDER_HOST) is not WG_ADDRESS ${1}: MCloud connects to this host through the tunnel" "./zebrunner.sh join with a new join string (README.md#wireguard-tunnel)"
  fi
}

# doctor_network: the endpoints of the MCloud server and the address of this host it connects to
# doctor_tls: the certificate of MCloud the containers of STF trust (patch/tlstrust.py, README.md#tls-of-mcloud): the
# pinned key of the join string with STF_TLS_PIN (by default) for a self-signed or private-CA certificate, none for a
# certificate of a public CA; STF_TLS_INSECURE fails unless it is acknowledged
doctor_tls() {
  [[ "$(setting PUBLIC_IP_PROTOCOL)" == "https" ]] || return 0
  local use_pin=""
  [[ "$(setting STF_TLS_PIN)" == "false" || -z "$(setting MCLOUD_TLS_PIN)" ]] || use_pin="true"
  local out
  local pinned="false"
  # a certificate of a public CA valid for PUBLIC_IP: no pin, the CAs of the system (STF_TLS_INSECURE: the pin)
  local public="false"
  if [[ "$(setting STF_TLS_INSECURE)" == "true" ]]; then
    if [[ "$(setting STF_TLS_INSECURE_ACKNOWLEDGED)" == "true" ]]; then
      doctor_warn "STF_TLS_INSECURE: the containers of STF do not verify the certificate of MCloud (acknowledged)" \
        "a certificate valid for PUBLIC_IP (a public CA, or the self-signed one of the join string) and STF_TLS_INSECURE: false"
    else
      doctor_fail "STF_TLS_INSECURE: the containers of STF do not verify the certificate of MCloud" \
        "a certificate valid for PUBLIC_IP (a public CA, or the self-signed one of the join string) and STF_TLS_INSECURE: false, or STF_TLS_INSECURE_ACKNOWLEDGED: true (README.md#tls-of-mcloud)"
    fi
    if [[ -n "$use_pin" ]]; then
      if ! out="$(python3 patch/tlstrust.py "$(setting PUBLIC_IP)" "$(setting PUBLIC_IP_PORT)" "$(setting MCLOUD_TLS_PIN)" --pin-only 2>&1)"; then
        doctor_fail "the containers of STF send the node token only to the pinned TLS key of MCloud, MCloud has another one: ${out}" \
          "README.md#tls-of-mcloud, then ./zebrunner.sh ansible"
        return 0
      fi
      doctor_ok "the containers of STF send the node token only to the pinned TLS key of MCloud (MCLOUD_TLS_PIN)"
      pinned="true"
    fi
  else
    if ! out="$(python3 patch/tlstrust.py "$(setting PUBLIC_IP)" "$(setting PUBLIC_IP_PORT)" "$(setting MCLOUD_TLS_PIN)" 2>&1)"; then
      doctor_fail "the containers of STF do not trust the certificate of MCloud: ${out}" \
        "README.md#tls-of-mcloud, then ./zebrunner.sh ansible"
      return 0
    elif [[ -n "$out" ]]; then
      doctor_ok "the containers of STF trust the pinned certificate of MCloud (MCLOUD_TLS_PIN)"
      if [[ -n "$use_pin" ]]; then
        doctor_ok "the containers of STF send the node token only to the pinned TLS key of MCloud (MCLOUD_TLS_PIN)"
        pinned="true"
      elif [[ -n "$(setting MCLOUD_TLS_PIN)" ]]; then
        doctor_warn "STF_TLS_PIN: false: the containers of STF send the node token to any certificate for PUBLIC_IP a public CA or the CA of MCloud issues" \
          "STF_TLS_PIN: true (README.md#tls-of-mcloud)"
      fi
    else
      doctor_ok "a public CA signs the certificate of MCloud"
      public="true"
      [[ -z "$use_pin" ]] || doctor_info "public certificate, TLS pin not used: the containers of STF, doctor and mdm verify it with the CAs of the system, a renewal with a new key keeps working"
    fi
  fi
  # the deploy decides the pin (MCLOUD_TLS_PUBLIC and STF_TLS_PINNED of the settings of zebrunner-farm): the certificate
  # changed since
  local deployed
  deployed="$(farm_setting MCLOUD_TLS_PUBLIC)"
  if [[ -n "$deployed" && "$deployed" != "$public" ]]; then
    if [[ "$public" == "true" ]]; then
      doctor_warn "zebrunner-farm is deployed for a self-signed or private-CA certificate of MCloud, a public CA signs it now" \
        "./zebrunner.sh ansible, then zebrunner-farm restart (README.md#tls-of-mcloud)"
    else
      doctor_warn "zebrunner-farm is deployed for a certificate of a public CA of MCloud, it is not one now" \
        "./zebrunner.sh ansible, then zebrunner-farm restart (README.md#tls-of-mcloud)"
    fi
    return 0
  fi
  deployed="$(farm_setting STF_TLS_PINNED)"
  if [[ -n "$deployed" && "$deployed" != "$pinned" ]]; then
    if [[ "$pinned" == "true" ]]; then
      doctor_warn "zebrunner-farm is deployed without the TLS pin for the containers of STF, the certificate of MCloud needs it now" \
        "./zebrunner.sh ansible, then zebrunner-farm restart"
    else
      doctor_warn "zebrunner-farm is deployed with the TLS pin for the containers of STF, the certificate of MCloud does not use it now" \
        "./zebrunner.sh ansible, then zebrunner-farm restart (README.md#tls-of-mcloud)"
    fi
  fi
}

doctor_network() {
  doctor_section "Network"
  if ! command -v python3 > /dev/null 2>&1; then
    doctor_warn "the network is not checked without python3"
    return 0
  fi
  local public_ip
  local port
  local endpoint
  local name
  public_ip="$(setting PUBLIC_IP)"
  port="$(setting PUBLIC_IP_PORT)"
  check_endpoint "MCloud (PUBLIC_IP)" "$public_ip" "$port" \
    "the devices reach the public name of MCloud: resolve it to the address of the MCloud server in its network (e.g. /etc/hosts, README.md#device-hosts-in-a-private-network)"
  # through the tunnel the deploy has not set up yet: checked after it (doctor_wireguard warns)
  through_pending_tunnel "$(setting SELENIUM_HUB_HOST)" ||
    check_endpoint "mcloud-grid (SELENIUM_HUB_HOST)" "$(setting SELENIUM_HUB_HOST)" "$(setting SELENIUM_HUB_PORT)" \
      "the address of the MCloud server and the port of mcloud-grid (4446), see Firewall of mcloud"
  # the devices connect to the SUB and the PUSH of the triproxies only: the dealers are no port of the nodes (MCloud
  # refuses the keys of the nodes there and need not publish them)
  for name in STF_PROVIDER_CONNECT_SUB STF_PROVIDER_CONNECT_PUSH; do
    endpoint="$(setting "$name")"
    [[ -n "$endpoint" ]] || continue
    endpoint="${endpoint#tcp://}"
    through_pending_tunnel "${endpoint%:*}" && continue
    check_endpoint "STF ZeroMQ (${name})" "${endpoint%:*}" "${endpoint##*:}" "tcp://<MCloud server>:<port> of the triproxies, see Firewall of mcloud"
  done

  doctor_tls
  doctor_provider_host
  doctor_plaintext
  doctor_grid_registration
  doctor_remote_connect

  doctor_same_machine
}

# doctor_provider_host: STF_PROVIDER_HOST leads to this host from the MCloud server: the hub registers the Appium nodes
# by it and stf-proxy takes the screens from it; a public address of a NAT often fails inside the same network (no hairpin)
doctor_provider_host() {
  local provider_host
  local provider_address
  local server
  local server_address
  local route_source
  provider_host="$(setting STF_PROVIDER_HOST)"
  [[ -n "$provider_host" ]] || return 0
  # WG_ADDRESS of the tunnel the deploy has not set up yet: doctor_wireguard warns
  [[ "$DOCTOR_WG_PENDING" == "true" && "$provider_host" == "$(setting WG_ADDRESS)" ]] && return 0
  provider_address="$(first_address "$provider_host")"
  if [[ -z "$provider_address" ]]; then
    doctor_fail "STF_PROVIDER_HOST ${provider_host} is not resolved" "an address of this host, or a name the MCloud server resolves"
    return 0
  fi
  server="$(setting SELENIUM_HUB_HOST)"
  is_local_container "$server" && server="$(setting PUBLIC_IP)"
  server_address="$(first_address "$server")"
  [[ -n "$server_address" ]] && route_source="$(probe source "$server_address" 2> /dev/null)"

  if probe local "$provider_address" > /dev/null 2>&1; then
    doctor_ok "STF_PROVIDER_HOST ${provider_host} is an address of this host"
  elif [[ -n "$route_source" && "$(probe kind "$server_address")" != "public" && "$(probe kind "$provider_address")" == "public" ]]; then
    doctor_fail "the MCloud server ${server} (${server_address}) is in the network of this host (${route_source}), STF_PROVIDER_HOST ${provider_host} (${provider_address}) is a public address of a NAT: without the hairpin of the router the hub and stf-proxy cannot connect to it (registration 500 'not reachable from the hub', gray screens)" \
      "a new invite of this host with the address ${route_source} (./zebrunner.sh node-invite <label> ${route_source} of mcloud), then ./zebrunner.sh join (README.md#device-hosts-in-a-private-network)"
  else
    doctor_info "STF_PROVIDER_HOST ${provider_host} (${provider_address}) is not an address of this host: it must lead to this host from the MCloud server (a NAT, a port forwarding)"
  fi
}

# doctor_plaintext: without the WireGuard tunnel the hub reaches Appium and stf-proxy the screens of the devices over plain
# HTTP at STF_PROVIDER_HOST: it and MCloud (SELENIUM_HUB_HOST) are private addresses (a LAN), as the deploy checks
# (README.md#wireguard-tunnel); MCLOUD_ALLOW_PLAINTEXT_NODE makes it a warning
doctor_plaintext() {
  local scope
  local outside
  [[ "$(setting WG_ENABLED)" == "true" ]] && return 0
  if scope="$(probe scope "$(setting STF_PROVIDER_HOST)" "$(setting SELENIUM_HUB_HOST)")"; then
    doctor_ok "The traffic to MCloud stays in a private network (STF_PROVIDER_HOST, SELENIUM_HUB_HOST)"
    return 0
  fi
  outside="$(grep -v ' private$' <<< "$scope" | paste -s -d ',' - | sed 's/,/, /g')"
  if [[ "$(setting MCLOUD_ALLOW_PLAINTEXT_NODE)" == "true" ]]; then
    doctor_warn "MCLOUD_ALLOW_PLAINTEXT_NODE is true and the traffic to MCloud is not in a private network (${outside}): the hub reaches Appium and stf-proxy the screens of the devices unencrypted" \
      "turn the WireGuard tunnel of mcloud on (NODES_WIREGUARD=true) and join this host again (README.md#wireguard-tunnel)"
  else
    doctor_fail "WG_ENABLED is false and the traffic to MCloud is not in a private network (${outside}): the hub would reach Appium and stf-proxy the screens of the devices unencrypted, the deploy refuses it" \
      "turn the WireGuard tunnel of mcloud on (NODES_WIREGUARD=true) and join this host again, or keep MCloud and this host in one private network (README.md#wireguard-tunnel)"
  fi
}

# doctor_grid_registration: how Appium registers with the grid (README.md#grid-registration): over the TLS of MCloud
# without the tunnel, the node token stays encrypted; in plaintext with GRID_TLS=false (deprecated)
doctor_grid_registration() {
  [[ "$(setting WG_ENABLED)" == "true" ]] && return 0
  if [[ "$(setting GRID_TLS)" == "false" ]]; then
    doctor_warn "GRID_TLS is false: Appium registers with the grid on $(setting SELENIUM_HUB_HOST):$(setting SELENIUM_HUB_PORT) in plaintext, the node token of this host crosses the network unencrypted (deprecated)" \
      "update MCloud on the server, remove GRID_TLS from ${DOCTOR_VARS}, then ./zebrunner.sh ansible and zebrunner-farm restart (README.md#grid-registration)"
  elif [[ "$(setting PUBLIC_IP_PROTOCOL)" == "https" ]]; then
    doctor_ok "Appium registers with the grid over the TLS of MCloud (https://$(setting PUBLIC_IP):$(setting PUBLIC_IP_PORT))"
  else
    doctor_warn "PUBLIC_IP_PROTOCOL is not https: Appium registers with the grid in plaintext, the node token of this host crosses the network unencrypted" \
      "MCloud with https (README.md#https of mcloud), then ./zebrunner.sh join again"
  fi
}

# device_list_fields <key>...: the values of the keys of every deployed device, separated by '|', one device per line:
# mcloud-devices.txt has the fields key=value separated by '|' in any order (README.md#devices-management)
device_list_fields() {
  [[ -f "$DOCTOR_DEVICES" ]] || return 0
  awk -F '|' -v keys="$*" '!/^#/ && /=/ {
      split("", value)
      for (i = 1; i <= NF; i++) {
        eq = index($i, "=")
        if (eq > 0) value[substr($i, 1, eq - 1)] = substr($i, eq + 1)
      }
      n = split(keys, key, " ")
      line = value[key[1]]
      for (j = 2; j <= n; j++) line = line "|" value[key[j]]
      print line
    }' "$DOCTOR_DEVICES"
}

# connect_ports: the remote debug (adb connect) ports of the deployed Android devices, separated by spaces: connect_port,
# min_port + 1 without it (min_port is the screen)
connect_ports() {
  device_list_fields os min_port connect_port | awk -F '|' '$1 == "android" {
      if ($3 ~ /^[0-9]+$/) port = $3
      else if ($2 ~ /^[0-9]+$/) port = $2 + 1
      else next
      print port
    }' | paste -s -d ' ' -
}

# doctor_remote_connect: `adb connect` of STF (the remote debug of the Android devices) reaches the devices:
# REMOTE_CONNECT_HOST through the adb relay of mcloud, which forwards their remote debug ports only
doctor_remote_connect() {
  local remote
  local provider_host
  local ports
  local port
  local entries=""
  local relay
  remote="$(setting REMOTE_CONNECT_HOST)"
  provider_host="$(setting STF_PROVIDER_HOST)"
  ports="$(connect_ports)"
  for port in $ports; do
    entries="${entries:+${entries},}${provider_host}:${port}"
  done
  relay="ADB_RELAY=true of .env of mcloud (the relay takes the remote debug ports of the devices from STF) with the ports ${entries:-of the devices} in ADB_RELAY_PORTS, then ./zebrunner.sh restart there"
  if [[ -z "$remote" || "$remote" == "$provider_host" ]]; then
    if [[ "$(probe kind "$(first_address "$provider_host")" 2> /dev/null)" == "private" ]]; then
      doctor_info "adb connect of STF (the remote debug) reaches ${provider_host} from its network only; for the other users: REMOTE_CONNECT_HOST (the public name of MCloud) and ${relay}"
    fi
  elif [[ -z "$ports" ]]; then
    doctor_info "adb connect of STF goes to ${remote}: no Android device is deployed to check the relay with"
  else
    check_endpoint "adb relay of mcloud (REMOTE_CONNECT_HOST)" "$remote" "${ports%% *}" "$relay"
    doctor_info "the remote debug ports of this host (ADB_RELAY_PORTS of mcloud must have them): ${entries}"
  fi
  doctor_remote_allowlist "$remote" "$provider_host" "$ports"
}

# doctor_remote_allowlist <REMOTE_CONNECT_HOST> <STF_PROVIDER_HOST> <ports>: the allowlist of the remote debug of STF
# (README.md#remote-debug) takes the address of the user as the device container sees it: through the adb relay that is
# the address of its PROXY protocol header (from STF_CONNECT_PROXY_FROM only), Docker Desktop shows its own address
doctor_remote_allowlist() {
  [[ -n "$3" && "$(setting STF_CONNECT_ALLOWLIST)" != "false" ]] || return 0
  local fix="then ./zebrunner.sh ansible and zebrunner-farm restart (README.md#remote-debug)"
  if [[ "$(uname)" == "Darwin" && -z "$(setting STF_CONNECT_ALLOW)" ]]; then
    if [[ -z "$(setting STF_CONNECT_ALLOWLIST)" ]]; then
      doctor_warn "Docker Desktop shows its own address to the device containers instead of the users: the allowlist of the remote debug of STF is off on macOS by default, any address that has an adb key of the user connects (over TLS)" \
        "STF_CONNECT_ALLOW with the networks of the users and of Docker Desktop (192.168.65.1 by default) keeps it on, ${fix}"
    else
      doctor_warn "Docker Desktop shows its own address to the device containers instead of the users: the remote debug of STF (the addresses of the user only) refuses every connection" \
        "set STF_CONNECT_ALLOW to that address (192.168.65.1 by default, the log of the device container names it) or STF_CONNECT_ALLOWLIST: false (the adb keys and TLS stay), ${fix}"
    fi
  fi
  if [[ -n "$1" && "$1" != "$2" && -z "$(setting STF_CONNECT_PROXY_FROM)" && "$(setting WG_ENABLED)" != "true" ]]; then
    doctor_warn "the adb relay of mcloud sends the address of the user in a PROXY protocol header, taken from STF_CONNECT_PROXY_FROM only: it is empty, the remote debug refuses the relayed connections" \
      "set STF_CONNECT_PROXY_FROM to the address of the MCloud server as this host sees it (the log of the device container names it), ${fix}"
  fi
}

# device_ports_of_list: the host ports of the deployed devices, one per line: appium_port, min_port-max_port, connect_port
device_ports_of_list() {
  device_list_fields appium_port min_port max_port connect_port | awk -F '|' '$1 ~ /^[0-9]+$/ { print $1 }
    $2 ~ /^[0-9]+$/ && $3 ~ /^[0-9]+$/ { for (port = $2; port <= $3; port++) print port }
    $4 ~ /^[0-9]+$/ { print $4 }'
}

# doctor_same_machine: MCloud on this machine (README.md#devices-on-the-mcloud-server): the ports of the devices are not the
# ports of MCloud
doctor_same_machine() {
  local url host address reserved port used
  url="$(setting MCLOUD_URL)"
  host="${url#*://}"
  host="${host%%[:/]*}"
  [[ -n "$host" ]] || return 0
  address="$(first_address "$host")"
  [[ -n "$address" ]] && probe local "$address" > /dev/null 2>&1 || return 0
  doctor_info "MCloud runs on this machine (${host})"
  reserved="${url##*:} $(setting SELENIUM_HUB_PORT)"
  for name in STF_PROVIDER_CONNECT_SUB STF_PROVIDER_CONNECT_PUSH STF_PROVIDER_CONNECT_APP_DEALER STF_PROVIDER_CONNECT_DEV_DEALER; do
    port="$(setting "$name")"
    reserved="${reserved} ${port##*:}"
  done
  used=""
  for port in $reserved; do
    if grep -qx -- "$port" <<< "$(device_ports_of_list)"; then
      used="${used:+${used} }${port}"
    fi
  done
  if [[ -n "$used" ]]; then
    doctor_fail "the devices use the ports ${used} of MCloud on this machine" "other appium_port, min_port-max_port and connect_port of the devices (README.md#devices-on-the-mcloud-server)"
  else
    doctor_ok "the devices use no port of MCloud on this machine"
  fi
}

# doctor_devices: the deployed devices, their containers and the errors of their logs
doctor_devices() {
  doctor_section "Devices"
  if [[ ! -f "$DOCTOR_DEVICES" ]]; then
    doctor_warn "no devices are deployed (${DOCTOR_DEVICES})" "./zebrunner.sh ansible"
    return 0
  fi
  local udid
  local name
  local connection
  local prefix
  local running
  local line
  local states
  # the failed attempts of Appium to register with the grid and its registrations
  local registration='register with the grid|registered with the (grid|Selenium Grid)'
  states="$(docker ps -a --filter name=device- --format '{{.Names}} {{.State}}' 2> /dev/null)"
  while IFS='|' read -r udid name connection; do
    [[ -n "$udid" ]] || continue
    prefix="device-${name}-${udid}"
    running="$(grep -cF -- "${prefix}-" <<< "$(grep ' running$' <<< "$states")")"
    if [[ "$running" -eq 0 ]]; then
      if [[ "${connection:-usb}" == "usb" && "$(uname)" == "Linux" && ! -L "/dev/${prefix}" ]]; then
        doctor_info "${name}: not plugged in"
      else
        doctor_warn "${name}: no running container" "zebrunner-farm start ${name}"
      fi
      continue
    fi
    doctor_ok "${name}: ${running} containers run"
    # the first attempt of a start races the binding of the device in STF: a registration after the failure clears it
    line="$(docker logs --since 30m --tail 300 "${prefix}-appium" 2>&1 | grep -E "$registration" | tail -n 1)"
    if [[ "$line" == *"register with the grid"* ]]; then
      doctor_warn "${name}: the hub refuses the Appium node: ${line#*\[Appium\] }" \
        "the log of mcloud-grid tells why (e.g. 'is not reachable from the hub': STF_PROVIDER_HOST and appium_port must be reachable from the MCloud server)"
    fi
    if docker logs --since 30m --tail 300 "${prefix}-stf" 2>&1 | grep -q 'refused the CURVE key'; then
      doctor_fail "${name}: STF refuses the CURVE key of this host: MCloud knows another key of it or revoked it" "./zebrunner.sh join with a new join string of ./zebrunner.sh node-invite of mcloud"
    fi
  done <<< "$(device_list_fields id name connection)"
}

# doctor_usb: Linux: the USB devices of the farm that are not on USB (patch/usb_map.py, README.md#usb-map) and the USB
# ports that flapped in 7 days (patch/usb_stats.py, README.md#usb-stability), a warning each: the agent works, such a
# device has no containers or drops its sessions
doctor_usb() {
  [[ "$(uname)" == "Linux" ]] || return 0
  doctor_section "USB" "the USB tree of sysfs, the kernel log of 7 days"
  local output
  local status
  local line
  if ! command -v python3 > /dev/null 2>&1; then
    doctor_info "not checked: no python3"
    return 0
  fi
  # the note of an unreadable kernel log (no last port of a device) is not a line of the summary
  output="$(python3 patch/usb_map.py --summary --devices "$DOCTOR_DEVICES" 2> /dev/null)"
  status=$?
  case "$status" in
  0)
    doctor_ok "every USB device of the farm is on USB"
    ;;
  1)
    while IFS= read -r line; do
      [[ -n "$line" ]] || continue
      doctor_warn "$line" "plug it in (or check its cable and battery): zebrunner-farm doctor usb-map shows the hubs and the free ports (README.md#usb-map)"
    done <<< "$output"
    ;;
  *)
    doctor_info "the USB tree is not checked: no USB devices in sysfs"
    ;;
  esac
  output="$(python3 patch/usb_stats.py --summary --devices "$DOCTOR_DEVICES" 2>&1)"
  status=$?
  case "$status" in
  0)
    doctor_ok "no USB port flapped (more than 10 disconnects a day) in 7 days"
    ;;
  1)
    while IFS= read -r line; do
      [[ -n "$line" ]] || continue
      doctor_warn "$line" "zebrunner-farm doctor usb-stats: the details and the hint (README.md#usb-stability)"
    done <<< "$output"
    ;;
  *)
    doctor_info "not checked: ${output}"
    ;;
  esac
}

# count_values <values...>: the number of the values
count_values() {
  echo "$#"
}

# simulator_ssh <user> <command...>: the command on this Mac as the user of the simulators with the ssh key of the
# simulators, as the containers of a simulator run it
simulator_ssh() {
  local user="$1"
  shift
  ssh -i ssh/id_ed25519 -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=ssh/known_hosts \
    -o LogLevel=ERROR -o ConnectTimeout=10 "${user}@127.0.0.1" "$@"
}

# doctor_simulators: the iOS simulators of a macOS host (README.md#ios-simulators): they run as SIMULATOR_USER, not as
# the user of the deploy, and xcrun simctl of that user over the ssh key of the simulators knows the simulators of the
# deployed devices
doctor_simulators() {
  [[ "$(uname)" == "Darwin" ]] || return 0
  local udids
  udids="$(awk -F '|' '!/^#/ {
      id = ""
      sim = 0
      for (i = 1; i <= NF; i++) {
        if ($i ~ /^id=/) id = substr($i, 4)
        if ($i == "connection=ios-sim") sim = 1
      }
      if (sim && id != "") print id
    }' "$DOCTOR_DEVICES" 2> /dev/null)"
  [[ -n "$udids" ]] || return 0
  doctor_section "iOS simulators"
  local user
  user="$(setting SIMULATOR_USER)"
  user="${user:-$(whoami)}"
  if [[ "$user" == "$(whoami)" ]]; then
    doctor_warn "the simulators run as the user of the deploy ${user}: their apps under test read the secrets of this host and reach its adb server and usbmuxd" \
      "remove SIMULATOR_USER from ${DOCTOR_VARS} (mcloud-sim by default), ./zebrunner.sh ansible, then create the simulators as that user (README.md#ios-simulators)"
  elif ! id -u "$user" > /dev/null 2>&1; then
    doctor_fail "the user ${user} of the simulators does not exist" "./zebrunner.sh ansible creates it (README.md#ios-simulators)"
    return 0
  else
    doctor_ok "the simulators run as ${user}, not as the user of the deploy"
  fi
  local out
  if ! out="$(simulator_ssh "$user" xcrun simctl list devices --json 2>&1)"; then
    doctor_fail "xcrun simctl of ${user} over the ssh key of the simulators failed: $(tail -n 1 <<< "$out")" \
      "Remote Login on for ${user} (System Settings, General, Sharing); ./zebrunner.sh ansible authorizes the key"
    return 0
  fi
  local missing
  # the udids are words of letters, digits and '-' (the checks of the deploy)
  # shellcheck disable=SC2086
  missing="$(python3 -c 'import json, sys
text = sys.stdin.read()
known = {d.get("udid") for ds in json.loads(text[text.find("{"):] or "{}").get("devices", {}).values() for d in ds}
print(" ".join(u for u in sys.argv[1:] if u not in known))' $udids <<< "$out" 2>&1)"
  if [[ -n "$missing" ]]; then
    doctor_fail "the simulators ${missing} of the devices are not simulators of ${user}" \
      "create them as ${user} and put their udids into ${DOCTOR_DEVICE_LIST}, then ./zebrunner.sh ansible (README.md#ios-simulators)"
  else
    doctor_ok "xcrun simctl of ${user} knows the simulators of the devices"
  fi
  [[ "$user" == "$(whoami)" ]] || doctor_sim_firewall "$user"
}

# doctor_sim_firewall <user>: the firewall of the simulators (zebrunner-sim-firewall, README.md#ios-simulators): the user
# of the simulators reaches neither the relay of usbmuxd and the adb server of this host that the user of the deploy
# reaches, nor the socket of usbmuxd; tried over the ssh key of the simulators, as an app under test would connect
doctor_sim_firewall() {
  local user="$1"
  local fix="sudo launchctl kickstart -k system/com.zebrunner.sim-firewall (its log: /var/log/zebrunner-sim-firewall.log); ./zebrunner.sh ansible sets it up (README.md#ios-simulators)"
  if [[ ! -f "$DOCTOR_SIM_FIREWALL" ]]; then
    doctor_warn "the firewall of the simulators is not deployed: their apps under test reach the adb server, usbmuxd and the ports of the devices of this host" \
      "./zebrunner.sh ansible (README.md#ios-simulators)"
    return 0
  fi
  local usbmuxd adb port ports=""
  usbmuxd="$(setting USBMUXD_SOCKET_ADDRESS | sed 's/^.*://')"
  adb="$(setting ADB_SERVER_SOCKET_ADDRESS | sed 's/^.*://')"
  for port in "$usbmuxd" "$adb"; do
    if [[ "$port" =~ ^[0-9]+$ ]] && probe tcp 127.0.0.1 "$port" 1 > /dev/null 2>&1; then
      ports="${ports} ${port}"
    fi
  done
  local out
  # the ports are numbers; the script runs in the shell of the forced command of the key, done tells it ran
  out="$(simulator_ssh "$user" "for p in${ports}; do nc -z -G 3 127.0.0.1 \$p > /dev/null 2>&1 && echo \$p; done;
    [[ -w /var/run/usbmuxd ]] && echo usbmuxd; echo done" 2> /dev/null)"
  if [[ "$(tail -n 1 <<< "$out")" != "done" ]]; then
    doctor_info "the firewall of the simulators is not checked: the ssh key of the simulators runs no command"
    return 0
  fi
  local reached="" line
  while IFS= read -r line; do
    case "$line" in
    usbmuxd) reached="${reached}, the socket of usbmuxd" ;;
    "$usbmuxd") reached="${reached}, the relay of usbmuxd (port ${line})" ;;
    "$adb") reached="${reached}, the adb server (port ${line})" ;;
    esac
  done <<< "$out"
  if [[ -n "$reached" ]]; then
    doctor_warn "the firewall of the simulators is off: ${user} reaches ${reached#, } of this host" "$fix"
  else
    doctor_ok "the firewall of the simulators is on: ${user} reaches neither the adb server nor usbmuxd of this host"
  fi
}

# doctor: all the checks; fails when one of them fails
doctor() {
  ui_banner "MCloud Agent doctor"
  DOCTOR_VARS="$SETTINGS_FILE"
  DOCTOR_DEVICE_LIST="$DEVICES_FILE"
  case "$(uname)" in
  Linux) DOCTOR_ROLE=devices ;;
  Darwin) DOCTOR_ROLE=mac-devices ;;
  *)
    ui_callout error "Unknown OS. Supported OS are Linux and macOS."
    return 1
    ;;
  esac
  doctor_host
  if doctor_settings; then
    doctor_enrollment
    doctor_deployment
    doctor_container_env
    doctor_autostart
    doctor_wireguard
    doctor_network
    doctor_devices
    doctor_simulators
    doctor_usb
  fi
  ui_summary "$DOCTOR_PASSED" "$DOCTOR_WARNINGS" "$DOCTOR_PROBLEMS"
  if [[ "$DOCTOR_PROBLEMS" -gt 0 ]]; then
    ui_muted "${DOCTOR_PROBLEMS} problems and ${DOCTOR_WARNINGS} warnings: fix the problems, then run ./zebrunner.sh doctor again"
    return 1
  elif [[ "$DOCTOR_WARNINGS" -gt 0 ]]; then
    ui_muted "No problems, ${DOCTOR_WARNINGS} warnings"
  else
    ui_muted "No problems"
  fi
}
