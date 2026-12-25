#!/bin/bash
# ./zebrunner.sh doctor (tests/zebrunner_doctor_lib.sh): the WireGuard tunnel to MCloud and the settings of the deployed
# zebrunner-farm.
source "$(dirname "$0")/lib.sh"
# shellcheck source=zebrunner_doctor_lib.sh
source "${REPO}/tests/zebrunner_doctor_lib.sh"

section "doctor"
# ${WORK}/wg_handshake, fails without it (no root)
# the stub body is expanded when the stub runs
# shellcheck disable=SC2016
stub wg '(IFS="|"; echo "wg|$*") >> "${STUB_DIR}/calls.log"
[[ -f "${STUB_DIR}/wg_handshake" ]] || exit 1
printf "%s\t%s\n" "server-key" "$(cat "${STUB_DIR}/wg_handshake")"'
check_not_contains "the tunnel off: no check of the tunnel" "WireGuard" "$(doctor_run)"
cp "${WORK}/vars.wireguard" "$vars"
chmod 600 "$vars"
self_answer 10.234.0.2 > "${WORK}/mcloud/self_answer"
# right after the join, before the first deploy: no service of the tunnel (${WORK}/wg-service), no interface
printf '%s\n' 10.234.0.1:4446 10.234.0.1:7250 10.234.0.1:7270 > "${WORK}/net/closed"
date +%s > "${WORK}/wg_handshake"
reset_calls
output="$(doctor_run)"
check "the tunnel before the deploy: no problem" "0" "$?"
check_contains "the tunnel before the deploy: one warning" \
  "warn the WireGuard tunnel to MCloud is not deployed yet: the interface mcloud-node, the handshake and mcloud-grid and the ZeroMQ of STF at WG_SERVER_ADDRESS 10.234.0.1 are checked after the deploy" "$output"
check_contains "the tunnel before the deploy: the deploy is the fix" "./zebrunner.sh ansible sets it up, then ./zebrunner.sh doctor again" "$output"
check_not_contains "the tunnel before the deploy: the interface is not checked" "the interface mcloud-node is down" "$output"
check "the tunnel before the deploy: the handshake is not checked" "" "$(calls wg)"
check_not_contains "the tunnel before the deploy: nothing is checked through it" "10.234.0.1:" "$output"
check_not_contains "the tunnel before the deploy: WG_ADDRESS is not checked as an address of this host" \
  "STF_PROVIDER_HOST 10.234.0.2 (10.234.0.2) is not an address of this host" "$output"
check_contains "the tunnel before the deploy: the public name of MCloud is checked" \
  "MCloud (PUBLIC_IP): farm.example.com:443 (192.168.88.2) accepts connections" "$output"
check_contains "the tunnel before the deploy: STF_PROVIDER_HOST is still WG_ADDRESS" "STF_PROVIDER_HOST 192.168.77.2 is not WG_ADDRESS 10.234.0.2" \
  "$(sed 's/^STF_PROVIDER_HOST:.*/STF_PROVIDER_HOST: "192.168.77.2"/' "${WORK}/vars.wireguard" > "$vars" && doctor_run)"
cp "${WORK}/vars.wireguard" "$vars"
chmod 600 "$vars"
: > "${WORK}/net/closed"
echo "10.234.0.2" > "${WORK}/net/local"
echo "10.234.0.2" > "${WORK}/net/source"
date +%s > "${WORK}/wg_handshake"
reset_calls
output="$(doctor_run)"
check "the tunnel up passes" "0" "$?"
check_contains "the tunnel has a section" "[ WIREGUARD TUNNEL ]" "$output"
check_contains "the interface of the tunnel is up" "the interface mcloud-node is up with WG_ADDRESS 10.234.0.2" "$output"
check_contains "a recent handshake" "the last handshake with MCloud 10.234.0.1 was" "$output"
check_contains "the handshakes of the interface mcloud-node" "show|mcloud-node|latest-handshakes" "$(calls wg)"
check_contains "mcloud-grid answers through the tunnel" \
  "mcloud-grid through the tunnel (WG_SERVER_ADDRESS): 10.234.0.1:4446 (10.234.0.1) accepts connections" "$output"
check_not_contains "the private WireGuard key is not printed" "$(sed -n 's/^WG_PRIVATE_KEY: "\(.*\)"$/\1/p' "$vars")" "$output"
echo $(($(date +%s) - 600)) > "${WORK}/wg_handshake"
check_contains "an old handshake is a problem" "seconds ago (more than 3 minutes)" "$(doctor_run)"
echo 0 > "${WORK}/wg_handshake"
check_contains "no handshake is a problem" "no handshake with MCloud 10.234.0.1 yet" "$(doctor_run)"
rm -f "${WORK}/wg_handshake"
check_contains "wg without root: the handshake is not checked" "the handshake is not checked: wg show needs root" "$(doctor_run)"
echo "10.234.0.1:4446" > "${WORK}/net/closed"
check_contains "mcloud-grid not answering through the tunnel is a problem" \
  "mcloud-grid through the tunnel (WG_SERVER_ADDRESS): 10.234.0.1:4446 (10.234.0.1) does not accept connections" "$(doctor_run)"
