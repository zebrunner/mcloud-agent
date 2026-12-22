#!/bin/bash
# ./zebrunner.sh doctor (tests/zebrunner_doctor_lib.sh): the TLS of the containers of STF, the ports and the names of
# MCloud, the token and the files of the settings and of the devices, the variables of the containers.
source "$(dirname "$0")/lib.sh"
# shellcheck source=zebrunner_doctor_lib.sh
source "${REPO}/tests/zebrunner_doctor_lib.sh"

section "doctor"
output="$(doctor_run)"
check_contains "a certificate of a public CA" "a public CA signs the certificate of MCloud" "$output"
check_contains "a certificate of a public CA: the pin is not used (STF_TLS_PIN)" \
  "info public certificate, TLS pin not used" "$output"
check_not_contains "a certificate of a public CA: the containers get no pin" "send the node token only to the pinned TLS key" "$output"
check "a certificate of a public CA: no option of tlstrust.py" "farm.example.com 443 ${pin}" "$(tail -n 1 "${WORK}/tls-args")"
echo "STF_TLS_PINNED=true" > "${WORK}/farm.env"
check_contains "a deploy with the pin for a certificate of a public CA now is reported" \
  "zebrunner-farm is deployed with the TLS pin for the containers of STF, the certificate of MCloud does not use it now" "$(doctor_run)"
printf 'MCLOUD_TLS_PUBLIC=false\nSTF_TLS_PINNED=true\n' > "${WORK}/farm.env"
check_contains "a deploy for a self-signed certificate, a public one now, is reported" \
  "zebrunner-farm is deployed for a self-signed or private-CA certificate of MCloud, a public CA signs it now" "$(doctor_run)"
printf 'MCLOUD_TLS_PUBLIC=true\nSTF_TLS_PINNED=false\n' > "${WORK}/farm.env"
check_not_contains "a deploy for the certificate of a public CA is the current one" "zebrunner-farm is deployed" "$(doctor_run)"
printf 'MCLOUD_TLS_PUBLIC=false\nSTF_TLS_PINNED=true\n' > "${WORK}/farm.env"
echo pinned > "${WORK}/net/tls"
output="$(doctor_run)"
check_contains "the pinned self-signed certificate" "the containers of STF trust the pinned certificate of MCloud" "$output"
check_contains "a self-signed certificate: the containers send the node token to the pinned key only (STF_TLS_PIN)" \
  "ok   the containers of STF send the node token only to the pinned TLS key of MCloud (MCLOUD_TLS_PIN)" "$output"
check_not_contains "a self-signed certificate: the pin is used" "TLS pin not used" "$output"
check_not_contains "a deploy with the pin for a self-signed certificate is the current one" "zebrunner-farm is deployed" "$output"
printf 'MCLOUD_TLS_PUBLIC=true\nSTF_TLS_PINNED=false\n' > "${WORK}/farm.env"
check_contains "a deploy for a certificate of a public CA, a self-signed one now, is reported" \
  "zebrunner-farm is deployed for a certificate of a public CA of MCloud, it is not one now" "$(doctor_run)"
echo "STF_TLS_PINNED=false" > "${WORK}/farm.env"
check_contains "a deploy without the pin for a self-signed certificate now is reported" \
  "zebrunner-farm is deployed without the TLS pin for the containers of STF, the certificate of MCloud needs it now" "$(doctor_run)"
rm -f "${WORK}/farm.env"
echo "fail the TLS key is not the pinned one" > "${WORK}/net/tls"
check_contains "a certificate the containers do not trust is a problem" \
  "the containers of STF do not trust the certificate of MCloud: the TLS key is not the pinned one" "$(doctor_run)"
echo pinned > "${WORK}/net/tls"
echo 'STF_TLS_PIN: false' >> "$vars"
output="$(doctor_run)"
check_contains "STF_TLS_PIN false with a self-signed certificate is a warning" \
  "warn STF_TLS_PIN: false: the containers of STF send the node token to any certificate for PUBLIC_IP a public CA or the CA of MCloud issues" \
  "$output"
