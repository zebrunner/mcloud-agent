#!/bin/bash
# Ansible roles: the rendered templates of both roles (the settings of zebrunner-farm, the units of systemd, the launch
# agents, the udev rules, the firewall of the simulators) and the checks of the settings of macOS of them.
source "$(dirname "$0")/lib.sh"
# shellcheck source=ansible_lib.sh
source "${REPO}/tests/ansible_lib.sh"

section "templates"
for role in devices mac-devices; do
  render_farm "$role" "${WORK}/farm" || exit 1
  farm="$(cat "${WORK}/farm")"
  check_contains "${role}: agent dir is rendered into the settings of zebrunner-farm" "ZEBRUNNER_MCLOUD_AGENT_DIR=${REPO}" "$farm"
  check_contains "${role}: relaxed security is off by default" "APPIUM_RELAXED_SECURITY=false" "$farm"
  check_contains "${role}: adb shell is on by default" "APPIUM_ADB_SHELL=true" "$farm"
  check_contains "${role}: chromedriver autodownload is on by default" "APPIUM_CHROMEDRIVER_AUTODOWNLOAD=true" "$farm"
  check_contains "${role}: the cleanup is the default of the image by default" "STF_PROVIDER_CLEANUP=''" "$farm"
  check_contains "${role}: no keep list of the host by default" "CLEANUP_KEEP_PACKAGES=''" "$farm"
  check_contains "${role}: no forward networks by default" "STF_FORWARD_ALLOW=''" "$farm"
  check_contains "${role}: app size check default" "APPIUM_APP_SIZE_DISABLE=false" "$farm"
  check_contains "${role}: the WebDriverAgent log is not shared by default" "SHARE_WDA_LOG=false" "$farm"
  render_farm "$role" "${WORK}/farm" --extra-vars '{"APPIUM_RELAXED_SECURITY": true, "APPIUM_APP_SIZE_DISABLE": true, "SHARE_WDA_LOG": true}' || exit 1
  farm="$(cat "${WORK}/farm")"
  check_contains "${role}: relaxed security true is lower case" "APPIUM_RELAXED_SECURITY=true" "$farm"
  check_contains "${role}: app size check true is lower case" "APPIUM_APP_SIZE_DISABLE=true" "$farm"
  check_contains "${role}: SHARE_WDA_LOG true is lower case" "SHARE_WDA_LOG=true" "$farm"
  extra='{"STF_PROVIDER_CLEANUP": false, "CLEANUP_KEEP_PACKAGES": "com.example.app,com.example.tools.*", "STF_FORWARD_ALLOW": "10.1.2.0/24"}'
  render_farm "$role" "${WORK}/farm" --extra-vars "$extra" || exit 1
  farm="$(cat "${WORK}/farm")"
  check_contains "${role}: the cleanup false is lower case" "STF_PROVIDER_CLEANUP=false" "$farm"
  check_contains "${role}: the keep list of the host" "CLEANUP_KEEP_PACKAGES='com.example.app,com.example.tools.*'" "$farm"
  check_contains "${role}: the forward networks of the host" "STF_FORWARD_ALLOW=10.1.2.0/24" "$farm"
  render_farm "$role" "${WORK}/farm" || exit 1
  farm="$(cat "${WORK}/farm")"
  check_contains "${role}: the tunnel is off by default" "WG_ENABLED=false" "$farm"
  check_contains "${role}: no address of the tunnel by default" "WG_ADDRESS=''" "$farm"
  render_farm "$role" "${WORK}/farm" --extra-vars "$wireguard" || exit 1
  farm="$(cat "${WORK}/farm")"
  check_contains "${role}: the tunnel on" "WG_ENABLED=true" "$farm"
  check_contains "${role}: the address of the tunnel" "WG_ADDRESS=10.234.0.2" "$farm"
  check_not_contains "${role}: zebrunner-farm needs no key of the tunnel" "WG_PRIVATE_KEY" "$farm"
done

render "${REPO}/roles/common/templates/mcloud-wireguard.conf" "${WORK}/mcloud-node.conf" --extra-vars "$wireguard" || exit 1
check "the config of the tunnel" "[Interface]
PrivateKey = $(printf '%042d' 0 | tr 0 P)A=
Address = 10.234.0.2/32
[Peer]
PublicKey = $(printf '%042d' 0 | tr 0 S)A=
Endpoint = mcloud.example.com:51820
AllowedIPs = 10.234.0.1/32
PersistentKeepalive = 25" "$(grep -v -e '^#' -e '^$' "${WORK}/mcloud-node.conf")"
render "${REPO}/roles/common/templates/ZebrunnerWireguard.plist" "${WORK}/ZebrunnerWireguard.plist" \
  --extra-vars "common_wg_bin=/opt/homebrew/bin" || exit 1
check_contains "the launch daemon of the tunnel runs wg-quick up of the config" "<string>/opt/homebrew/bin/wg-quick</string>
        <string>up</string>
        <string>/etc/wireguard/mcloud-node.conf</string>" "$(cat "${WORK}/ZebrunnerWireguard.plist")"
if command -v plutil > /dev/null 2>&1; then
  check "ZebrunnerWireguard: valid plist" "${WORK}/ZebrunnerWireguard.plist: OK" "$(plutil -lint "${WORK}/ZebrunnerWireguard.plist")"
