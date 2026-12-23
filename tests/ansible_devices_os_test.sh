#!/bin/bash
# Ansible roles: the checks of the settings of the devices of the role of each OS (the connections) and the ports of
# DEVICE_PORTS.
source "$(dirname "$0")/lib.sh"
# shellcheck source=ansible_lib.sh
source "${REPO}/tests/ansible_lib.sh"

section "devices settings check"
while IFS='=' read -r devices expected; do
  check_contains "mac-devices: ${devices}" "$expected" "$(playbook mac-devices --tags validate --extra-vars "{\"devices\": ${devices}}")"
done << 'EOF'
[{"id": "a", "name": "TV", "os": "ios", "appium_port": 1, "adb_port": 2, "min_port": 3, "max_port": 4, "connection": "wireless"}]=failed=0
[{"id": "a", "name": "TV", "os": "ios", "appium_port": 1, "adb_port": 2, "min_port": 3, "max_port": 4, "connection": "proxy", "address": "10.0.0.5"}]=failed=0
[{"id": "a", "name": "TV", "os": "ios", "appium_port": 1, "adb_port": 2, "min_port": 3, "max_port": 4, "connection": "proxy"}]=Invalid connection 'proxy' of device 'TV'
[{"id": "a", "name": "A", "os": "ios", "appium_port": 1, "adb_port": 2, "min_port": 3, "max_port": 4, "connection": "bluetooth"}]=Invalid connection 'bluetooth' of device 'A'
[{"id": "a", "name": "Sim", "os": "ios", "appium_port": 1, "adb_port": 2, "min_port": 3, "max_port": 4, "connection": "ios-sim"}]=Invalid connection 'ios-sim' of device 'Sim'
[{"id": "a", "name": "Sim", "os": "android", "appium_port": 1, "adb_port": 2, "min_port": 3, "max_port": 6, "connection": "ios-sim", "wda_port": 8110}]=Invalid connection 'ios-sim' of device 'Sim'
[{"id": "a", "name": "Emu", "os": "ios", "appium_port": 1, "adb_port": 2, "min_port": 3, "max_port": 4, "connection": "android-sim"}]=Invalid connection 'android-sim' of device 'Emu'
[{"id": "a", "name": "Sim", "os": "ios", "appium_port": 1, "adb_port": 2, "min_port": 3, "max_port": 4, "connection": "ios-sim", "wda_port": 8110}, {"id": "b", "name": "Emu", "os": "android", "appium_port": 5, "adb_port": 6, "min_port": 7, "max_port": 10, "connection": "android-sim", "address": "host.docker.internal:5555"}]=failed=0
[{"id": "a", "name": "A", "os": "ios", "appium_port": 1, "adb_port": 2, "min_port": 3, "max_port": 4, "connection": "simulator", "wda_port": 8110}]=Invalid connection 'simulator' of device 'A'
[{"id": "a", "name": "A", "os": "ios", "appium_port": 1, "adb_port": 2, "min_port": 3, "max_port": 4, "connection": "ios-sim", "wda_port": 8110}, {"id": "b", "name": "B", "os": "ios", "appium_port": 5, "adb_port": 6, "min_port": 7, "max_port": 8, "connection": "ios-sim", "wda_port": 8111}]=The host ports [8110, 8111, 8111, 8112] of the iOS simulators
[{"id": "a", "name": "A", "os": "ios", "appium_port": 8110, "adb_port": 2, "min_port": 3, "max_port": 4}, {"id": "b", "name": "B", "os": "ios", "appium_port": 5, "adb_port": 6, "min_port": 7, "max_port": 8, "connection": "ios-sim", "wda_port": 8110}]=The host ports [8110, 8111] of the iOS simulators
[{"id": "a", "name": "A", "os": "android", "appium_port": 1, "adb_port": 7422, "min_port": 3, "max_port": 6}, {"id": "b", "name": "B", "os": "android", "appium_port": 7, "adb_port": 7422, "min_port": 8, "max_port": 11}]=The host ports [7422, 7422] of the iOS simulators
[{"id": "a", "name": "A", "os": "android", "appium_port": 1, "adb_port": 7422, "min_port": 3, "max_port": 6}, {"id": "b", "name": "B", "os": "android", "appium_port": 7, "adb_port": 7422, "min_port": 8, "max_port": 11, "connection": "wireless"}]=failed=0
[{"id": "a", "name": "A", "os": "android", "appium_port": 1, "min_port": 3, "max_port": 4}]=Invalid settings of device 'A'
[{"id": "a", "name": "A", "os": "ios", "appium_port": 1, "min_port": 3, "max_port": 4}]=failed=0
EOF
while IFS='=' read -r devices expected; do
  check_contains "devices: ${devices}" "$expected" "$(playbook devices --tags validate --extra-vars "{\"devices\": ${devices}}")"