rm -f "${WORK}/net/tls"
output="$(doctor_run)"
check_not_contains "STF_TLS_PIN false with a certificate of a public CA: nothing to tell" "STF_TLS_PIN" "$output"
check_not_contains "STF_TLS_PIN false: no pin at all" "TLS pin not used" "$output"
sed -i.bak '/^STF_TLS_PIN:/d' "$vars" && rm -f "${vars}.bak"
echo 'STF_TLS_INSECURE: true' >> "$vars"
output="$(doctor_run)"
check_contains "STF_TLS_INSECURE is a problem" "FAIL STF_TLS_INSECURE: the containers of STF do not verify the certificate of MCloud" "$output"
check_contains "STF_TLS_INSECURE: the pin is still checked" \
  "ok   the containers of STF send the node token only to the pinned TLS key of MCloud (MCLOUD_TLS_PIN)" "$output"
check_contains "STF_TLS_INSECURE: the key only, not the chain and the name" "--pin-only" "$(tail -n 1 "${WORK}/tls-args")"
echo "fail the TLS key is not the pinned one" > "${WORK}/net/tls"
check_contains "STF_TLS_INSECURE: another key of MCloud is a problem" \
  "the containers of STF send the node token only to the pinned TLS key of MCloud, MCloud has another one: the TLS key is not the pinned one" \
  "$(doctor_run)"
rm -f "${WORK}/net/tls"
echo 'STF_TLS_INSECURE_ACKNOWLEDGED: true' >> "$vars"
output="$(doctor_run)"
check_contains "an acknowledged STF_TLS_INSECURE is a warning" \
  "warn STF_TLS_INSECURE: the containers of STF do not verify the certificate of MCloud (acknowledged)" "$output"
check_not_contains "an acknowledged STF_TLS_INSECURE is no problem" "FAIL STF_TLS_INSECURE" "$output"
sed -i.bak -e '/^STF_TLS_INSECURE:/d' -e '/^STF_TLS_INSECURE_ACKNOWLEDGED:/d' "$vars" && rm -f "${vars}.bak"
echo "192.168.88.2:4446" > "${WORK}/net/closed"
check_contains "a closed port is a problem" "192.168.88.2:4446 (192.168.88.2) does not accept connections: Connection refused" "$(doctor_run)"
: > "${WORK}/net/closed"
echo "mcloud.other.com 10.0.0.1" > "${WORK}/net/hosts"
check_contains "an unresolved server is a problem" "MCloud (PUBLIC_IP): farm.example.com is not resolved" "$(doctor_run)"
echo "farm.example.com 192.168.88.2" > "${WORK}/net/hosts"

sed -i.bak 's/^MCLOUD_NODE_TOKEN:.*/MCLOUD_NODE_TOKEN: "mcn1.x"/' "$vars" && rm -f "${vars}.bak"
check_contains "an invalid token is a problem" "MCLOUD_NODE_TOKEN is not a token of ./zebrunner.sh join" "$(doctor_run)"
check_not_contains "no access token of an admin of STF" "STF_AUTH_TOKEN" "$(doctor_run)"
echo 'STF_AUTH_TOKEN: "admin-token"' >> "$vars"
output="$(doctor_run)"
check_contains "an access token of an admin of STF is reported" \
  "STF_AUTH_TOKEN is not used: appium marks its device Unhealthy with the node token of this host" "$output"
check_contains "removing it is the fix" "delete its access token in STF (Settings, Keys)" "$output"
check_not_contains "the token is not shown" "admin-token" "$output"
chmod 644 "$vars"
check_contains "readable settings are reported" "have secrets and are readable by other users (mode 644)" "$(doctor_run)"
cp "${AGENT}/config/settings.yml.original" "$vars"
output="$(doctor_run)"
check_contains "a host without the enrollment is reported" "this host is not enrolled, empty: MCLOUD_URL MCLOUD_TLS_PIN MCLOUD_NODE_TOKEN" "$output"
check_contains "join is the fix" "./zebrunner.sh join with the join string of ./zebrunner.sh node-invite of mcloud" "$output"
mkdir -p "${AGENT}/roles/devices/vars"
touch "${AGENT}/roles/devices/vars/main.yml"
check_contains "the settings of an earlier version are a problem" \
  "roles/devices/vars/main.yml of an earlier version overrides config/settings.yml" "$(doctor_run)"
