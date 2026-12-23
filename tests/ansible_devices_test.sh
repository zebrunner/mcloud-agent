#!/bin/bash
# Ansible roles: the checks of the settings of the devices of both roles: the obligatory settings, the ports and the ids
# and names (tests/ansible_devices_options_test.sh: the other ones).
source "$(dirname "$0")/lib.sh"
# shellcheck source=ansible_lib.sh
source "${REPO}/tests/ansible_lib.sh"

section "devices settings check"
for role in devices mac-devices; do
  check_contains "${role}: example settings are valid" "failed=0" "$(playbook "$role" --tags validate)"
  while IFS='=' read -r devices expected; do
    output="$(playbook "$role" --tags validate --extra-vars "{\"devices\": ${devices}}")"
    check_contains "${role}: ${devices}" "$expected" "$output"
  done << 'EOF'
[{"id": "a", "name": "A", "os": "ios", "adb_port": 2, "min_port": 3, "max_port": 4}]=Invalid settings of device 'A'
[{"id": "a", "os": "ios", "appium_port": 1, "adb_port": 2, "min_port": 3, "max_port": 4}]=Invalid settings of device 'a'
[{"id": "a", "name": "A", "os": "windows", "appium_port": 1, "adb_port": 2, "min_port": 3, "max_port": 4}]=Invalid settings of device 'A'
[{"id": "a", "name": "A", "os": "ios", "appium_port": 1, "adb_port": 2, "min_port": 9, "max_port": 4}]=Invalid settings of device 'A'
[{"id": "a", "name": "A", "os": "ios", "appium_port": 1, "adb_port": 2, "min_port": 3, "max_port": 70000}]=Invalid settings of device 'A'
[{"id": "a", "name": "A", "os": "ios", "appium_port": 7421, "adb_port": 2, "min_port": 7425, "max_port": 7430}, {"id": "b", "name": "B", "os": "ios", "appium_port": 7427, "adb_port": 2, "min_port": 7435, "max_port": 7440}]=Host ports [7427] of device 'B'
[{"id": "a", "name": "A", "os": "ios", "appium_port": 7421, "adb_port": 2, "min_port": 7425, "max_port": 7430}, {"id": "b", "name": "B", "os": "ios", "appium_port": 7421, "adb_port": 2, "min_port": 7435, "max_port": 7440}]=Host ports [7421] of device 'B'
[{"id": "a", "name": "A", "os": "ios", "appium_port": 7421, "adb_port": 2, "min_port": 7425, "max_port": 7430}, {"id": "b", "name": "B", "os": "ios", "appium_port": 7441, "adb_port": 2, "min_port": 7430, "max_port": 7440}]=Host ports [7430] of device 'B'
[{"id": "a", "name": "A", "os": "ios", "appium_port": 7426, "adb_port": 2, "min_port": 7425, "max_port": 7430}]=Host ports [7426] of device 'A'
[{"id": "a", "name": "A", "os": "ios", "appium_port": 7421, "adb_port": 7422, "min_port": 7425, "max_port": 7430}, {"id": "b", "name": "B", "os": "android", "appium_port": 7431, "adb_port": 7422, "min_port": 7432, "max_port": 7440}]=failed=0
[{"id": "a", "name": "A", "os": "android", "appium_port": 7421, "min_port": 7425, "max_port": 7430, "connect_port": 7426, "connection": "wireless"}]=failed=0
[{"id": "a", "name": "A", "os": "android", "appium_port": 7421, "min_port": 7425, "max_port": 7430, "connect_port": 7499, "connection": "wireless"}]=failed=0
[{"id": "a", "name": "A", "os": "ios", "appium_port": 7421, "min_port": 7425, "max_port": 7430, "connect_port": 7499}]=Invalid settings of device 'A'
[{"id": "a", "name": "A", "os": "android", "appium_port": 7421, "min_port": 7425, "max_port": 7430, "connect_port": 80, "connection": "wireless"}]=Invalid settings of device 'A'
[{"id": "a", "name": "A", "os": "android", "appium_port": 7421, "min_port": 7425, "max_port": 7430, "connect_port": 7421, "connection": "wireless"}]=Host ports [7421] of device 'A'
[{"id": "a", "name": "A", "os": "android", "appium_port": 7421, "min_port": 7425, "max_port": 7430, "connect_port": 7499, "connection": "wireless"}, {"id": "b", "name": "B", "os": "android", "appium_port": 7431, "min_port": 7495, "max_port": 7500, "connection": "wireless"}]=Host ports [7499] of device 'B'
[{"id": " 00008101-000A1D0E3C38001E ", "name": " iPhone 12 ", "location": "lab-2.rack_1", "os": "ios", "appium_port": 1, "min_port": 3, "max_port": 3}]=failed=0
[{"id": "emulator-5554", "name": "Emu", "os": "android", "appium_port": 1, "min_port": 3, "max_port": 6, "connection": "wireless"}]=failed=0
[{"id": "10.0.0.7:5555", "name": "A", "os": "android", "appium_port": 1, "min_port": 3, "max_port": 6, "connection": "wireless"}]=Invalid id '10.0.0.7:5555' of device 'A'
[{"id": "a", "name": "A|B", "os": "ios", "appium_port": 1, "min_port": 3, "max_port": 6}]=Invalid name 'A|B' of device 'A|B'
EOF
done

finish