fi
render "${REPO}/roles/devices/templates/mcloud-device-restart@.service" "${WORK}/restart.service" || exit 1
check "the tunnel off: the unit of a device after docker" "After=docker.service" "$(grep '^After=' "${WORK}/restart.service")"
render "${REPO}/roles/devices/templates/mcloud-device-restart@.service" "${WORK}/restart.service" --extra-vars "$wireguard" || exit 1
check "the tunnel on: the unit of a device after the tunnel" "After=docker.service wg-quick@mcloud-node.service" \
  "$(grep '^After=' "${WORK}/restart.service")"
render "${REPO}/roles/common/templates/mcloud-wireguard-up.service" "${WORK}/wireguard-up.service" || exit 1
check "the unit of the devices once the tunnel is up: zebrunner-farm after docker and the tunnel" \
  "After=docker.service wg-quick@mcloud-node.service
ExecStart=/usr/local/bin/zebrunner-farm __tunnel-up" "$(grep -E '^(After|ExecStart)=' "${WORK}/wireguard-up.service")"
# dropin <name of the task>: the content of a drop-in of systemd of roles/common/tasks/wireguard.yml, its lines of settings
dropin() {
  python3 -c 'import sys, yaml
for block in yaml.safe_load(open(sys.argv[1])):
    for task in block.get("block", []):
        if task["name"] == sys.argv[2]:
            print("\n".join(l for l in task["ansible.builtin.copy"]["content"].splitlines() if l and not l.startswith("#")))' \
    "${REPO}/roles/common/tasks/wireguard.yml" "$1"
}
check "Linux: docker starts after the tunnel at the boot" "[Unit]
Wants=wg-quick@mcloud-node.service
After=wg-quick@mcloud-node.service" "$(dropin "Start docker after the tunnel to MCloud at the boot")"
check "Linux: a try of wg-quick ends, then the devices that failed without the tunnel" "[Service]
Restart=on-failure
RestartSec=10
TimeoutStartSec=90
ExecStartPost=-/usr/bin/systemctl --no-block start mcloud-wireguard-up.service" "$(dropin "Copy the settings of wg-quick@mcloud-node")"

# the optional settings removed from config/settings.yml: the values by default of the roles, no undefined variable
grep -v -E '^(STF_DOCKER_NETWORK|STF_API_URL|S3_[A-Z_]+|WDA_FILE|WDA_BUNDLEID|WDA_SIMULATOR_FILE|REMOTE_CONNECT_HOST):' \
  "${REPO}/config/settings.yml.original" > "${WORK}/required.yml"
for role in devices mac-devices; do
  if output="$(render "${REPO}/roles/common/templates/zebrunner-farm.env" "${WORK}/farm" --extra-vars common_farm_os=linux \
    --extra-vars "@${REPO}/roles/common/defaults/main.yml" --extra-vars "@${REPO}/roles/${role}/defaults/main.yml" \
    --extra-vars "@${REPO}/versions.yml" --extra-vars "@${WORK}/required.yml")"; then
    farm="$(cat "${WORK}/farm")"
    pass "${role}: the settings of zebrunner-farm without the optional settings"
    check_contains "${role}: the docker network by default" "STF_DOCKER_NETWORK=infra" "$farm"
    check_contains "${role}: zebrunner-farm sources the scripts of the deploy owned by root" \
      "ZEBRUNNER_FARM_LIB=/usr/local/lib/zebrunner-farm" "$farm"
    check "${role}: the simulators run as the user of the simulators" \
      "HOST_SSH_USER=$([[ "$role" == mac-devices ]] && echo mcloud-sim || echo "$USER")" "$(grep '^HOST_SSH_USER=' "${WORK}/farm")"
    check_contains "${role}: a network per device by default" "DEVICE_NETWORK_ISOLATION=true" "$farm"
    check_contains "${role}: the peer filter of the connectors by default" "CONNECTOR_PEER_FILTER=true" "$farm"
    check_contains "${role}: the subnets of the networks of the devices" "DEVICE_NETWORK_SUBNETS=10.233.0.0/16" "$farm"
    check "${role}: no certificate of MCloud by default" "MCLOUD_CA_PEM=''" "$(grep '^MCLOUD_CA_PEM=' "${WORK}/farm")"
    check "${role}: STF verifies the certificate by default" "STF_TLS_INSECURE=false" "$(grep '^STF_TLS_INSECURE=' "${WORK}/farm")"
    check "${role}: the pin of the TLS key is on by default" "STF_TLS_PIN=true" "$(grep '^STF_TLS_PIN=' "${WORK}/farm")"
    check "${role}: no pin for the containers without the decision of the deploy" "STF_TLS_PINNED=false" \
      "$(grep '^STF_TLS_PINNED=' "${WORK}/farm")"
    check "${role}: doctor and mdm use the pin without the decision of the deploy" "MCLOUD_TLS_PUBLIC=false" \
      "$(grep '^MCLOUD_TLS_PUBLIC=' "${WORK}/farm")"
    for name in STF_API_URL S3_BUCKET S3_TENANT S3_ENDPOINT S3_ACCESS_KEY_ID S3_SECRET S3_REGION WDA_FILE WDA_BUNDLEID; do
      check "${role}: ${name} is empty by default" "${name}=''" "$(grep "^${name}=" "${WORK}/farm")"
    done
  else
    fail "${role}: the settings of zebrunner-farm without the optional settings" "the template failed" "$output"
  fi
