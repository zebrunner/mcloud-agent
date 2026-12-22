#!/bin/bash
# Ansible roles: the checks of the settings of the devices of both roles: allow_reboot, unavailable_timeout, the names
# and the ranges of the ports (tests/ansible_devices_test.sh: the other ones).
source "$(dirname "$0")/lib.sh"
# shellcheck source=ansible_lib.sh
source "${REPO}/tests/ansible_lib.sh"

section "devices settings check"
for role in devices mac-devices; do
  while IFS='=' read -r devices expected; do
    output="$(playbook "$role" --tags validate --extra-vars "{\"devices\": ${devices}}")"
    check_contains "${role}: ${devices}" "$expected" "$output"
  done << 'EOF'
[{"id": "a", "name": "A", "os": "ios", "appium_port": 1, "min_port": 3, "max_port": 6, "allow_reboot": true}]=failed=0
[{"id": "a", "name": "A", "os": "ios", "appium_port": 1, "min_port": 3, "max_port": 6, "allow_reboot": false, "connection": "wireless", "address": "10.0.0.7"}]=failed=0
[{"id": "a", "name": "A", "os": "ios", "appium_port": 1, "min_port": 3, "max_port": 6, "allow_reboot": "yes"}]=Invalid allow_reboot of device 'A'
[{"id": "a", "name": "A", "os": "android", "appium_port": 1, "min_port": 3, "max_port": 6, "allow_reboot": true, "connection": "wireless"}]=failed=0
[{"id": "a", "name": "A", "os": "android", "appium_port": 1, "min_port": 3, "max_port": 6, "allow_reboot": true, "connection": "android-sim", "address": "emu:5555"}]=failed=0
[{"id": "a", "name": "A", "os": "android", "appium_port": 1, "min_port": 3, "max_port": 6, "allow_reboot": "true", "connection": "wireless"}]=Invalid allow_reboot of device 'A'
[{"id": "a", "name": "A", "os": "ios", "appium_port": 1, "min_port": 3, "max_port": 6, "allow_reboot": true, "connection": "proxy", "address": "10.0.0.7"}]=Invalid allow_reboot of device 'A'
[{"id": "a", "name": "A", "os": "ios", "appium_port": 1, "min_port": 3, "max_port": 6, "unavailable_timeout": 0}]=failed=0
[{"id": "a", "name": "A", "os": "ios", "appium_port": 1, "min_port": 3, "max_port": 6, "unavailable_timeout": 1800, "connection": "wireless", "address": "10.0.0.7"}]=failed=0
[{"id": "a", "name": "A", "os": "ios", "appium_port": 1, "min_port": 3, "max_port": 6, "unavailable_timeout": -1}]=Invalid unavailable_timeout of device 'A'
[{"id": "a", "name": "A", "os": "ios", "appium_port": 1, "min_port": 3, "max_port": 6, "unavailable_timeout": "600"}]=Invalid unavailable_timeout of device 'A'
[{"id": "a", "name": "A", "os": "ios", "appium_port": 1, "min_port": 3, "max_port": 6, "unavailable_timeout": true}]=Invalid unavailable_timeout of device 'A'
[{"id": "a", "name": "A", "os": "android", "appium_port": 1, "min_port": 3, "max_port": 6, "unavailable_timeout": 600, "connection": "wireless"}]=Invalid unavailable_timeout of device 'A'
[{"id": "a", "name": "A", "os": "ios", "appium_port": 1, "min_port": 3, "max_port": 6, "unavailable_timeout": 600, "connection": "proxy", "address": "10.0.0.7"}]=Invalid unavailable_timeout of device 'A'
[{"id": "a", "name": "-A", "os": "ios", "appium_port": 1, "min_port": 3, "max_port": 6}]=Invalid name '-A' of device '-A'
[{"id": "a/b", "name": "", "os": "ios", "appium_port": 1, "min_port": 3, "max_port": 6}]=Invalid id 'a/b', name '' of device ''
[{"id": "a", "name": "A", "location": "NYC, 2nd floor", "os": "ios", "appium_port": 1, "min_port": 3, "max_port": 6}]=Invalid location 'NYC, 2nd floor' of device 'A'
[{"id": "a", "name": "A", "os": "android", "appium_port": 1, "min_port": 3, "max_port": 5, "connection": "wireless"}]=The range min_port-max_port of device 'A' has 3 ports
[{"id": "a", "name": "A", "os": "android", "appium_port": 1, "min_port": 3, "max_port": 6, "connect_port": 1024, "connection": "wireless"}]=failed=0
[{"id": "a", "name": "A", "os": "android", "appium_port": 1, "min_port": 1024, "max_port": 1027, "connect_port": 1024, "connection": "wireless"}]=The range min_port-max_port of device 'A' has 4 ports
[{"id": "a", "name": "A", "os": "android", "appium_port": 1, "min_port": 1024, "max_port": 1028, "connect_port": 1024, "connection": "wireless"}]=failed=0
EOF
done

finish