rm -rf "${AGENT}/roles/devices/vars"
mv "${AGENT}/config/devices.yml" "${WORK}/devices.yml"
check_contains "no devices file" "config/devices.yml does not exist" "$(doctor_run)"
mv "${WORK}/devices.yml" "${AGENT}/config/devices.yml"
check_contains "the devices are checked as by the deploy" "2 devices are declared, their settings are valid" "$(doctor_run)"
cp "${AGENT}/config/devices.yml" "${WORK}/devices.yml"
printf '  - {id: R28M1384YQY, os: android, name: Other, appium_port: 7501, min_port: 7505, max_port: 7510}\n' >> "${AGENT}/config/devices.yml"
check_contains "a duplicate device is a problem" "Duplicate devices found! Duplicate IDs: ['R28M1384YQY']" "$(doctor_run)"
cp "${WORK}/devices.yml" "${AGENT}/config/devices.yml"
printf '  - {id: sim1, os: ios, name: Sim, appium_port: 7501, min_port: 7505, max_port: 7510, connection: ios-sim}\n' >> "${AGENT}/config/devices.yml"
check_contains "a connection of another OS is a problem" "Invalid connection 'ios-sim' of device 'Sim'" "$(doctor_run)"
cp "${WORK}/devices.yml" "${AGENT}/config/devices.yml"
printf '  - {id: pooled, os: android, name: Pooled}\n' >> "${AGENT}/config/devices.yml"
check_contains "a device without its ports is a problem without DEVICE_PORTS" "Invalid settings of device 'Pooled'" "$(doctor_run)"
cp "$vars" "${WORK}/settings-ports.yml"
echo 'DEVICE_PORTS: 7600-7699' >> "$vars"
check_contains "the ports of DEVICE_PORTS are assigned as by the deploy" "3 devices are declared, their settings are valid" "$(doctor_run)"
echo 'DEVICE_PORTS: 7600' >> "$vars"
check_contains "an invalid DEVICE_PORTS is a problem" "DEVICE_PORTS '7600' of config/settings.yml is not a range of ports" "$(doctor_run)"
cp "${WORK}/settings-ports.yml" "$vars"
cp "${WORK}/devices.yml" "${AGENT}/config/devices.yml"
cp "$vars" "${WORK}/settings.yml"
# the variables of the containers (README.md#container-variables)
output="$(doctor_run)"
check_contains "the defaults of the agent of the variables of the containers" \
  "info appium (APPIUM_ENV): RECORDING_CARD=true (default), RECORDING_TIMESTAMP=true (default)" "$output"
check_not_contains "no deploy: the env files are not compared" "variables of the containers are not deployed" "$output"
printf 'APPIUM_ENV:\n  RECORDING_CARD: "false"\nSTF_ENV:\n  STF_PROVIDER_GROUP_TIMEOUT: "7200"\n' >> "$vars"
printf '    env: {connector: {ADB_POLLING_SEC: "10"}}\n' >> "${AGENT}/config/devices.yml"
output="$(doctor_run)"
check_contains "the variables of the farm over the defaults of the agent" \
  "info appium (APPIUM_ENV): RECORDING_CARD=false (farm), RECORDING_TIMESTAMP=true (default)" "$output"
check_contains "the variables of the farm of stf" "info stf (STF_ENV): STF_PROVIDER_GROUP_TIMEOUT=7200 (farm)" "$output"
check_contains "the variables of a device" "connector (env of the device in config/devices.yml): ADB_POLLING_SEC=10 (device)" "$output"
printf 'UPLOADER_ENV:\n  AWS_SECRET_ACCESS_KEY: "x"\n' >> "$vars"
check_contains "a variable of the agent is a problem with its owner" \
  "FAIL UPLOADER_ENV of config/settings.yml: AWS_SECRET_ACCESS_KEY is owned by the agent, it comes from the S3_* settings of config/settings.yml" \
  "$(doctor_run)"
cp "${WORK}/settings.yml" "$vars"
cp "${WORK}/devices.yml" "${AGENT}/config/devices.yml"
echo "PUBLIC_IP: [demo" >> "$vars"
check_contains "settings of invalid YAML are a problem" "config/settings.yml is not valid YAML" "$(doctor_run)"
cp "${WORK}/settings.yml" "$vars"
rm -f "$vars"
check_contains "no settings" "config/settings.yml does not exist" "$(doctor_run)"

finish