done
check "the example settings leave STF_DOCKER_NETWORK to the value by default" "" \
  "$(grep '^STF_DOCKER_NETWORK:' "${REPO}/config/settings.yml.original")"

cat > "${WORK}/devices.yml" << 'EOF'
devices:
  - {id: " R28M-1384YQY ", os: android, name: " Galaxy S10 ", appium_port: 1, adb_port: 2, min_port: 3, max_port: 4}
  - {id: 12345, os: android, name: Numeric, appium_port: 5, adb_port: 6, proxy_port: 7, server_proxy_port: 8, min_port: 9, max_port: 10, connection: Wireless, connect_port: 7999}
  - {id: abc, os: ios, name: Phone, appium_port: 11, adb_port: 12, min_port: 13, max_port: 14, wda_file: /wda.ipa, wda_bundleid: my.wda, wda_port: 8101, allow_reboot: true}
  - {id: tv, os: ios, name: TV, appium_port: 15, adb_port: 16, min_port: 17, max_port: 18, connection: proxy, address: 10.0.0.6}
  - {id: sim, os: ios, name: Sim, appium_port: 19, adb_port: 20, min_port: 21, max_port: 22, connection: iOS-Sim, wda_port: 8110, mjpeg_port: 8111}
  - {id: phone, os: ios, name: WiFi, appium_port: 23, adb_port: 24, min_port: 25, max_port: 26, connection: wireless, address: 10.0.0.7, allow_reboot: false, unavailable_timeout: 0}
EOF
render "${REPO}/roles/common/templates/mcloud-devices.txt" "${WORK}/devices.txt" --extra-vars "@${WORK}/devices.yml" || exit 1
check "devices list: the fields key=value of every device" "id=R28M-1384YQY|os=android|name=Galaxy_S10|location=|appium_port=1|adb_port=2|min_port=3|max_port=4|connection=usb|wda_file=|wda_bundleid=|address=|wda_port=|mjpeg_port=|connect_port=
id=12345|os=android|name=Numeric|location=|appium_port=5|adb_port=6|min_port=9|max_port=10|connection=wireless|wda_file=|wda_bundleid=|address=|wda_port=|mjpeg_port=|connect_port=7999
id=abc|os=ios|name=Phone|location=|appium_port=11|adb_port=12|min_port=13|max_port=14|connection=usb|wda_file=/wda.ipa|wda_bundleid=my.wda|address=|wda_port=8101|mjpeg_port=|connect_port=|allow_reboot=true
id=tv|os=ios|name=TV|location=|appium_port=15|adb_port=16|min_port=17|max_port=18|connection=proxy|wda_file=|wda_bundleid=|address=10.0.0.6|wda_port=|mjpeg_port=|connect_port=
id=sim|os=ios|name=Sim|location=|appium_port=19|adb_port=20|min_port=21|max_port=22|connection=ios-sim|wda_file=|wda_bundleid=|address=|wda_port=8110|mjpeg_port=8111|connect_port=
id=phone|os=ios|name=WiFi|location=|appium_port=23|adb_port=24|min_port=25|max_port=26|connection=wireless|wda_file=|wda_bundleid=|address=10.0.0.7|wda_port=|mjpeg_port=|connect_port=|allow_reboot=false|unavailable_timeout=0" "$(grep -v '^#' "${WORK}/devices.txt")"
check "devices list: the comment of its format" "# One device per line, its fields key=value separated by '|' in any order; an empty value is the value by default." \
  "$(grep '^# One device' "${WORK}/devices.txt")"
render "${REPO}/roles/devices/templates/90_mcloud.rules" "${WORK}/rules" --extra-vars "@${REPO}/roles/devices/defaults/main.yml" \
  --extra-vars "@${WORK}/devices.yml" || exit 1
cat > "${WORK}/expected_rules" << 'EOF'
SUBSYSTEM=="usb", ENV{ID_SERIAL_SHORT}=="R28M1384YQY", MODE="0660", GROUP="plugdev", SYMLINK+="device-Galaxy_S10-R28M-1384YQY"
ACTION=="remove", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ENV{ID_SERIAL_SHORT}=="R28M1384YQY", RUN+="/usr/bin/systemctl --no-block start mcloud-device-down@R28M-1384YQY.service"
ACTION=="add", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ENV{ID_SERIAL_SHORT}=="R28M1384YQY", RUN+="/usr/bin/systemctl --no-block start mcloud-device-restart@R28M-1384YQY.service"
EOF
check "udev rules" "$(cat "${WORK}/expected_rules")" "$(head -3 "${WORK}/rules")"
render "${REPO}/roles/devices/templates/90_mcloud.rules" "${WORK}/rules-group" --extra-vars "@${WORK}/devices.yml" \
  --extra-vars "USB_DEVICE_GROUP=adbusers" || exit 1