done << 'EOF'
[{"id": "a", "name": "WiFi", "os": "ios", "appium_port": 1, "adb_port": 2, "min_port": 3, "max_port": 4, "connection": "wireless"}]=Invalid connection 'wireless' of device 'WiFi'
[{"id": "a", "name": "WiFi", "os": "ios", "appium_port": 1, "adb_port": 2, "min_port": 3, "max_port": 4, "connection": "wireless", "address": "10.0.0.7"}]=failed=0
[{"id": "a", "name": "WiFi", "os": "android", "appium_port": 1, "adb_port": 2, "min_port": 3, "max_port": 6, "connection": "wireless"}]=failed=0
[{"id": "a", "name": "Sim", "os": "ios", "appium_port": 1, "adb_port": 2, "min_port": 3, "max_port": 4, "connection": "ios-sim", "wda_port": 8110}]=Invalid connection 'ios-sim' of device 'Sim'
[{"id": "a", "name": "Emu", "os": "android", "appium_port": 1, "adb_port": 2, "min_port": 3, "max_port": 6, "connection": "android-sim", "address": "10.0.0.9:5555"}]=failed=0
[{"id": "a", "name": "Emu", "os": "ios", "appium_port": 1, "adb_port": 2, "min_port": 3, "max_port": 4, "connection": "android-sim"}]=Invalid connection 'android-sim' of device 'Emu'
[{"id": "a", "name": "Emu", "os": "android", "appium_port": 1, "adb_port": 2, "min_port": 3, "max_port": 6, "connection": "emulator"}]=Invalid connection 'emulator' of device 'Emu'
[{"id": "a", "name": "TV", "os": "ios", "appium_port": 1, "adb_port": 2, "min_port": 3, "max_port": 4, "connection": "proxy", "address": "10.0.0.5"}]=failed=0
[{"id": "a", "name": "A", "os": "android", "appium_port": 1, "min_port": 3, "max_port": 6, "connection": "wireless"}]=failed=0
EOF

# the shared checks of the role common with the parameters of the role of the OS
extra='{"devices": [{"id": "a", "name": "A", "os": "android", "appium_port": 1, "min_port": 3, "max_port": 4, "connect_port": 1}]}'
check_contains "mac-devices: adb_port is obligatory for a USB Android device" "are obligatory, adb_port for a USB Android device;" \
  "$(playbook mac-devices --tags validate --extra-vars "$extra")"
check_contains "devices: an invalid USB_DEVICE_GROUP fails" "USB_DEVICE_GROUP must be the name of a group" \
  "$(playbook devices --tags validate --extra-vars '{"USB_DEVICE_GROUP": "plug dev"}')"
check_contains "devices: adb_port is not obligatory" "max_port are obligatory;" "$(playbook devices --tags validate --extra-vars "$extra")"

section "the ports of DEVICE_PORTS"
# the last deploy (common_devices_file): B keeps its ports of the pool, C had ports out of it
printf '%s\n' "id=b|appium_port=7406|min_port=7407|max_port=7411" "id=c|appium_port=7300|min_port=7301|max_port=7305" \
  > "${WORK}/deployed.txt"
pool="{\"DEVICE_PORTS\": \"7400-7499\", \"common_devices_file\": \"${WORK}/deployed.txt\", \"devices\": [
  {\"id\": \"a\", \"name\": \"A\", \"os\": \"android\", \"connection\": \"wireless\"},
  {\"id\": \"b\", \"name\": \"B\", \"os\": \"ios\", \"connection\": \"wireless\", \"address\": \"10.0.0.7\"},
  {\"id\": \"c\", \"name\": \"C\", \"os\": \"android\", \"connection\": \"wireless\"}]}"
for role in devices mac-devices; do
  output="$(playbook "$role" --tags validate --extra-vars "$pool")"
  check_contains "${role}: a device takes the first free ports" \
    "Device 'A' takes appium_port 7400, min_port-max_port 7401-7405 of DEVICE_PORTS." "$output"
  check_not_contains "${role}: a device keeps the ports of its last deploy" "Device 'B'" "$output"
  check_contains "${role}: a deployed device with other ports is restarted" \
    "its running containers keep the earlier ones until zebrunner-farm restart C." "$output"
  check_contains "${role}: the devices with their ports are valid" "The settings of the 3 devices are valid." "$output"
  check_contains "${role}: an invalid DEVICE_PORTS fails" "DEVICE_PORTS '80' of config/settings.yml is not a range of ports" \
    "$(playbook "$role" --tags validate --extra-vars '{"DEVICE_PORTS": "80"}')"
done
check_contains "without DEVICE_PORTS a device needs its ports" "DEVICE_PORTS of config/settings.yml assigns the ports left out" \
  "$(playbook devices --tags validate --extra-vars "${pool/7400-7499/}")"
check_contains "the example devices need no DEVICE_PORTS" "failed=0" "$(playbook "$OS_ROLE" --tags validate)"
# the files only (no precheck): the list of the devices has the ports of the pool
output="$(playbook "$OS_ROLE" --check --diff --tags files --extra-vars "$pool")"
check_contains "the list of the devices has the ports of the pool" \
  "+id=a|os=android|name=A|location=|appium_port=7400|adb_port=|min_port=7401|max_port=7405|connection=wireless|" "$output"
check_contains "the list of the devices has the ports of the last deploy" "+id=b|os=ios|name=B|location=|appium_port=7406|adb_port=|min_port=7407|max_port=7411|" \
  "$output"

finish
