#!/bin/bash
# Tests of roles/common/files/devices.py: the ports of the devices taken from DEVICE_PORTS (README.md#port-pool).
source "$(dirname "$0")/lib.sh"
require_cmd python3
cd "$REPO" || exit 1
source "${REPO}/patch/utility.sh"

DEVICES=roles/common/files/devices.py
DEPLOYED="${WORK}/mcloud-devices.txt"

# the devices of the JSON of `devices.py ports` on stdin, one per line: <id> <appium_port> <min_port>-<max_port>
# [ adb=<adb_port>][ wda=<wda_port>/<mjpeg_port>], then the messages
cat > "${WORK}/ports.py" << 'EOF'
import json
import sys

result = json.load(sys.stdin)
for device in result["devices"]:
    line = "{} {} {}-{}".format(device["id"], device.get("appium_port"), device.get("min_port"), device.get("max_port"))
    if "adb_port" in device:
        line += " adb={}".format(device["adb_port"])
    if "wda_port" in device:
        line += " wda={}/{}".format(device["wda_port"], device.get("mjpeg_port"))
    print(line)
for message in result["messages"]:
    print(message)
EOF

# ports <os> <DEVICE_PORTS> <devices JSON>: the devices with their ports (ports.py)
ports() {
  python3 "$DEVICES" ports "$1" "$2" "$DEPLOYED" <<< "$3" | python3 "${WORK}/ports.py"
}

# validated <os> <DEVICE_PORTS> <devices JSON>: the validation of the devices with their ports
validated() {
  python3 "$DEVICES" ports "$1" "$2" "$DEPLOYED" <<< "$3" |
    python3 -c 'import json, sys; print(json.dumps(json.load(sys.stdin)["devices"]))' |
    python3 "$DEVICES" validate "$1"
}

section "without DEVICE_PORTS"
devices='[{"id": "a", "name": "A", "os": "android"}]'
check "the devices are kept as they are" '{"devices": [{"id": "a", "name": "A", "os": "android"}], "messages": []}' \
  "$(python3 "$DEVICES" ports linux "" "$DEPLOYED" <<< "$devices")"
check_contains "a device without its ports is invalid" "DEVICE_PORTS of config/settings.yml assigns the ports left out" \
  "$(python3 "$DEVICES" validate linux <<< "$devices")"

section "new devices"
devices='[{"id": "a", "name": "A", "os": "android"},
  {"id": "b", "name": "B", "os": "ios", "appium_port": 7400, "min_port": 7401, "max_port": 7405},
  {"id": "c", "name": "C", "os": "android", "connect_port": 7408},
  {"id": "d", "name": "D", "os": "ios", "appium_port": 9000, "min_port": 9001, "max_port": 9005}]'
check "the devices take the first free 6 ports, never the ports of the settings" "a 7409 7410-7414
b 7400 7401-7405
c 7415 7416-7420
d 9000 9001-9005
Device 'A' takes appium_port 7409, min_port-max_port 7410-7414 of DEVICE_PORTS.
Device 'C' takes appium_port 7415, min_port-max_port 7416-7420 of DEVICE_PORTS." "$(ports linux 7400-7499 "$devices")"
check "the devices with the ports of the pool are valid" "The settings of the 4 devices are valid." \
  "$(validated linux 7400-7499 "$devices")"
check "the spaces around the range" "a 7400 7401-7405" "$(ports linux ' 7400 - 7405 ' '[{"id": "a", "name": "A", "os": "android"}]' | head -n 1)"
check_contains "a device with some of its ports takes none" "are obligatory" \
  "$(validated linux 7400-7499 '[{"id": "a", "name": "A", "os": "android", "appium_port": 7400}]')"

section "the ports of the last deploy"
cat > "$DEPLOYED" << 'EOF'
# The devices of zebrunner-farm
id=a|os=android|name=A|location=|appium_port=7406|adb_port=|min_port=7407|max_port=7411|connection=usb|connect_port=
id=c|os=android|name=C|location=|appium_port=7300|adb_port=|min_port=7301|max_port=7305|connection=usb|connect_port=
id=e|os=android|name=E|location=|appium_port=7412|adb_port=|min_port=7413|max_port=7417|connection=usb|connect_port=7414
id=f|os=android|name=F|location=|appium_port=7418|adb_port=|min_port=7419|max_port=7423|connection=usb|connect_port=
EOF
devices='[{"id": "n", "name": "N", "os": "android"}, {"id": "a", "name": "A", "os": "android"},
  {"id": "c", "name": "C", "os": "android"}, {"id": "e", "name": "E", "os": "android", "connect_port": 7414},
  {"id": "f", "name": "F", "os": "android"}, {"id": "g", "name": "G", "os": "ios", "appium_port": 7418, "min_port": 7480, "max_port": 7485}]'