check_contains "udev rules: the group of the USB devices" 'MODE="0660", GROUP="adbusers"' "$(cat "${WORK}/rules-group")"
check_not_contains "udev rules: no USB device is writable by every user" '0666' "$(cat "${WORK}/rules")"
check "udev rules of the usb devices only" "R28M1384YQY abc" \
  "$(grep -o 'SUBSYSTEM=="usb", ENV{ID_SERIAL_SHORT}=="[^"]*' "${WORK}/rules" | sed 's/.*"//' | paste -s -d ' ' -)"
check_not_contains "udev runs no zebrunner-farm itself" "zebrunner-farm" "$(cat "${WORK}/rules")"
for unit in restart down; do
  render "${REPO}/roles/devices/templates/mcloud-device-${unit}@.service" "${WORK}/${unit}.service" || exit 1
  service="$(cat "${WORK}/${unit}.service")"
  check_contains "the ${unit} unit runs zebrunner-farm ${unit} for the device" "ExecStart=/usr/local/bin/zebrunner-farm ${unit} %i" "$service"
  check_contains "the ${unit} unit is a oneshot job" "Type=oneshot" "$service"
done
check_contains "a disconnection cancels an unfinished restart" "Conflicts=mcloud-device-down@%i.service" \
  "$(cat "${WORK}/restart.service")"
check_contains "a connection cancels an unfinished down" "Conflicts=mcloud-device-restart@%i.service" \
  "$(cat "${WORK}/down.service")"
check_contains "the restart unit is the one of a connection: the containers created for it already are kept" \
  "Environment=MCLOUD_DEVICE_EVENT=connect" "$(cat "${WORK}/restart.service")"
check_not_contains "the down unit is not one of a connection" "MCLOUD_DEVICE_EVENT" "$(cat "${WORK}/down.service")"
# the listener of macOS runs zebrunner-farm restart and down of its USB iOS devices as the units of Linux
check "the macOS listener waits for an action as long as the restart unit of Linux" \
  "$(($(sed -n 's/^TimeoutStartSec=\([0-9]*\)min$/\1/p' "${WORK}/restart.service") * 60))" \
  "$(sed -n 's/^ACTION_TIMEOUT_SECONDS=//p' "${REPO}/roles/mac-devices/templates/zebrunner-device-listener")"
render "${REPO}/roles/devices/templates/mcloud-devices-watchdog.service" "${WORK}/watchdog.service" || exit 1
check "the devices watchdog: a oneshot zebrunner-farm after docker" "After=docker.service
Type=oneshot
ExecStart=/usr/local/bin/zebrunner-farm __devices-watchdog" "$(grep -E '^(After|Type|ExecStart)=' "${WORK}/watchdog.service")"
render "${REPO}/roles/devices/templates/mcloud-devices-watchdog.service" "${WORK}/watchdog.service" --extra-vars "$wireguard" || exit 1
check "the tunnel on: the devices watchdog after the tunnel" "After=docker.service wg-quick@mcloud-node.service" \
  "$(grep '^After=' "${WORK}/watchdog.service")"
render "${REPO}/roles/devices/templates/mcloud-devices-watchdog.timer" "${WORK}/watchdog.timer" \
  --extra-vars "@${REPO}/roles/common/defaults/main.yml" || exit 1
check "the timer of the devices watchdog: every DEVICES_WATCHDOG_INTERVAL after its last run, enabled for the boot" "OnBootSec=300s
OnUnitInactiveSec=300s
WantedBy=timers.target" "$(grep -E '^(OnBootSec|OnUnitInactiveSec|WantedBy)=' "${WORK}/watchdog.timer")"
render "${REPO}/roles/devices/templates/mcloud-devices-watchdog.timer" "${WORK}/watchdog-earlier.timer" \
  --extra-vars "@${REPO}/roles/common/defaults/main.yml" --extra-vars "WIRELESS_WATCHDOG_INTERVAL=600" || exit 1
check "the timer of the devices watchdog: WIRELESS_WATCHDOG_INTERVAL of an earlier version without DEVICES_WATCHDOG_INTERVAL" \
  "OnBootSec=600s" "$(grep -E '^OnBootSec=' "${WORK}/watchdog-earlier.timer")"
render "${REPO}/roles/devices/templates/mcloud-pair-watchdog.service" "${WORK}/pair-watchdog.service" || exit 1
check "the pair watchdog: a oneshot zebrunner-farm after docker" "After=docker.service
Type=oneshot
ExecStart=/usr/local/bin/zebrunner-farm __pair-watchdog" "$(grep -E '^(After|Type|ExecStart)=' "${WORK}/pair-watchdog.service")"
render "${REPO}/roles/devices/templates/mcloud-pair-watchdog.timer" "${WORK}/pair-watchdog.timer" \
  --extra-vars "@${REPO}/roles/common/defaults/main.yml" || exit 1
check "the timer of the pair watchdog: every PAIR_WATCHDOG_INTERVAL after its last run, enabled for the boot" "OnBootSec=300s
OnUnitInactiveSec=300s
WantedBy=timers.target" "$(grep -E '^(OnBootSec|OnUnitInactiveSec|WantedBy)=' "${WORK}/pair-watchdog.timer")"
if command -v systemd-analyze > /dev/null 2>&1; then
  # verify needs an executable ExecStart: zebrunner-farm is not installed on the test host, a stub replaces it
  stub zebrunner-farm "exit 0"
  for unit in restart down; do
    sed "s|/usr/local/bin/zebrunner-farm|${WORK}/bin/zebrunner-farm|" "${WORK}/${unit}.service" \
      > "${WORK}/mcloud-device-${unit}@.service"
  done
  sed "s|/usr/local/bin/zebrunner-farm|${WORK}/bin/zebrunner-farm|" "${WORK}/wireguard-up.service" \
    > "${WORK}/mcloud-wireguard-up.service"
  sed "s|/usr/local/bin/zebrunner-farm|${WORK}/bin/zebrunner-farm|" "${WORK}/watchdog.service" \
    > "${WORK}/mcloud-devices-watchdog.service"
  cp "${WORK}/watchdog.timer" "${WORK}/mcloud-devices-watchdog.timer"
  sed "s|/usr/local/bin/zebrunner-farm|${WORK}/bin/zebrunner-farm|" "${WORK}/pair-watchdog.service" \
    > "${WORK}/mcloud-pair-watchdog.service"
  cp "${WORK}/pair-watchdog.timer" "${WORK}/mcloud-pair-watchdog.timer"
  sed "s|/usr/local/bin/zebrunner-farm|${WORK}/bin/zebrunner-farm|" "${REPO}/roles/common/files/mcloud-farm.service" \
    > "${WORK}/mcloud-farm.service"
  run_check "the units are valid (systemd-analyze verify)" systemd-analyze verify "${WORK}/mcloud-device-restart@.service" \
    "${WORK}/mcloud-device-down@.service" "${WORK}/mcloud-wireguard-up.service" "${WORK}/mcloud-devices-watchdog.service" \
    "${WORK}/mcloud-devices-watchdog.timer" "${WORK}/mcloud-pair-watchdog.service" "${WORK}/mcloud-pair-watchdog.timer" \
    "${WORK}/mcloud-farm.service"
else
  skip_check "the units are valid (systemd-analyze verify)" "no systemd-analyze"
fi
check "the autostart: a oneshot zebrunner-farm start after docker and the tunnel, enabled for the boot" \
  "After=docker.service network-online.target wg-quick@mcloud-node.service
Type=oneshot
ExecStart=/usr/local/bin/zebrunner-farm start --quiet
WantedBy=multi-user.target" "$(grep -E '^(After|Type|ExecStart|WantedBy)=' "${REPO}/roles/common/files/mcloud-farm.service")"
# the metrics of the devices (README.md#metrics): the token of a file of root, a user of its own, limits
metrics_vars=(--extra-vars "@${REPO}/roles/common/defaults/main.yml" --extra-vars "METRICS_ADDRESS=192.0.2.21 METRICS_PORT=9466"
  --extra-vars "METRICS_TOKEN=0123456789abcdef0123456789abcdef-token")
render "${REPO}/roles/common/templates/mcloud-metrics.service" "${WORK}/metrics.service" "${metrics_vars[@]}" || exit 1
check "the metrics: the exporter of the farm lib on the address and the port, the token of a file of root, a user of its own" \
  "ExecStart=/usr/bin/python3 /usr/local/lib/zebrunner-farm/metrics.py --address 192.0.2.21 --port 9466 --devices /usr/local/bin/mcloud-devices.txt
EnvironmentFile=/usr/local/etc/zebrunner-farm/metrics.env
DynamicUser=yes
SupplementaryGroups=docker systemd-journal
Restart=on-failure
WantedBy=multi-user.target" \
  "$(grep -E '^(ExecStart|EnvironmentFile|DynamicUser|SupplementaryGroups|Restart|WantedBy)=' "${WORK}/metrics.service")"
check_not_contains "the unit has no token" "0123456789abcdef0123456789abcdef-token" "$(cat "${WORK}/metrics.service")"
check "the metrics are limited" "MemoryMax=128M CPUQuota=20%" "$(grep -E '^(MemoryMax|CPUQuota)=' "${WORK}/metrics.service" | paste -sd ' ' -)"
if command -v systemd-analyze > /dev/null 2>&1; then
  cp "${WORK}/metrics.service" "${WORK}/mcloud-metrics.service"
  run_check "the unit of the metrics is valid (systemd-analyze verify)" systemd-analyze verify "${WORK}/mcloud-metrics.service"
else
  skip_check "the unit of the metrics is valid (systemd-analyze verify)" "no systemd-analyze"
fi
render "${REPO}/roles/common/templates/ZebrunnerMetrics.plist" "${WORK}/ZebrunnerMetrics.plist" "${metrics_vars[@]}" || exit 1
check "the launch agent of the metrics: the exporter with the token, started again when it fails" \
  "/usr/bin/python3 /usr/local/lib/zebrunner-farm/metrics.py --address 192.0.2.21 --port 9466 --devices /usr/local/bin/mcloud-devices.txt|0123456789abcdef0123456789abcdef-token|False|${REPO}/logs/metrics.log" \
  "$(python3 -c 'import plistlib, sys
p = plistlib.load(open(sys.argv[1], "rb"))
print(" ".join(p["ProgramArguments"]) + "|" + p["EnvironmentVariables"]["METRICS_TOKEN"] + "|" + str(p["KeepAlive"]["SuccessfulExit"]) + "|" + p["StandardErrorPath"])' "${WORK}/ZebrunnerMetrics.plist" 2>&1)"
if command -v plutil > /dev/null 2>&1; then
  check "ZebrunnerMetrics: valid plist" "${WORK}/ZebrunnerMetrics.plist: OK" "$(plutil -lint "${WORK}/ZebrunnerMetrics.plist")"
fi

render "${REPO}/roles/common/templates/ZebrunnerFarmStart.plist" "${WORK}/ZebrunnerFarmStart.plist" || exit 1
check "the launch agent of the autostart is valid XML" "ok" \
  "$(python3 -c 'import plistlib, sys; plistlib.load(open(sys.argv[1], "rb")); print("ok")' "${WORK}/ZebrunnerFarmStart.plist" 2>&1)"
check_contains "the launch agent of the autostart logs into the agent folder" "<string>${REPO}/logs/autostart.log</string>" \
  "$(cat "${WORK}/ZebrunnerFarmStart.plist")"

render "${REPO}/roles/mac-devices/templates/zebrunner-mcloud.newsyslog.conf" "${WORK}/newsyslog.conf" || exit 1
check "log rotation of the listener and the watchdog logs: owner, mode, 7 archives of 10 MB, bzip2, no signal" \
  "${REPO}/logs/listener.log|${USER}:staff|644|7|10240|*|JN
${REPO}/logs/devices-watchdog.log|${USER}:staff|644|7|10240|*|JN
${REPO}/logs/pair-watchdog.log|${USER}:staff|644|7|10240|*|JN" \
  "$(grep -v '^#' "${WORK}/newsyslog.conf" | awk '{print $1 "|" $2 "|" $3 "|" $4 "|" $5 "|" $6 "|" $7}')"
# newsyslog needs root even for a dry run: passwordless sudo is available on CI macOS runners
if [[ "$(uname)" == "Darwin" ]] && sudo -n true 2> /dev/null; then
  mkdir -p "${WORK}/agent/logs"
  echo "line" > "${WORK}/agent/logs/listener.log"
  ansible localhost --connection local --module-name template --extra-vars "agent_dir=${WORK}/agent" \
    --args "src=${REPO}/roles/mac-devices/templates/zebrunner-mcloud.newsyslog.conf dest=${WORK}/agent/newsyslog.conf" > /dev/null 2>&1
  output="$(sudo -n /usr/sbin/newsyslog -nvF -f "${WORK}/agent/newsyslog.conf" 2>&1)"
  check "newsyslog accepts the rotation settings" "0" "$?"
  check_contains "newsyslog would rotate the listener log" "${WORK}/agent/logs/listener.log" "$output"
else
  skip_check "newsyslog dry run" "needs macOS and passwordless sudo"
fi

for plist in ZebrunnerDevicesListener ZebrunnerUsbmuxd ZebrunnerAdb ZebrunnerDevicesWatchdog ZebrunnerPairWatchdog; do
  render "${REPO}/roles/mac-devices/templates/${plist}.plist" "${WORK}/${plist}.plist" \
    --extra-vars "@${REPO}/roles/mac-devices/defaults/main.yml" --extra-vars "@${REPO}/roles/common/defaults/main.yml" \
    --extra-vars "mac_devices_adb_path=/opt/homebrew/bin/adb" || exit 1
  check_contains "${plist}: runs in the agent dir" "<string>${REPO}</string>" "$(cat "${WORK}/${plist}.plist")"
  check_contains "${plist}: logs into the agent dir" "<string>${REPO}/logs/" "$(cat "${WORK}/${plist}.plist")"
  if command -v plutil > /dev/null 2>&1; then
    check "${plist}: valid plist" "${WORK}/${plist}.plist: OK" "$(plutil -lint "${WORK}/${plist}.plist")"
  fi
done
check_contains "the devices watchdog runs zebrunner-farm every DEVICES_WATCHDOG_INTERVAL seconds" "<string>/usr/local/bin/zebrunner-farm</string>
        <string>__devices-watchdog</string>
      </array>

    <key>StartInterval</key>
      <integer>300</integer>" "$(cat "${WORK}/ZebrunnerDevicesWatchdog.plist")"
check_contains "the devices watchdog logs into logs/devices-watchdog.log" "<string>${REPO}/logs/devices-watchdog.log</string>" \
  "$(cat "${WORK}/ZebrunnerDevicesWatchdog.plist")"
check_contains "the pair watchdog runs zebrunner-farm every PAIR_WATCHDOG_INTERVAL seconds into its log" "<string>/usr/local/bin/zebrunner-farm</string>
        <string>__pair-watchdog</string>
      </array>

    <key>StartInterval</key>
      <integer>300</integer>" "$(cat "${WORK}/ZebrunnerPairWatchdog.plist")"
check_contains "the pair watchdog logs into logs/pair-watchdog.log" "<string>${REPO}/logs/pair-watchdog.log</string>" \
  "$(cat "${WORK}/ZebrunnerPairWatchdog.plist")"
# the launch agents listen on the ports of the addresses the containers reach them with
check_contains "socat of usbmuxd listens on the port of USBMUXD_SOCKET_ADDRESS" "<string>TCP-LISTEN:2222,reuseaddr,fork,bind=127.0.0.1</string>" \
  "$(cat "${WORK}/ZebrunnerUsbmuxd.plist")"
check_contains "the adb server listens on the port of ADB_SERVER_SOCKET_ADDRESS" "<string>-P</string>
        <string>5037</string>" "$(cat "${WORK}/ZebrunnerAdb.plist")"
render "${REPO}/roles/mac-devices/templates/ZebrunnerUsbmuxd.plist" "${WORK}/usbmuxd.plist" \
  --extra-vars "USBMUXD_SOCKET_ADDRESS=host.docker.internal:2345" || exit 1
check_contains "socat of usbmuxd listens on another port of USBMUXD_SOCKET_ADDRESS" "<string>TCP-LISTEN:2345," "$(cat "${WORK}/usbmuxd.plist")"
render "${REPO}/roles/mac-devices/templates/ZebrunnerAdb.plist" "${WORK}/adb.plist" \
  --extra-vars "ADB_SERVER_SOCKET_ADDRESS=host.docker.internal:5038 mac_devices_adb_path=adb" || exit 1
check_contains "the adb server listens on another port of ADB_SERVER_SOCKET_ADDRESS" "<string>5038</string>" "$(cat "${WORK}/adb.plist")"
for address in USBMUXD_SOCKET_ADDRESS=host.docker.internal ADB_SERVER_SOCKET_ADDRESS=host.docker.internal:70000 USBMUXD_SOCKET_ADDRESS=:2222; do
  check_contains "mac-devices: an invalid ${address} fails" "USBMUXD_SOCKET_ADDRESS and ADB_SERVER_SOCKET_ADDRESS are <host>:<port>" \
    "$(playbook mac-devices --tags validate --extra-vars "$address")"
done
# the user of the iOS simulators (README.md#ios-simulators)
sim='{"id": "B1B07E76-0000-0000-0000-000000000001", "name": "Sim", "os": "ios", "appium_port": 1, "adb_port": 2, "min_port": 3, "max_port": 4, "connection": "ios-sim", "wda_port": 8110}'
check_contains "mac-devices: the user of the simulators passes" "failed=0" \
  "$(playbook mac-devices --tags validate --extra-vars "{\"devices\": [${sim}]}")"
for extra in '"SIMULATOR_USER": "root"' '"SIMULATOR_USER": "Sim User"' '"SIMULATOR_SSH_FROM": "127.0.0.1\" x"' '"SIMULATOR_SSH_FROM": ""'; do
  # the JSON is made outside of the command substitution: bash brace-expands it there
  json="{\"devices\": [${sim}], ${extra}}"
  check_contains "mac-devices: an invalid ${extra} fails" "SIMULATOR_USER must be the name of a macOS user other than root" \
    "$(playbook mac-devices --tags validate --extra-vars "$json")"
done
tasks="$(playbook mac-devices --list-tasks --tags simulators)"
for task in "Create the user of the simulators" "Authorize the ssh key of the simulators for the user of the simulators" \
  "Deny the user of the simulators the home and the agent folder of the user of the deploy" \
  "Remove the ssh key of the simulators from the user of the deploy" "Copy the forced command of the ssh key of the simulators" \
  "Report the simulators of the devices that the user of the simulators does not have" \
  "Copy the rules of the firewall of the simulators" "Copy the launch daemon of the firewall of the simulators" \
  "Turn on the firewall of the simulators" "Remove the rules, the ACL, the launch daemon and the files of the firewall of the simulators"; do
  check_contains "mac-devices: the simulators: ${task}" "$task" "$tasks"
done
key_options="$(sed -n 's/^ *restrict,from=/restrict,from=/p' "${REPO}/roles/mac-devices/tasks/usbmuxd.yml")"
check "mac-devices: the key of the simulators: no forwarding, the loopback, the forced command" \
  'restrict,from="{{ SIMULATOR_SSH_FROM }}",command="/usr/local/bin/zebrunner-simulator-ssh"' "$key_options"
forced="${REPO}/roles/mac-devices/files/zebrunner-simulator-ssh"
env -u SSH_ORIGINAL_COMMAND bash "$forced" > /dev/null 2>&1
check "the forced command refuses an interactive shell" "1" "$?"
check "the forced command runs the command with a fixed PATH and private files" "/usr/bin:/bin:/usr/sbin:/sbin 0077" \
  "$(SSH_ORIGINAL_COMMAND='echo "$PATH $(umask)"' PATH="/opt/evil:${PATH}" bash "$forced" 2>&1)"
check "the forced command reads no login file of the user" "" \
  "$(HOME="$WORK" BASH_ENV="${WORK}/evil" SSH_ORIGINAL_COMMAND='echo "${BASH_ENV:-}"' bash "$forced" 2>&1)"
check_contains "mac-devices: the addresses of the settings pass" "failed=0" \
  "$(playbook mac-devices --tags validate --extra-vars "USBMUXD_SOCKET_ADDRESS=10.0.0.5:2345 ADB_SERVER_SOCKET_ADDRESS=host.docker.internal:5038")"

# the firewall of the iOS simulators (README.md#ios-simulators): the rules of the pf anchor zebrunner.simulators refuse
# the connections of the user of the simulators to the ports of the farm on this host
fw_devices='{"devices": [
  {"id": "ios1", "os": "ios", "name": "iPhone", "appium_port": 7431, "min_port": 7435, "max_port": 7440},
  {"id": "and1", "os": "android", "name": "Pixel", "appium_port": 7441, "adb_port": 7442, "min_port": 7445, "max_port": 7450, "connect_port": 7460},
  {"id": "emu1", "os": "android", "name": "Emu", "appium_port": 7451, "min_port": 7452, "max_port": 7456, "connection": "android-sim", "address": "host.docker.internal:5555"},
  {"id": "sim1", "os": "ios", "name": "Sim", "appium_port": 7461, "min_port": 7462, "max_port": 7462, "connection": "ios-sim", "wda_port": 8110},
  {"id": "sim2", "os": "ios", "name": "Sim2", "appium_port": 7463, "min_port": 7464, "max_port": 7464, "connection": "ios-sim", "wda_port": 8120, "mjpeg_port": "8130"}]}'