: > "${WORK}/net/closed"
echo "192.168.77.2" > "${WORK}/net/local"
# deployed: the service of the tunnel exists
: > "${WORK}/wg-service"
output="$(doctor_run)"
check "the tunnel down fails" "1" "$?"
check_contains "the interface of the tunnel is down" "the interface mcloud-node is down: WG_ADDRESS 10.234.0.2 is not an address of this host" "$output"
check_contains "the fix of the tunnel down" "sudo systemctl restart wg-quick@mcloud-node" "$output"
sed -i.bak 's/^WG_SERVER_PUBLIC_KEY:.*/WG_SERVER_PUBLIC_KEY: "abc"/' "$vars" && rm -f "${vars}.bak"
check_contains "an invalid WireGuard key is a problem" "WG_SERVER_PUBLIC_KEY is not a WireGuard key of ./zebrunner.sh join" "$(doctor_run)"
rm -f "${WORK}/bin/wg" "${WORK}/wg-service"
echo "192.168.77.2" > "${WORK}/net/source"
self_answer 192.168.77.2 > "${WORK}/mcloud/self_answer"
cp "${WORK}/vars.joined" "$vars"
chmod 600 "$vars"

# the settings of zebrunner-farm rendered with another STF_PROVIDER_HOST, then with the settings
if command -v ansible > /dev/null 2>&1; then
  # render_farm_env [ansible arguments...]: the settings of zebrunner-farm of the deploy of the current settings
  render_farm_env() {
    render "${AGENT}/roles/common/templates/zebrunner-farm.env" "${WORK}/farm.env" --extra-vars common_farm_os=linux \
      --extra-vars "@${AGENT}/roles/common/defaults/main.yml" --extra-vars "@${AGENT}/roles/devices/defaults/main.yml" \
      --extra-vars "@${AGENT}/versions.yml" --extra-vars "common_farm_env_dir=${WORK}/farm-env" --extra-vars "@${vars}" "$@"
  }
  cp "$FARM_SCRIPT" "${WORK}/farm"
  render_farm_env --extra-vars "STF_PROVIDER_HOST=1.2.3.4" || exit 1
  check_contains "a deployment with other settings is reported" "zebrunner-farm is deployed with other values of STF_PROVIDER_HOST" "$(doctor_run)"
  render_farm_env --extra-vars "DEVICE_VERSION=0.1" || exit 1
  check_contains "a deployment with another version is reported" "zebrunner-farm is deployed with other values of DEVICE_VERSION" "$(doctor_run)"
  mkdir -p "${WORK}/farm-lib"
  render_farm_env --extra-vars "common_farm_lib_dir=${WORK}/farm-lib" || exit 1
  check_contains "the scripts zebrunner-farm sources, missing in the folder of the deploy, are reported" \
    "the scripts zebrunner-farm sources (${WORK}/farm-lib) are missing or not the ones of this folder: utility.sh ui.sh usb_stats.py usb_map.py metrics.py" \
    "$(doctor_run)"
  cp "${AGENT}/patch/utility.sh" "${AGENT}/patch/ui.sh" "${AGENT}/patch/usb_stats.py" "${AGENT}/patch/usb_map.py" \
    "${AGENT}/patch/metrics.py" "${WORK}/farm-lib/"
  check_not_contains "the scripts zebrunner-farm sources are the ones of this folder" "are missing or not the ones" "$(doctor_run)"
  echo "# changed" >> "${WORK}/farm-lib/ui.sh"
  check_contains "another script zebrunner-farm sources is reported" "are missing or not the ones of this folder: ui.sh" "$(doctor_run)"
  render_farm_env || exit 1
  chmod 644 "${WORK}/farm.env"
  output="$(doctor_run)"
  check_contains "a deployment with the settings" "zebrunner-farm is deployed with the current settings" "$output"
  check_contains "a deployment without the variables of the containers is reported" \
    "warn the variables of the containers are not deployed (${WORK}/farm-env)" "$output"
  # the env files of the containers of the deploy (README.md#container-variables)
  mkdir -p "${WORK}/farm-env"
  "$YAML_PYTHON" -c 'import json, os, sys, yaml
sys.path.insert(0, os.path.join(sys.argv[1], "roles/common/files"))
import container_env
settings = yaml.safe_load(open(os.path.join(sys.argv[1], "roles/common/defaults/main.yml")))
settings.update(yaml.safe_load(open(os.path.join(sys.argv[1], "config/settings.yml"))))
devices = yaml.safe_load(open(os.path.join(sys.argv[1], "config/devices.yml")))["devices"]
for name, text in container_env.render(settings, devices).items():
    open(os.path.join(sys.argv[2], name), "w").write(text)' "$AGENT" "${WORK}/farm-env"
  check_contains "a deployment with the variables of the containers" \
    "ok   zebrunner-farm is deployed with the current variables of the containers (${WORK}/farm-env)" "$(doctor_run)"
  echo "LOG_LEVEL=debug" >> "${WORK}/farm-env/appium.env"
  check_contains "a deployment with other variables of the containers is reported" \
    "warn zebrunner-farm is deployed with other variables of the containers: appium.env" "$(doctor_run)"
  rm -rf "${WORK}/farm-env"
  check_contains "readable settings of zebrunner-farm are reported" \
    "the settings of zebrunner-farm have the secrets of the host and are readable by every user (mode 644)" "$output"
  chmod 600 "${WORK}/farm.env"
  check_not_contains "private settings of zebrunner-farm" "readable by every user" "$(doctor_run)"
  rm -f "${WORK}/farm.env"
  check_contains "the settings of a deployment are missing" "the settings of zebrunner-farm (${WORK}/farm.env) are not readable" "$(doctor_run)"
  rm -f "${WORK}/farm"
else
  skip_check "the settings of the deployed zebrunner-farm" "no ansible"
fi

finish