output="$(ports linux 7400-7499 "$devices")"
check "a device keeps its ports before the new ones, its connect_port of the settings in its range" "a 7406 7407-7411
e 7412 7413-7417" "$(grep -E '^(a|e) ' <<< "$output")"
check "a new device takes the first free ports" "n 7400 7401-7405" "$(grep '^n ' <<< "$output")"
check "the ports out of the pool change" "c 7419 7420-7424" "$(grep '^c ' <<< "$output")"
check "the ports taken by the settings of another device change" "f 7425 7426-7430" "$(grep '^f ' <<< "$output")"
check_contains "the change of the ports is shown with the restart" "The ports of device 'C' changed from appium_port 7300, min_port-max_port 7301-7305 to appium_port 7419, min_port-max_port 7420-7424: its running containers keep the earlier ones until zebrunner-farm restart C." "$output"
check_not_contains "the kept ports are not shown" "Device 'A'" "$output"
check "the devices are valid" "The settings of the 6 devices are valid." "$(validated linux 7400-7499 "$devices")"
reversed_devices="$(python3 -c 'import json, sys; print(json.dumps(list(reversed(json.load(sys.stdin)))))' <<< "$devices")"
check "the order of the devices changes no kept port" "$(grep -E '^(a|e|g) ' <<< "$output" | sort)" \
  "$(ports linux 7400-7499 "$reversed_devices" | grep -E '^(a|e|g) ' | sort)"
rm -f "$DEPLOYED"

section "the host ports of macOS"
devices='[{"id": "u", "name": "U", "os": "android"}, {"id": "w", "name": "W", "os": "android", "connection": "wireless"},
  {"id": "s", "name": "S", "os": "ios", "connection": "ios-sim"},
  {"id": "t", "name": "T", "os": "ios", "connection": "ios-sim", "mjpeg_port": 9100}]'
check "adb_port and wda_port take the last ports" "u 7400 7401-7405 adb=7499
w 7406 7407-7411
s 7412 7413-7417 wda=7497/7498
t 7418 7419-7423 wda=7496/9100" "$(ports macos 7400-7499 "$devices" | grep '^[a-z] ')"
check "the devices are valid" "The settings of the 4 devices are valid." "$(validated macos 7400-7499 "$devices")"
check "Linux: no adb_port, no wda_port" "u 7400 7401-7405" "$(ports linux 7400-7499 "$devices" | head -n 1)"
printf 'id=s|appium_port=7412|min_port=7413|max_port=7417|wda_port=7450|mjpeg_port=\n' > "$DEPLOYED"
check "a simulator keeps its wda_port, mjpeg_port is wda_port + 1" "s 7412 7413-7417 wda=7450/7451" \
  "$(ports macos 7400-7499 "$devices" | grep '^s ')"
rm -f "$DEPLOYED"

section "errors"
output="$(python3 "$DEVICES" ports linux 7400-7410 "$DEPLOYED" <<< "$devices")"
status=$?
check "a full pool fails" "1|DEVICE_PORTS 7400-7410 of config/settings.yml has no 6 free consecutive ports for device 'W': a larger range, or the ports in config/devices.yml (README.md#port-pool)." \
  "${status}|${output}"
for pool in 80-90 7400 7500-7400 7400-70000 abc; do
  check_contains "DEVICE_PORTS ${pool} fails" "DEVICE_PORTS '${pool}' of config/settings.yml is not a range of ports" \
    "$(python3 "$DEVICES" ports linux "$pool" "$DEPLOYED" <<< "[]")"
done

section "the file of doctor"
cat > "${WORK}/devices.yml" << 'EOF'
devices:
  - {id: a, name: A, os: android}
  - {id: b, name: B, os: ios, appium_port: 7400, min_port: 7401, max_port: 7405}
EOF
if yaml="$(yaml_python)"; then
  check "the ports of DEVICE_PORTS are assigned" "2" "$("$yaml" "$DEVICES" file linux "${WORK}/devices.yml" 7400-7499 "$DEPLOYED")"
  check_contains "without DEVICE_PORTS the device is invalid" "Invalid settings of device 'A'" \
    "$("$yaml" "$DEVICES" file linux "${WORK}/devices.yml" "" "$DEPLOYED")"
  check_contains "without the arguments of the pool too" "Invalid settings of device 'A'" \
    "$("$yaml" "$DEVICES" file linux "${WORK}/devices.yml")"
  check_contains "an invalid DEVICE_PORTS fails" "DEVICE_PORTS 'x' of config/settings.yml is not a range of ports" \
    "$("$yaml" "$DEVICES" file linux "${WORK}/devices.yml" x "$DEPLOYED")"
else
  skip_check "the file of doctor" "no python with PyYAML"
fi

finish