# render_firewall <destination> [ansible arguments...]: the rules of the firewall of the simulators of fw_devices
render_firewall() {
  local dest="$1"
  shift
  render "${REPO}/roles/mac-devices/templates/zebrunner-simulators.pf" "$dest" \
    --extra-vars "@${REPO}/roles/mac-devices/defaults/main.yml" --extra-vars "@${REPO}/roles/common/defaults/main.yml" \
    --extra-vars "$fw_devices" --extra-vars "mac_devices_sim_user=mcloud-sim mac_devices_fw_uid=401" "$@"
}
render_firewall "${WORK}/simulators.pf" || exit 1
rules="$(grep -v '^#' "${WORK}/simulators.pf" | grep .)"
# $farm_ports is a macro of pf
# shellcheck disable=SC2016
check "the firewall of the simulators: the ports of usbmuxd, adb and the devices, the ports of WebDriverAgent of the simulators" \
  'farm_ports = "{ 2222, 5037, 5555, 7431, 7441, 7442, 7451, 7460, 7461, 7462, 7463, 7464, 8110, 8111, 8120, 8130, 7435:7440, 7445:7450, 7452:7456 }"
block return out quick on lo0 proto tcp from any to any port $farm_ports user 401 flags S/SA' "$rules"
render_firewall "${WORK}/simulators-wg.pf" --extra-vars "$wireguard" \
  --extra-vars "USBMUXD_SOCKET_ADDRESS=host.docker.internal:2345 ADB_SERVER_SOCKET_ADDRESS=host.docker.internal:5038" || exit 1
rules="$(grep -v '^#' "${WORK}/simulators-wg.pf" | grep .)"
check_contains "the firewall of the simulators: the ports of the addresses of the settings" 'farm_ports = "{ 2345, 5038, 5555,' "$rules"
check_contains "the firewall of the simulators: the WireGuard network of MCloud" \
  'block return out quick proto tcp from any to 10.234.0.0/24 user 401 flags S/SA
block return out quick proto udp from any to 10.234.0.0/24 user 401' "$rules"
# the devices with the ports of DEVICE_PORTS (common_devices of roles/common/tasks/checks.yml) instead of their settings
render_firewall "${WORK}/simulators-pool.pf" --extra-vars '{"common_devices": [
  {"id": "sim1", "os": "ios", "name": "Sim", "appium_port": 7400, "min_port": 7401, "max_port": 7405, "connection": "ios-sim", "wda_port": 7498, "mjpeg_port": 7499}]}' || exit 1
# shellcheck disable=SC2016
check "the firewall of the simulators: the ports of DEVICE_PORTS" 'farm_ports = "{ 2222, 5037, 7400, 7498, 7499, 7401:7405 }"' \
  "$(grep '^farm_ports' "${WORK}/simulators-pool.pf")"
# pfctl -n parses the rules without root and loads nothing
if command -v pfctl > /dev/null 2>&1; then
  run_check "pfctl accepts the rules of the firewall of the simulators" pfctl -nf "${WORK}/simulators.pf"
  run_check "pfctl accepts the rules with the WireGuard network" pfctl -nf "${WORK}/simulators-wg.pf"
else
  skip_check "pfctl accepts the rules of the firewall of the simulators" "needs pfctl (macOS)"
fi
render "${REPO}/roles/mac-devices/templates/ZebrunnerSimFirewall.plist" "${WORK}/ZebrunnerSimFirewall.plist" \
  --extra-vars "mac_devices_sim_user=mcloud-sim" || exit 1
check_contains "the launch daemon of the firewall of the simulators turns it on for the user of the simulators at the boot" \
  "<string>/usr/local/bin/zebrunner-sim-firewall</string>
        <string>up</string>
        <string>mcloud-sim</string>" "$(cat "${WORK}/ZebrunnerSimFirewall.plist")"
if command -v plutil > /dev/null 2>&1; then
  check "ZebrunnerSimFirewall: valid plist" "${WORK}/ZebrunnerSimFirewall.plist: OK" "$(plutil -lint "${WORK}/ZebrunnerSimFirewall.plist")"
fi

finish
