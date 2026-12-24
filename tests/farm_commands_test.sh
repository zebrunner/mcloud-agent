#!/bin/bash
# zebrunner-farm of both roles (tests/farm_lib.sh): status, uptime, the device lock, the Developer Disk Images, doctor,
# help, the output without a terminal, groups, --dry-run, logs, completion, a terminal, --pick, Ctrl-C, the networks of
# the devices at once and the lock file of a device.
source "$(dirname "$0")/lib.sh"
# shellcheck source=farm_lib.sh
source "${REPO}/tests/farm_lib.sh"

section "status"
setup_case
check_contains "Linux: wireless device shows its containers" "no container  device-WiFi-192.168.1.50-connector" \
  "$(farm devices status WiFi)"
check_contains "Linux: USB device without symlink is disconnected" "disconnected: the USB device is not plugged in" \
  "$(farm devices status Galaxy)"
check_contains "macOS: wireless device shows its containers" "no container  device-AppleTV-aaaa1111-connector" \
  "$(farm mac-devices status AppleTV)"
check_contains "macOS: not connected USB device is disconnected" "disconnected: the USB device is not plugged in" \
  "$(farm mac-devices status iPhone_8_Plus)"

# status --json: the JSON array on stdout only, checked by python
OS_ROLE=devices
[[ "$(uname)" == "Darwin" ]] && OS_ROLE=mac-devices
setup_case
printf '%s\n' "device-WiFi-192.168.1.50-connector running" "device-WiFi-192.168.1.50-stf exited" > "${WORK}/docker_ps"
for role in devices mac-devices; do
  started="$(date -u -v-100S +%Y-%m-%dT%H:%M:%S 2> /dev/null || date -u -d '100 seconds ago' +%Y-%m-%dT%H:%M:%S).123456789Z"
  output="$(DOCKER_STARTED_AT="$started" farm "$role" status --json WiFi Galaxy 2> /dev/null)"
  report="$(python3 -c '
import json, sys
devices = json.loads(sys.argv[1])
wifi, galaxy = [next(device for device in devices if device["name"] == name) for name in ("WiFi", "Galaxy")]
connector = wifi["containers"]["connector"]
print(len(devices), wifi["name"], wifi["os"], wifi["connection"], wifi["plugged_in"], galaxy["plugged_in"])
print(connector["status"], connector["health"], connector["restarts"])
print(95 <= (connector["uptime_seconds"] or 0) <= 130)
print(wifi["containers"]["stf"]["status"], wifi["containers"]["stf"]["uptime_seconds"], wifi["containers"]["appium"])
' "$output" 2>&1)"
  check "${role}: status --json is the devices of the selection" "2 WiFi android wireless None False" "$(sed -n 1p <<< "$report")"
  check "${role}: status --json has the state of a running container" "running healthy 2" "$(sed -n 2p <<< "$report")"
  check "${role}: status --json has a stopped and a missing container" "exited None {'exists': False}" "$(sed -n 4p <<< "$report")"
  # the date of the OS of the role: GNU date of Linux, BSD date of macOS
  if [[ "$role" == "$OS_ROLE" ]]; then
    check "${role}: status --json has the uptime of a running container" "True" "$(sed -n 3p <<< "$report")"
  fi
done
# farm_streams <stdout|stderr> <arguments...>: one output stream of zebrunner-farm of Linux
farm_streams() {
  local stream="$1"
  shift
  if [[ "$stream" == stdout ]]; then
    env -i PATH="${WORK}/bin:/usr/bin:/bin" STUB_DIR="$WORK" ZEBRUNNER_FARM_ENV="${WORK}/farm-devices.env" \
      /bin/bash "$FARM_SCRIPT" "$@" 2> /dev/null
  else
    env -i PATH="${WORK}/bin:/usr/bin:/bin" STUB_DIR="$WORK" ZEBRUNNER_FARM_ENV="${WORK}/farm-devices.env" \
      /bin/bash "$FARM_SCRIPT" "$@" 3>&1 1> /dev/null 2>&3
  fi
}
check_contains "status --json of an unknown device: the message on stderr" "device not found: Nope" \
  "$(farm_streams stderr status --json Nope)"
check "status --json of an unknown device: nothing on stdout" "" "$(farm_streams stdout status --json Nope)"
check_contains "status --json: the JSON on stdout" '"name": "WiFi"' "$(farm_streams stdout status --json WiFi)"
check_contains "--json is for status only" "--json is an option of status only" "$(farm devices stop --json WiFi 2>&1)"
check "a name with a quote is a JSON string" '"a\"b\\c"' "$(eval "$(sed -n '/^json_string() {/,/^}/p' "$FARM_SCRIPT")" && json_string 'a"b\c')"

section "device lock"
if command -v flock > /dev/null 2>&1; then
  lock="${WORK}/mcloud-device-R28M1384YQY.lock"
  : > "$lock"
  # another zebrunner-farm (e.g. the restart of udev) keeps the device until ${WORK}/kept is removed: no timing, the
  # tests may run on a busy machine (tests/run_all.sh runs them in parallel)
  touch "${WORK}/kept"
  # the script of bash -c gets the file as its argument
  # shellcheck disable=SC2016
  flock "$lock" bash -c 'while [[ -e "$1" ]]; do sleep 0.1; done' _ "${WORK}/kept" &
  holder=$!
  for _ in $(seq 1 100); do
    flock -n "$lock" true || break
    sleep 0.1
  done
  setup_case
  output="$(MCLOUD_LOCK_TIMEOUT=1 farm devices restart Galaxy)"
  check "a command of a kept device fails (the unit of udev fails)" "1" "$?"
  check_contains "a command of a kept device (called by its name, locked by its id) waits, then gives up" \
    "another zebrunner-farm keeps the device Galaxy for too long" "$output"
  check "a command of a kept device changes no container" "" "$(calls docker | grep -v '^network|')"
  setup_case
  output="$(MCLOUD_LOCK_TIMEOUT=1 farm devices stop android)"
  check_contains "a group waits for its kept device, then gives up" "another zebrunner-farm keeps the device Galaxy for too long" "$output"
  check "a group does not change the containers of its kept device" "" "$(calls docker | grep 'device-Galaxy-')"
  check_contains "a group runs the command for its other devices" "stop|-t|40|device-WiFi-192.168.1.50-appium" "$(calls docker)"
  setup_case
  MCLOUD_LOCK_TIMEOUT=1 farm devices restart android -q > /dev/null
  check "the batch restart of a group does not change the containers of its kept device" "" "$(calls docker | grep 'device-Galaxy-')"
  check_contains "the batch restart of a group restarts its other devices" "--name|device-WiFi-192.168.1.50-appium|" "$(calls docker)"
  rm -f "${WORK}/kept"
  wait "$holder"
  setup_case
  echo "iSerial R28M1384YQY" > "${WORK}/usb"
  farm devices restart R28M1384YQY > /dev/null
  check_contains "the device runs its command when it is free" "rm|-f|device-Galaxy-R28M1384YQY-appium" "$(calls docker)"
  check_contains "the device runs its command when it is free (the containers)" "--name|device-Galaxy-R28M1384YQY-appium|" \
    "$(calls docker)"
else
  skip_check "the lock of a device" "no flock (util-linux)"
fi

section "uptime"
# iso_ago <seconds>: docker-like UTC timestamp of the given seconds ago
iso_ago() {
  local epoch=$(($(date +%s) - $1))
  if [[ "$(uname)" == "Darwin" ]]; then
    date -u -r "$epoch" +%Y-%m-%dT%H:%M:%S.123456789Z
  else
    date -u -d "@${epoch}" +%Y-%m-%dT%H:%M:%S.123456789Z
  fi
}
# the uptime of the stf container in the status of a wireless device (date parsing is OS specific)
if [[ "$(uname)" == "Darwin" ]]; then
  uptime_of() { farm mac-devices status AppleTV | grep -- '-stf$' | sed 's/^ *[A-Za-z]* *[a-z]* *[a-z-]* *//; s/ *device-.*//'; }
else
  uptime_of() { farm devices status WiFi | grep -- '-stf$' | sed 's/^ *[A-Za-z]* *[a-z]* *[a-z-]* *//; s/ *device-.*//'; }
fi
setup_case
printf '%s\n' "device-AppleTV-aaaa1111-stf running" "device-WiFi-192.168.1.50-stf running" > "${WORK}/docker_ps"
uptime="$(DOCKER_STARTED_AT="$(iso_ago 3661)" uptime_of)"
check "uptime below a day" "ok" "$([[ "$uptime" =~ ^up\ 1h\ 1m$ ]] && echo ok || echo "$uptime")"
uptime="$(DOCKER_STARTED_AT="$(iso_ago 93784)" uptime_of)"
check "uptime above a day shows days" "ok" "$([[ "$uptime" =~ ^up\ 1d\ 2h$ ]] && echo ok || echo "$uptime")"
uptime="$(DOCKER_STARTED_AT="$(iso_ago 45)" uptime_of)"
check "uptime below a minute shows seconds" "ok" "$([[ "$uptime" =~ ^up\ 4[5-9]s$ ]] && echo ok || echo "$uptime")"
printf '%s\n' "device-AppleTV-aaaa1111-stf exited" "device-WiFi-192.168.1.50-stf exited" > "${WORK}/docker_ps"
check "stopped container has its exit code, no uptime" "code 1" "$(DOCKER_STARTED_AT="$(iso_ago 7200)" uptime_of)"

section "Developer Disk Images"
# ddi_mount <role> <device> <container prefix>: the DDI mount of the connector of a started device, empty without it
ddi_mount() {
  setup_case
  echo "iSerial d6afc6b3a65584ca0813eb8957c6479b9b6ebb11" > "${WORK}/usb"
  echo '"USB Serial Number" = "d6afc6b3a65584ca0813eb8957c6479b9b6ebb11"' >> "${WORK}/usb"
  farm "$1" start "$2" > /dev/null
  run_args "${3}-connector" | tr '|' '\n' | grep ':/opt/zebrunner/ddi'
}
# a fake agent folder for the default DDI_DIR, with the scripts zebrunner-farm sources
mkdir -p "${WORK}/agent"
ln -s "${REPO}/patch" "${WORK}/agent/patch"
for role in devices mac-devices; do
  render_farm "$role" "${WORK}/farm-${role}.env" || exit 1
  check_contains "${role}: the DDI are on by default" $'\n'"DDI_ENABLED=true"$'\n' $'\n'"$(cat "${WORK}/farm-${role}.env")"$'\n'
  check_contains "${role}: DDI_DIR is empty by default" "DDI_DIR=''" "$(cat "${WORK}/farm-${role}.env")"
  sed -i.bak -e "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" \
    -e "s|^ZEBRUNNER_MCLOUD_AGENT_DIR=.*|ZEBRUNNER_MCLOUD_AGENT_DIR=${WORK}/agent|" "${WORK}/farm-${role}.env"
  rm -rf "${WORK}/agent/DeveloperDiskImages"
  check "${role}: no folder, no mount" "" "$(ddi_mount "$role" iPhone_8_Plus "$IPHONE")"
  mkdir -p "${WORK}/agent/DeveloperDiskImages"
  check "${role}: the folder of the agent is mounted read-only" "${WORK}/agent/DeveloperDiskImages:/opt/zebrunner/ddi:ro" \
    "$(ddi_mount "$role" iPhone_8_Plus "$IPHONE")"
  check "${role}: the wireless iPhone gets it too" "${WORK}/agent/DeveloperDiskImages:/opt/zebrunner/ddi:ro" \
    "$(ddi_mount "$role" iPhoneWiFi device-iPhoneWiFi-bbbb2222)"
  check "${role}: the Android connector gets none" "" "$(ddi_mount "$role" WiFi device-WiFi-192.168.1.50)"
  render_farm "$role" "${WORK}/farm-${role}.env" --extra-vars "DDI_DIR=${WORK}/ddi" || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
  mkdir -p "${WORK}/ddi"
  check "${role}: DDI_DIR is mounted" "${WORK}/ddi:/opt/zebrunner/ddi:ro" "$(ddi_mount "$role" iPhone_8_Plus "$IPHONE")"
  render_farm "$role" "${WORK}/farm-${role}.env" --extra-vars '{"DDI_ENABLED": false}' --extra-vars "DDI_DIR=${WORK}/ddi" || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
  check_contains "${role}: DDI_ENABLED false is lower case" "DDI_ENABLED=false" "$(cat "${WORK}/farm-${role}.env")"
  check "${role}: DDI_ENABLED false mounts nothing" "" "$(ddi_mount "$role" iPhone_8_Plus "$IPHONE")"
  check_contains "${role}: the download of the DDI is on by default" $'\n'"DDI_DOWNLOAD=true"$'\n' $'\n'"$(cat "${WORK}/farm-${role}.env")"$'\n'
  check_not_contains "${role}: by default the connector gets no DDI_DOWNLOAD" "DDI_DOWNLOAD" "$(run_args "${IPHONE}-connector")"
  render_farm "$role" "${WORK}/farm-${role}.env" --extra-vars '{"DDI_DOWNLOAD": false}' --extra-vars "DDI_DIR=${WORK}/ddi" || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
  check_contains "${role}: DDI_DOWNLOAD false is lower case" "DDI_DOWNLOAD=false" "$(cat "${WORK}/farm-${role}.env")"
  ddi_mount "$role" iPhone_8_Plus "$IPHONE" > /dev/null
  check_contains "${role}: DDI_DOWNLOAD false is passed to the iOS connector" "|-e|DDI_DOWNLOAD=false|" "$(run_args "${IPHONE}-connector")"
  ddi_mount "$role" WiFi device-WiFi-192.168.1.50 > /dev/null
  check_not_contains "${role}: the Android connector gets no DDI_DOWNLOAD" "DDI_DOWNLOAD" "$(run_args "device-WiFi-192.168.1.50-connector")"
done
render_farm mac-devices "${WORK}/farm-mac-devices.env" --extra-vars "DDI_DIR=${WORK}/ddi" || exit 1
sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-mac-devices.env"
check "a simulator gets none" "" "$(ddi_mount mac-devices Sim device-Sim-B1B07E76)"
check "the proxied device gets it" "${WORK}/ddi:/opt/zebrunner/ddi:ro" "$(ddi_mount mac-devices AppleTV device-AppleTV-aaaa1111)"

section "doctor"
# python3 of patch/usb_stats.py and patch/usb_map.py records its arguments, its status is the one of
# ${STUB_DIR}/usb-status
# the stub body is expanded when the stub runs
# shellcheck disable=SC2016
stub python3 '(IFS="|"; echo "python3|$*") >> "${STUB_DIR}/calls.log"
exit "$(cat "${STUB_DIR}/usb-status" 2> /dev/null || echo 0)"'
reset_calls
farm devices doctor usb-stats > /dev/null
check "doctor usb-stats: the report of every port of the devices list" "|--devices|${WORK}/devices.txt" \
  "$(calls python3 | sed 's/^[^|]*usb_stats\.py//')"
check "doctor usb-stats: the script of the deploy (ZEBRUNNER_FARM_LIB), not of the clone" "${REPO}/patch/usb_stats.py" \
  "$(calls python3 | cut -d '|' -f 1)"
reset_calls
farm devices doctor usb-stats iPhone_8_Plus Galaxy --days 30 --threshold 5 --json > /dev/null
check "doctor usb-stats: the options and the devices of the selection" \
  "|--devices|${WORK}/devices.txt|--days|30|--threshold|5|--json|--device|R28M1384YQY|--device|d6afc6b3a65584ca0813eb8957c6479b9b6ebb11" \
  "$(calls python3 | sed 's/^[^|]*usb_stats\.py//')"
reset_calls
farm devices doctor usb-stats usb -x Galaxy --days=3 > /dev/null
check "doctor usb-stats: a group without a device" "|--devices|${WORK}/devices.txt|--days|3|--device|d6afc6b3a65584ca0813eb8957c6479b9b6ebb11" \
  "$(calls python3 | sed 's/^[^|]*usb_stats\.py//')"
echo 1 > "${WORK}/usb-status"
farm devices doctor usb-stats > /dev/null
check "doctor usb-stats: the status of a flapping port" "1" "$?"
rm -f "${WORK}/usb-status"
check_contains "doctor usb-stats: --days takes a number" "--days takes a number of 1 or more" "$(farm devices doctor usb-stats --days 0)"
check_contains "doctor usb-stats: an unknown option" "unknown option: --verbose" "$(farm devices doctor usb-stats --verbose)"
check_contains "doctor usb-stats: an unknown device" "device not found: Galxy" "$(farm devices doctor usb-stats Galxy)"
reset_calls
farm devices doctor usb-map > /dev/null
check "doctor usb-map: the tree of every device of the devices list" "|--devices|${WORK}/devices.txt" \
  "$(calls python3 | sed 's/^[^|]*usb_map\.py//')"
reset_calls
farm devices doctor usb-map Galaxy --days=7 --json > /dev/null
check "doctor usb-map: the options and the devices of the selection" \
  "|--devices|${WORK}/devices.txt|--days|7|--json|--device|R28M1384YQY" "$(calls python3 | sed 's/^[^|]*usb_map\.py//')"
echo 1 > "${WORK}/usb-status"
farm devices doctor usb-map > /dev/null
check "doctor usb-map: the status of a device not on USB" "1" "$?"
rm -f "${WORK}/usb-status"
check_contains "doctor usb-map: --days takes a number" "--days takes a number of 1 or more" "$(farm devices doctor usb-map --days x)"
check_contains "doctor usb-map: no --threshold" "unknown option: --threshold" "$(farm devices doctor usb-map --threshold 5)"
check_contains "doctor usb-map: an unknown device" "device not found: Galxy" "$(farm devices doctor usb-map Galxy)"
reset_calls
check_contains "doctor usb-stats: Linux only" "usb-stats reads the kernel log of Linux: not on macOS" "$(farm mac-devices doctor usb-stats)"
check_contains "doctor usb-map: Linux only" "usb-map reads the sysfs of Linux: not on macOS" "$(farm mac-devices doctor usb-map)"
check "doctor: nothing runs on macOS" "" "$(calls python3)"
output="$(farm devices doctor usb-mapp)"
check "doctor: an unknown check is a usage error" "2" "$?"
check_contains "doctor: an unknown check suggests the closest ones" "unknown check of doctor: usb-mapp (did you mean: usb-map" "$output"
check_contains "doctor: its help" "whether the port (different devices flapped on it" "$(farm devices help doctor | tr -s ' \n' '  ')"
check_contains "doctor: the help of usb-map" "the chips of one hub and its USB3 half as one hub" "$(farm devices doctor usb-map --help | tr -s ' \n' '  ')"
reset_calls
farm devices doctor usb-map -h > /dev/null
check "doctor: --help runs nothing" "" "$(calls python3)"
# complete_doctor <index> <words...>: the candidates of zebrunner-farm doctor on one line
complete_doctor() {
  env -i PATH="${WORK}/bin:/usr/bin:/bin" ZEBRUNNER_FARM_ENV="${WORK}/farm-devices.env" /bin/bash "$FARM_SCRIPT" __complete "$@" | paste -s -d ' ' -
}
check "doctor: the checks of the completion" "usb-stats usb-map" "$(complete_doctor 2 doctor "")"
check "doctor usb-stats: the options of the completion" "--days --threshold --json -x -e --exclude --help" "$(complete_doctor 3 doctor usb-stats -)"
check "doctor usb-map: the options of the completion" "--days --json -x -e --exclude --help" "$(complete_doctor 3 doctor usb-map -)"
check_contains "doctor usb-map: the devices of the completion" "R28M1384YQY Galaxy" "$(complete_doctor 3 doctor usb-map "")"
check "doctor: nothing after --days" "" "$(complete_doctor 4 doctor usb-map --days "")"
# doctor without a check: ./zebrunner.sh doctor of the agent folder of the settings, its status
mkdir -p "${WORK}/doctor-agent"
ln -s "${REPO}/patch" "${WORK}/doctor-agent/patch"
printf '#!/bin/bash\necho "zebrunner.sh $*"\nexit 3\n' > "${WORK}/doctor-agent/zebrunner.sh"
chmod +x "${WORK}/doctor-agent/zebrunner.sh"
sed "s|^ZEBRUNNER_MCLOUD_AGENT_DIR=.*|ZEBRUNNER_MCLOUD_AGENT_DIR=${WORK}/doctor-agent|" "${WORK}/farm-devices.env" > "${WORK}/farm-doctor.env"
output="$(farm doctor doctor)"
check "doctor: its status is the one of ./zebrunner.sh doctor" "3" "$?"
check "doctor: ./zebrunner.sh doctor of the agent folder" "zebrunner.sh doctor" "$output"
rm -f "${WORK}/bin/python3"

section "help"
output="$(farm devices | tr -s ' \n' '  ')"
check_contains "help describes the devices argument" "Devices: udid or name of a whitelisted device, a group: ios, android, usb" "$output"
check_contains "help describes the exclusion" "-x, -e, --exclude <devices>" "$output"

section "the version of the agent folder"
# the banner of help: the release of the checkout of git (its tag), else develop-<sha>
git_agent() {
  git -C "${WORK}/agent-git" -c user.name=test -c user.email=test@example.com "$@"
}
if ! command -v git > /dev/null 2>&1; then
  skip_check "the version of the agent folder" "no git"
else
  mkdir -p "${WORK}/agent-git"
  git_agent init --quiet
  git_agent commit --quiet --allow-empty -m first
  cp "${WORK}/farm-devices.env" "${WORK}/farm-devices.env.saved"
  sed -i.bak "s|^ZEBRUNNER_MCLOUD_AGENT_DIR=.*|ZEBRUNNER_MCLOUD_AGENT_DIR=${WORK}/agent-git|" "${WORK}/farm-devices.env"
  check_contains "a commit: develop-<sha>" "MCloud Agent develop-$(git_agent rev-parse --short=7 HEAD)" "$(farm devices help | head -n 3)"
  git_agent tag 3.5
  check_contains "a release: its tag" "MCloud Agent 3.5" "$(farm devices help | head -n 3)"
  git_agent tag -d 3.5 > /dev/null
  git_agent tag v3.6
  git_agent tag 3.6-rc1
  check_contains "a tag that is not a release: develop-<sha>" "MCloud Agent develop-$(git_agent rev-parse --short=7 HEAD)" \
    "$(farm devices help | head -n 3)"
  git_agent tag 3.6
  git_agent commit --quiet --allow-empty -m second
  check_contains "a commit after a release: develop-<sha>" "MCloud Agent develop-$(git_agent rev-parse --short=7 HEAD)" \
    "$(farm devices help | head -n 3)"
  mv "${WORK}/farm-devices.env.saved" "${WORK}/farm-devices.env"
fi

section "the output without a terminal"
# udev, systemd and launchd run zebrunner-farm without a terminal: plain text, a line per container
setup_case
output="$(farm devices stop WiFi)"
check_not_contains "no escape sequence (colors, spinner)" $'\033' "$output"
check "the title of the device: its name as it is, its platform, connection and udid" "1" \
  "$(grep -cE '^  > WiFi  android - wireless - 192\.168\.1\.50 -{3,}$' <<< "$output")"
check "a line per container: the action first and the full name" "4" \
  "$(grep -cE '^   ok   stopped  device-WiFi-192\.168\.1\.50-(appium|uploader|stf|connector)$' <<< "$output")"
check "a single device has no summary" "" "$(grep -E 'ok, .* fail' <<< "$output")"
setup_case
output="$(farm mac-devices start iPhone_8_Plus)"
check_contains "a long container name stays on the line of its action" \
  "   FAIL NOT connected over USB (ioreg): the containers are not created." "$output"
echo '"USB Serial Number" = "d6afc6b3a65584ca0813eb8957c6479b9b6ebb11"' > "${WORK}/usb"
output="$(farm mac-devices start iPhone_8_Plus)"
check_contains "the facts of the device under its title" "    WDA      /dev/null (com.facebook.WebDriverAgentRunner.xctrunner)" "$output"
check "the line of a long container name is not wrapped in a log, without the id of the container" "1" \
  "$(grep -cxF "   ok   created  ${IPHONE}-connector" <<< "$output")"

section "a group of devices"
for role in devices mac-devices; do
  setup_case
  output="$(farm "$role" stop android -q)"
  check "${role}: stop of a group succeeds" "0" "$?"
  check_contains "${role}: the title of the command and the number of the devices" "[ STOP ] ---" "$output"
  check_contains "${role}: the counter of a device" "--- 2/3" "$output"
  check_contains "${role}: the summary" "3 ok, 0 warn, 0 fail" "$output"
  check_contains "${role}: the summary has the time" "3 devices - done in " "$output"
  setup_case
  output="$(DOCKER_FAIL_RUN=Emu-emu1-appium farm "$role" start WiFi Emu -q)"
  check "${role}: a failed device fails the group" "1" "$?"
  check_contains "${role}: the summary counts the failed device" "1 ok, 0 warn, 1 fail" "$output"
  check_contains "${role}: the failed devices are listed" "failed: Emu - done in " "$output"
  check_contains "${role}: the command to retry them" "retry: zebrunner-farm start Emu" "$output"
  setup_case
  DOCKER_FAIL_RUN=Emu-emu1-appium farm "$role" start Emu > /dev/null
  check "${role}: a failed device fails (the unit of udev fails)" "1" "$?"
  setup_case
  farm "$role" start Emu > /dev/null
  check "${role}: a started device succeeds" "0" "$?"
  setup_case
  output="$(DOCKER_FAIL_STOP=WiFi-192.168.1.50-stf farm "$role" stop WiFi)"
  check "${role}: a container that does not stop fails the device" "1" "$?"
  check_contains "${role}: the container that does not stop is reported" \
    "FAIL NOT stopped  device-WiFi-192.168.1.50-stf: Error response from daemon: simulated stop failure" "$output"
  check "${role}: the other containers are stopped anyway" "4" "$(calls docker | grep -c '^stop|')"
  setup_case
  output="$(DOCKER_FAIL_STOP=WiFi-192.168.1.50-stf farm "$role" down WiFi)"
  check "${role}: down of a device whose container does not stop still removes it" "0" "$?"
done
setup_case
output="$(farm devices start android -q)"
check "Linux: a USB device that is not plugged in is skipped, the group succeeds" "0" "$?"
check_contains "Linux: the skipped device is a warning of the summary" "2 ok, 1 warn, 0 fail" "$output"
setup_case
output="$(farm devices restart android -q)"
check_contains "the batch restart has the strategy in its title" "3 devices - batch" "$output"
check "the batch restart counts every device once" "1" "$(grep -c '2 ok, 1 warn, 0 fail' <<< "$output")"

section "--dry-run"
for role in devices mac-devices; do
  for command in start stop restart down; do
    setup_case
    printf '%s\n' "device-WiFi-192.168.1.50-connector running" "device-WiFi-192.168.1.50-stf exited" > "${WORK}/docker_ps"
    output="$(DOCKER_NO_NETWORK=1 farm "$role" "$command" --dry-run)"
    check "${role}: ${command} --dry-run succeeds" "0" "$?"
    check "${role}: ${command} --dry-run changes no container" "" \
      "$(calls docker | grep -E '^(run|start|stop|rm|create|kill|exec)\||^(volume|network)\|(rm|create)\|')"
    check "${role}: ${command} --dry-run reads the containers once" "1" "$(calls docker | grep -c '^ps|')"
    check "${role}: ${command} --dry-run changes no launch agent" "" "$(calls launchctl)"
    check_contains "${role}: ${command} --dry-run says so" "--dry-run: nothing was changed" "$output"
  done
  setup_case
  printf '%s\n' "device-WiFi-192.168.1.50-connector running" "device-WiFi-192.168.1.50-stf exited" > "${WORK}/docker_ps"
  output="$(DOCKER_NO_NETWORK=1 farm "$role" start WiFi --dry-run)"
  check_contains "${role}: start --dry-run keeps a running container" "info running  device-WiFi-192.168.1.50-connector" "$output"
  check_contains "${role}: start --dry-run would start a stopped one" "info would start  device-WiFi-192.168.1.50-stf" "$output"
  check_contains "${role}: start --dry-run would create a missing one" "info would create  device-WiFi-192.168.1.50-appium" "$output"
  check_contains "${role}: start --dry-run would create the network of the device" \
    "would create  device-WiFi-192.168.1.50  network of the device" "$output"
  output="$(farm "$role" stop WiFi --dry-run)"
  check_contains "${role}: stop --dry-run would stop a running container" "would stop  device-WiFi-192.168.1.50-connector" "$output"
  output="$(farm "$role" restart WiFi --dry-run)"
  check_contains "${role}: restart --dry-run would remove a container" "would remove  device-WiFi-192.168.1.50-connector" "$output"
  check_contains "${role}: restart --dry-run would create it again" "would create  device-WiFi-192.168.1.50-connector" "$output"
  output="$(farm "$role" restart android --dry-run)"
  check_not_contains "${role}: --dry-run asks nothing" "The devices to" "$output"
done
output="$(farm devices status --dry-run)"
check "--dry-run is no option of status" "1" "$?"
check_contains "--dry-run of status is reported" "--dry-run is an option of start, stop, restart, down only" "$output"

section "logs, shell and exec"
for role in devices mac-devices; do
  setup_case
  printf '%s\n' "device-WiFi-192.168.1.50-appium running" "device-WiFi-192.168.1.50-stf running" \
    "device-WiFi-192.168.1.50-connector running" > "${WORK}/docker_ps"
  farm "$role" logs WiFi > /dev/null
  check "${role}: logs of the appium of a device by its name" "logs|--tail|200|device-WiFi-192.168.1.50-appium" \
    "$(calls docker | grep '^logs|')"
  reset_calls
  farm "$role" logs 192.168.1.50 stf -f --tail 20 > /dev/null
  check "${role}: logs of a role of a device by its udid, followed" "logs|--follow|--tail|20|device-WiFi-192.168.1.50-stf" \
    "$(calls docker | grep '^logs|')"
  reset_calls
  farm "$role" logs WiFi --tail=all --follow connector > /dev/null
  check "${role}: the options of logs in any place" "logs|--follow|--tail|all|device-WiFi-192.168.1.50-connector" \
    "$(calls docker | grep '^logs|')"
  reset_calls
  farm "$role" shell WiFi < /dev/null > /dev/null
  check "${role}: shell runs bash or sh in appium" \
    "exec|-i|device-WiFi-192.168.1.50-appium|sh|-c|if command -v bash > /dev/null 2>&1; then exec bash; fi; exec sh" \
    "$(calls docker | grep '^exec|')"
  reset_calls
  farm "$role" exec WiFi connector adb -s 'a b' devices < /dev/null > /dev/null
  check "${role}: exec runs the command in the container, no terminal without one" \
    "exec|-i|device-WiFi-192.168.1.50-connector|adb|-s|a b|devices" "$(calls docker | grep '^exec|')"
  reset_calls
  output="$(farm "$role" logs WiFi foo)"
  check "${role}: an unknown role is a usage error" "2" "$?"
  check_contains "${role}: an unknown role lists the roles" "unknown role: foo; the roles: connector stf appium uploader" "$output"
  output="$(farm "$role" logs WiFi stff)"
  check_contains "${role}: a mistyped role is suggested" "unknown role: stff (did you mean: stf?)" "$output"
  output="$(farm "$role" logs android)"
  check "${role}: a group is not one device" "1" "$?"
  check_contains "${role}: a group lists its devices" "android is 3 devices: Galaxy WiFi Emu" "$output"
  output="$(farm "$role" logs WiFi uploader)"
  check "${role}: a missing container fails" "1" "$?"
  check_contains "${role}: a missing container is reported" "no container device-WiFi-192.168.1.50-uploader" "$output"
  output="$(farm "$role" logs Wifi)"
  check_contains "${role}: an unknown device is suggested" "device not found: Wifi (did you mean: WiFi?)" "$output"
  output="$(farm "$role" exec WiFi connector)"
  check "${role}: exec needs a command" "2" "$?"
  check "${role}: the usage errors change nothing" "" "$(calls docker | grep -v '^ps|')"
done

section "did you mean"
output="$(farm devices statsu)"
check "an unknown command is a usage error" "2" "$?"
check_contains "an unknown command suggests the closest one" "unknown command: statsu (did you mean: status?)" "$output"
check_contains "an unknown command shows the usage" "zebrunner-farm <command> [devices...] [options]" "$output"
check_not_contains "an unknown command prints no help" "[ OPTIONS ]" "$output"
check_contains "a prefix of a command is suggested" "(did you mean: restart?)" "$(farm devices rest)"
check_not_contains "a word far from every command suggests nothing" "did you mean" "$(farm devices xyzzy)"
farm devices > /dev/null
check "no command is the help" "0" "$?"
farm devices help > /dev/null
check "help is the help" "0" "$?"
output="$(farm devices stop Galxy)"
check_contains "an unknown device suggests the closest names" "device not found: Galxy (did you mean: Galaxy?)" "$output"
check_contains "an unknown device suggests a udid by its prefix" "(did you mean: R28M1384YQY?)" "$(farm devices stop R28)"
check_contains "an unknown device suggests a group" "(did you mean: android?)" "$(farm devices stop androd)"

section "help of a command"
for command in status start stop restart down logs shell exec doctor ansible version completion help; do
  output="$(farm devices help "$command")"
  check "help ${command} succeeds" "0" "$?"
  check_contains "help ${command} has its usage" "> zebrunner-farm ${command}" "$output"
done
check_contains "restart --help is the help of restart" "--rolling" "$(farm devices restart --help)"
check_contains "-h is --help" "--tail" "$(farm devices logs -h)"
check "--help changes nothing" "" "$(calls docker | grep -v '^ps|')"
output="$(farm devices help nope)"
check "help of an unknown command is a usage error" "2" "$?"
output="$(farm devices | tr -s ' \n' '  ')"
for command in status start stop restart down logs shell exec doctor ansible version completion help; do
  check_contains "help has ${command}" " ${command} " "$output"
done
for option in -x "-q," --quiet --batch --rolling --dry-run --json --watch -v; do
  check_contains "help has ${option}" " ${option} " "$output"
done
check_not_contains "help has no escape sequence without a terminal" $'\033' "$output"

section "status of a group"
for role in devices mac-devices; do
  setup_case
  printf '%s\n' "device-WiFi-192.168.1.50-connector running" "device-WiFi-192.168.1.50-stf exited" \
    "device-Emu-emu1-connector running" "device-Emu-emu1-stf running" "device-Emu-emu1-appium running" > "${WORK}/docker_ps"
  output="$(DOCKER_RESTARTS=2 farm "$role" status android)"
  check "${role}: status of a group succeeds" "0" "$?"
  check_contains "${role}: the header of the table" "DEVICE  PLATFORM  CONNECTION   C S A U  UPTIME    RESTARTS" "$output"
  check_contains "${role}: the letters of the states without colors" "WiFi    android   wireless     R X - -" "$output"
  check_contains "${role}: the first container that exited" "stf exited (1)" "$output"
  check_contains "${role}: the restarts and the containers with them" "6 connector,stf,appium" "$output"
  check_contains "${role}: the legend of the letters" "R running; S starting, unhealthy, restarting; X exited, dead; - no container" "$output"
  check_not_contains "${role}: no escape sequence without a terminal" $'\033' "$output"
  output="$(farm "$role" status android -v)"
  check_contains "${role}: -v shows the containers of every device" "running  healthy    " "$output"
  check_contains "${role}: -v has the full names" "device-Emu-emu1-appium" "$output"
  check_contains "${role}: an exited container fails with its fix" \
    "fix docker logs --tail 50 device-WiFi-192.168.1.50-stf, then: zebrunner-farm restart WiFi" "$output"
done
check_contains "Linux: a USB device that is not plugged in is disconnected" "Galaxy  android   usb          disconnected" \
  "$(farm devices status android)"
setup_case
printf '%s\n' "device-WiFi-192.168.1.50-connector running" > "${WORK}/docker_ps"
output="$(DOCKER_RESTARTS=3 farm devices status WiFi)"
check_contains "a container that restarted is a warning with the command of its log" \
  "warn running  healthy    " "$output"
check_contains "the restarts and the log of the container" "3 restarts: docker logs --tail 50 device-WiFi-192.168.1.50-connector" "$output"
output="$(farm devices status WiFi --watch)"
check "--watch needs a terminal" "1" "$?"
check_contains "--watch without a terminal is reported" "--watch needs a terminal" "$output"
check_contains "--watch is not with --json" "one of them" "$(farm devices status WiFi --watch --json 2>&1)"
check_contains "--watch is an option of status only" "--watch is an option of status only" "$(farm devices stop --watch)"
check_contains "-v is an option of status only" "-v is an option of status only" "$(farm devices start -v)"
setup_case
printf '%s\n' "device-Emu-emu1-connector exited" > "${WORK}/docker_ps"
check "status --json is the one of the earlier versions" \
  "$(printf '%s\n' '[' '{"id": "emu1", "name": "Emu", "os": "android", "connection": "android-sim", "location": "loc", "plugged_in": null, "containers": {"connector": {"exists": true, "status": "exited", "health": "healthy", "started_at": "", "uptime_seconds": null, "restarts": 2}, "stf": {"exists": false}, "appium": {"exists": false}, "uploader": {"exists": false}}}' ']')" \
  "$(farm_streams stdout status Emu --json)"

section "completion"
# __complete runs nothing: a docker that is called fails the check
mkdir -p "${WORK}/complete-bin"
printf '#!/bin/bash\ntouch "%s/docker-called"\nexit 1\n' "$WORK" > "${WORK}/complete-bin/docker"
chmod +x "${WORK}/complete-bin/docker"
# complete <env file> <index> <words...>: the candidates of zebrunner-farm on one line
complete() {
  local env_file="$1"
  shift
  env -i PATH="${WORK}/complete-bin:/usr/bin:/bin" HOME="$WORK" ZEBRUNNER_FARM_ENV="$env_file" \
    /bin/bash "$FARM_SCRIPT" __complete "$@" | paste -s -d ' ' -
}
ENV="${WORK}/farm-devices.env"
check "the commands" "status start stop restart down logs shell exec doctor ansible version completion help" "$(complete "$ENV" 1 "")"
devices="R28M1384YQY Galaxy 192.168.1.50 WiFi d6afc6b3a65584ca0813eb8957c6479b9b6ebb11 iPhone_8_Plus aaaa1111 AppleTV bbbb2222 iPhoneWiFi emu1 Emu B1B07E76 Sim"
groups="ios android usb wireless android-sim ios-sim proxy"
check "the devices and the groups of a command" "${devices} ${groups}" "$(complete "$ENV" 2 restart "")"
check "the devices after other devices" "${devices} ${groups}" "$(complete "$ENV" 3 restart Galaxy "")"
check "the devices after -x" "${devices} ${groups}" "$(complete "$ENV" 3 stop -x "")"
check "the options of restart" "-q --quiet --batch --rolling --strategy --when-free --timeout --dry-run --pick -x -e --exclude --help" \
  "$(complete "$ENV" 2 restart -)"
check "nothing after --timeout" "" "$(complete "$ENV" 4 restart --when-free --timeout "")"
check "the options of status" "--json --watch -v --verbose --pick -x -e --exclude --help" "$(complete "$ENV" 3 status ios --)"
check "the strategies" "batch rolling" "$(complete "$ENV" 3 restart --strategy "")"
check "the devices of logs, without the groups" "$devices" "$(complete "$ENV" 2 logs "")"
check "the roles of logs" "connector stf appium uploader" "$(complete "$ENV" 3 logs WiFi "")"
check "the roles after an option" "connector stf appium uploader" "$(complete "$ENV" 5 logs --tail 20 WiFi "")"
check "nothing after --tail" "" "$(complete "$ENV" 3 logs --tail "")"
check "the options of logs" "--pick -f --follow --tail --help" "$(complete "$ENV" 3 logs WiFi -)"
check "the roles of exec" "connector stf appium uploader" "$(complete "$ENV" 3 exec WiFi "")"
check "nothing for the command of exec" "" "$(complete "$ENV" 4 exec WiFi stf "")"
check "the roles of shell" "connector stf appium uploader" "$(complete "$ENV" 3 shell Emu "")"
check "the commands of help" "status start stop restart down logs shell exec doctor ansible version completion help" \
  "$(complete "$ENV" 2 help "")"
check "the shells of completion" "bash zsh" "$(complete "$ENV" 2 completion "")"
check "nothing for version" "" "$(complete "$ENV" 2 version "")"
check "the commands without the settings" "status start stop restart down logs shell exec doctor ansible version completion help" \
  "$(complete "${WORK}/missing.env" 1 "")"
check "the options without the settings" "-q --quiet --dry-run --pick -x -e --exclude --help" "$(complete "${WORK}/missing.env" 2 start -)"
check "nothing on stderr without the settings" "" \
  "$(env -i PATH="${WORK}/complete-bin:/usr/bin:/bin" ZEBRUNNER_FARM_ENV="${WORK}/missing.env" /bin/bash "$FARM_SCRIPT" \
    __complete 2 start "" 2>&1 > /dev/null)"
check "a wrong index answers nothing" "" "$(complete "$ENV" x start)"
check "__complete calls no docker" "no" "$([[ -e "${WORK}/docker-called" ]] && echo yes || echo no)"
check "completion bash prints patch/completion.sh" "$(cat "${REPO}/patch/completion.sh")" "$(farm devices completion bash)"
check "completion zsh prints patch/completion.sh" "$(cat "${REPO}/patch/completion.sh")" "$(farm devices completion zsh)"
farm devices completion fish > /dev/null
check "completion of another shell is a usage error" "2" "$?"

section "the confirmation without fzf"
setup_case
output="$(printf 'p\nn\n' | MCLOUD_FARM_INTERACTIVE=true farm devices down android)"
check_contains "p without fzf and a terminal is explained" "p picks the devices with fzf at a terminal" "$output"
check "p without fzf changes nothing" "" "$(removed)"

section "a terminal"
# the spinner of a terminal runs docker in the background: the secrets of the containers are in its environment still
# tty_run <command...>: the command in a terminal of script(1): BSD (macOS) or util-linux
tty_run() {
  if [[ "$(uname)" == "Darwin" ]]; then
    script -q /dev/null "$@"
  else
    script -qec "$(printf '%q ' "$@")" /dev/null
  fi
}
if tty_run true > /dev/null 2>&1 < /dev/null; then
  render_farm devices "${WORK}/farm-devices.env" --extra-vars "MCLOUD_NODE_TOKEN=tty-token" || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-devices.env"
  setup_case
  output="$(tty_run env -i HOME="$WORK" PATH="${WORK}/bin:/usr/bin:/bin:/usr/sbin:/sbin" TERM=xterm-256color \
    STUB_DIR="$WORK" MCLOUD_LOCK_DIR="$WORK" ZEBRUNNER_FARM_ENV="${WORK}/farm-devices.env" /bin/bash "$FARM_SCRIPT" \
    start WiFi < /dev/null 2>&1)"
  check_contains "a terminal has colors" $'\033[' "$output"
  check_contains "a terminal has the line of a created container" "created  device-WiFi-192.168.1.50-appium" "$output"
  check_contains "the secrets reach docker from the background" "|NODE_REGISTRATION_TOKEN=tty-token|" \
    "$(run_env device-WiFi-192.168.1.50-appium)"
  check_not_contains "the secrets are no argument of docker" "tty-token" "$(cat "${WORK}/calls.log")"
  check_not_contains "a terminal has no id of the container" "id-device-" "$output"
  setup_case
  # a narrow terminal: the volume and the network have the name of the device, what they are goes under it
  output="$(tty_run env -i HOME="$WORK" PATH="${WORK}/bin:/usr/bin:/bin:/usr/sbin:/sbin" TERM=xterm-256color COLUMNS=50 \
    STUB_DIR="$WORK" MCLOUD_LOCK_DIR="$WORK" ZEBRUNNER_FARM_ENV="${WORK}/farm-devices.env" /bin/bash "$FARM_SCRIPT" \
    down WiFi < /dev/null 2>&1 | sed $'s/\033\\[[0-9;]*m//g; s/\r$//')"
  check_contains "a narrow terminal: the volume of the logs under its name" \
    $'removed  device-WiFi-192.168.1.50\n             volume of the logs' "$output"
  check_contains "a narrow terminal: the network of the device under its name" \
    $'removed  device-WiFi-192.168.1.50\n             network of the device' "$output"
  setup_case
  printf '%s\n' "device-WiFi-192.168.1.50-connector running" > "${WORK}/docker_ps"
  # the code runs in the bash of the terminal: $1 and $2 are its arguments
  # shellcheck disable=SC2016
  tty_run env -i HOME="$WORK" PATH="${WORK}/bin:/usr/bin:/bin:/usr/sbin:/sbin" TERM=xterm-256color STUB_DIR="$WORK" \
    MCLOUD_LOCK_DIR="$WORK" ZEBRUNNER_FARM_ENV="${WORK}/farm-devices.env" /bin/bash -c \
    '/bin/bash "$1" exec WiFi connector adb devices > "$2"' _ "$FARM_SCRIPT" "${WORK}/exec.out" < /dev/null > /dev/null 2>&1
  check "exec with its output in a file: no pseudo-terminal, the stdin passed" \
    "exec|-i|device-WiFi-192.168.1.50-connector|adb|devices" "$(calls docker | grep '^exec|')"
  render_farm devices "${WORK}/farm-devices.env" || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-devices.env"
else
  skip_check "a terminal" "no script(1)"
fi

section "--pick"
# fzf: the lines of the devices named by FZF_PICK (commas), Esc (130) for FZF_PICK=cancel; its arguments are logged;
# the body is the script of the stub, its variables expand there
# shellcheck disable=SC2016
stub fzf '
printf "%s\n" "$*" > "${STUB_DIR}/fzf.args"
input="$(cat)"
[[ "${FZF_PICK:-}" != "cancel" ]] || exit 130
while IFS= read -r line; do
  name="$(cut -f 2 <<< "$line")"
  [[ ",${FZF_PICK}," != *",${name},"* ]] || printf "%s\n" "$line"
done <<< "$input"'
for role in devices mac-devices; do
  setup_case
  output="$(farm "$role" start --pick < /dev/null)"
  check "${role}: --pick without a terminal fails" "1" "$?"
  check_contains "${role}: --pick without a terminal is explained" "--pick needs fzf at a terminal" "$output"
  check "${role}: --pick without a terminal runs for no device" "" "$(calls docker | grep -E '^(run|start|stop|rm)\|')"
  output="$(farm "$role" stop --pick --quiet < /dev/null)"
  check "${role}: --pick with --quiet fails" "1" "$?"
  check_contains "${role}: --pick with --quiet is explained" "--quiet asks nobody: one of them" "$output"
  output="$(farm "$role" status --pick --json < /dev/null 2>&1)"
  check_contains "${role}: --pick with --json is explained" "--json is for the monitoring: one of them" "$output"
  output="$(farm "$role" logs < /dev/null)"
  check "${role}: logs without a device and a terminal is a usage error" "2" "$?"
  check_contains "${role}: logs without a device asks for one" "logs needs a device: its name or udid" "$output"
  output="$(farm "$role" exec --pick connector adb devices < /dev/null)"
  check "${role}: exec --pick without a terminal fails" "1" "$?"
  check "${role}: exec --pick without a terminal runs nothing" "" "$(calls docker | grep '^exec|')"
  check_contains "${role}: the completion of --pick" "--pick" "$(farm "$role" __complete 2 start --p)"
  check "${role}: the roles after logs --pick" "connector stf appium uploader" \
    "$(farm "$role" __complete 3 logs --pick "" | paste -s -d ' ' -)"
done
# tty_farm <role> <stdin text> <arguments...>: zebrunner-farm in a terminal of script(1) with the answers of stdin
tty_farm() {
  local role="$1"
  local input="$2"
  shift 2
  printf '%b' "$input" | tty_run env -i HOME="$WORK" PATH="${WORK}/bin:/usr/bin:/bin:/usr/sbin:/sbin" TERM=xterm-256color \
    STUB_DIR="$WORK" MCLOUD_LOCK_DIR="$WORK" FZF_PICK="${FZF_PICK:-}" ZEBRUNNER_FARM_ENV="${WORK}/farm-${role}.env" \
    /bin/bash "$FARM_SCRIPT" "$@" 2>&1
}
if tty_run true > /dev/null 2>&1 < /dev/null; then
  setup_case
  # script(1) passes no answer: the question ends with the end of the input, nothing runs
  output="$(FZF_PICK=WiFi tty_farm devices '' start --pick)"
  check_contains "start --pick asks for the picked device" "Run 'start' for 1 devices?" "$output"
  check "start --pick without an answer runs nothing" "" "$(calls docker | grep '^run|')"
  check_contains "fzf picks several devices" "--multi" "$(cat "${WORK}/fzf.args")"
  setup_case
  output="$(FZF_PICK=WiFi tty_farm devices '' start --pick --dry-run)"
  check_contains "start --pick is for the picked device" "would create  device-WiFi-192.168.1.50-connector" "$output"
  check_not_contains "start --pick is for no other device" "device-Galaxy" "$output"
  setup_case
  output="$(FZF_PICK=cancel tty_farm devices '' down --pick)"
  check_contains "Esc of --pick cancels" "Cancelled." "$output"
  check "Esc of --pick removes nothing" "" "$(removed)"
  setup_case
  output="$(FZF_PICK=WiFi tty_farm devices '' status --pick)"
  check_contains "status --pick shows the picked device" "WiFi" "$output"
  check_not_contains "status --pick shows no other device" "Galaxy" "$output"
  setup_case
  printf '%s\n' "device-WiFi-192.168.1.50-appium running" "device-WiFi-192.168.1.50-stf running" \
    "device-WiFi-192.168.1.50-connector running" > "${WORK}/docker_ps"
  FZF_PICK=WiFi tty_farm devices '' logs > /dev/null
  check "logs without a device: the appium of the picked device" "logs|--tail|200|device-WiFi-192.168.1.50-appium" \
    "$(calls docker | grep '^logs|')"
  check_not_contains "logs picks one device" "--multi" "$(cat "${WORK}/fzf.args")"
  reset_calls
  FZF_PICK=WiFi tty_farm devices '' logs stf --pick > /dev/null
  check "logs <role> --pick: the role of the picked device" "logs|--tail|200|device-WiFi-192.168.1.50-stf" \
    "$(calls docker | grep '^logs|')"
  reset_calls
  FZF_PICK=WiFi tty_farm devices '' exec --pick connector adb devices > /dev/null
  check "exec --pick: the command in the picked device" "exec|-it|device-WiFi-192.168.1.50-connector|adb|devices" \
    "$(calls docker | grep '^exec|')"
  reset_calls
  FZF_PICK=cancel tty_farm devices '' shell > /dev/null
  check "Esc of the pick of shell runs nothing" "" "$(calls docker | grep '^exec|')"
  # macOS: some devices of the group picked or kept by a person: the devices listener stays for the other iOS devices
  setup_case
  check_not_contains "stop --pick without the USB iOS device keeps the devices listener" "would unload the devices listener" \
    "$(FZF_PICK=AppleTV tty_farm mac-devices '' stop ios --pick --dry-run)"
  check_contains "stop --pick with every USB iOS device unloads the devices listener" "would unload the devices listener" \
    "$(FZF_PICK=iPhone_8_Plus,AppleTV tty_farm mac-devices '' stop ios --pick --dry-run)"
  check_contains "stop of the iOS devices unloads the devices listener" "would unload the devices listener" \
    "$(tty_farm mac-devices '' stop ios --dry-run)"
else
  skip_check "--pick at a terminal" "no script(1)"
fi
rm -f "${WORK}/bin/fzf"
# f and x of the question narrow the group as --pick does: the listener stays (the functions, no answer of script(1));
# the code runs in the child bash: $1 is its argument
# shellcheck disable=SC2016
listener="$(env -i HOME="$WORK" PATH="${WORK}/bin:/usr/bin:/bin:/usr/sbin:/sbin" TERM=dumb STUB_DIR="$WORK" \
  MCLOUD_LOCK_DIR="$WORK" ZEBRUNNER_FARM_ENV="${WORK}/farm-mac-devices.env" /bin/bash -c '
    source "$1"
    try() {
      parse_selection "$1"
      select_devices > /dev/null
      [[ -z "$2" ]] || refine_selection "$2" "$3"
      listener_applies && echo "$1 $2 $3: applies" || echo "$1 $2 $3: no"
    }
    try ios
    try ios keep iPhone_8_Plus
    try ios drop iPhone_8_Plus
    try "" drop Galaxy
    try "" keep WiFi
  ' _ "$FARM_SCRIPT" 2>&1)"
check "the listener: the group, a narrowed group without the USB iOS device only" "ios  : applies
ios keep iPhone_8_Plus: applies
ios drop iPhone_8_Plus: no
 drop Galaxy: applies
 keep WiFi: no" "$listener"

section "Ctrl-C"
# a device ended by Ctrl-C (130: the trap of docker_spin in the subshell of the lock) ends the whole run; the code runs
# in the child bash: $1 is its argument
# shellcheck disable=SC2016
output="$(env -i HOME="$WORK" PATH="${WORK}/bin:/usr/bin:/bin:/usr/sbin:/sbin" TERM=dumb STUB_DIR="$WORK" \
  MCLOUD_LOCK_DIR="$WORK" ZEBRUNNER_FARM_ENV="${WORK}/farm-devices.env" /bin/bash -c '
    source "$1"
    with_device_lock() { echo "device $1"; return 130; }
    SELECTED=(R28M1384YQY 192.168.1.50)
    run_selected stop
    echo "the run went on"
  ' _ "$FARM_SCRIPT" 2>&1)"
status=$?
check "Ctrl-C of a device ends the run with 130" "130" "$status"
check_contains "the first device ran" "device R28M1384YQY" "$output"
check_not_contains "no other device after Ctrl-C" "device 192.168.1.50" "$output"
check_not_contains "nothing after the run" "the run went on" "$output"

section "the networks of the devices at once"
# docker of the networks: ${STUB_DIR}/nets/<name> has the subnet of a network (its id is its name); the create of a
# subnet another network has (or of the one of ${STUB_DIR}/overlap, all: every one) fails as docker does; the listing of
# the subnets is slow, so two zebrunner-farm without the lock of the networks pick the same free subnet
cp "${WORK}/bin/docker" "${WORK}/docker.saved"
cat > "${WORK}/bin/docker" << 'EOF'
#!/bin/bash
(IFS='|'; echo "docker|$*") >> "${STUB_DIR}/calls.log"
nets="${STUB_DIR}/nets"
overlap="$(cat "${STUB_DIR}/overlap" 2> /dev/null)"
case "$1 $2" in
  "network ls") ls "$nets" ;;
  "network inspect")
    if [[ "$3" == "-f" ]]; then
      for id in "${@:5}"; do
        cat "${nets}/${id}" 2> /dev/null
      done
      sleep 0.3
    else
      [[ -f "${nets}/$3" ]] || exit 1
    fi
    ;;
  "network create")
    subnet="$6"
    # the reservation of the subnet: a file created with O_EXCL (noclobber of bash); not mkdir: the mkdir of uutils
    # (Ubuntu 26.04) is not atomic, two creates of the same subnet both succeeded
    if [[ "$subnet" == "$overlap" || "$overlap" == "all" ]] || ! (set -C && : > "${STUB_DIR}/reserved/${subnet//\//_}") 2> /dev/null; then
      echo "Error response from daemon: invalid pool request: Pool overlaps with other one on this address space" >&2
      exit 1
    fi
    echo "$subnet " > "${nets}/${*: -1}"
    ;;
  ps*) cat "${STUB_DIR}/docker_ps" 2> /dev/null ;;
  run*) echo "id" ;;
esac
exit 0
EOF
chmod +x "${WORK}/bin/docker"
# reset_networks: no network of the devices
reset_networks() {
  rm -rf "${WORK}/nets" "${WORK}/reserved" "${WORK}/overlap"
  mkdir "${WORK}/nets" "${WORK}/reserved"
}
# subnets: the subnets of the networks, sorted
subnets() {
  cat "${WORK}/nets/"* | tr -d ' ' | sort | paste -s -d ' ' -
}
network="device-WiFi-192.168.1.50"
for role in devices mac-devices; do
  setup_case
  reset_networks
  echo 10.233.0.0/28 > "${WORK}/overlap"
  output="$(farm "$role" start WiFi)"
  check "${role}: a subnet docker refuses as overlapping (not listed yet): the next free one" "10.233.0.16/28" "$(subnets)"
  check_not_contains "${role}: the overlap is retried, the device starts" "NOT created" "$output"
  setup_case
  reset_networks
  echo all > "${WORK}/overlap"
  output="$(farm "$role" start WiFi)"
  check "${role}: overlaps every time: the device fails" "1" "$?"
  check "${role}: overlaps every time: 10 subnets are tried, each one once" "10 10" \
    "$(calls docker | grep -c '^network|create|') $(calls docker | grep '^network|create|' | cut -d '|' -f 6 | sort -u | grep -c .)"
  check_contains "${role}: overlaps every time: the error of docker" \
    "NOT created  ${network}: Error response from daemon: invalid pool request: Pool overlaps" "$output"
  check "${role}: overlaps every time: no container" "" "$(calls docker | grep '^run|')"
  # a systemd unit ignores SIGPIPE: awk of the free subnets is not cut by a reader that stops early
  setup_case
  reset_networks
  output="$(
    trap '' PIPE
    farm "$role" start WiFi
  )"
  check_not_contains "${role}: SIGPIPE ignored (a systemd unit): no broken pipe" "roken pipe" "$output"
  check_not_contains "${role}: SIGPIPE ignored (a systemd unit): no write failure" "write" "$output"
  check "${role}: SIGPIPE ignored (a systemd unit): the first free subnet" "10.233.0.0/28" "$(subnets)"
done

# at_once <role>: the autostart (zebrunner-farm start of the group) and the start of every device of the group at the
# same moment, as the units of udev at a boot; the statuses of the runs
at_once() {
  local role="$1"
  local device
  local pids=()
  local statuses=""
  for device in "wireless proxy android-sim -q" WiFi AppleTV iPhoneWiFi Emu; do
    # the words of the group are arguments
    # shellcheck disable=SC2086
    farm "$role" start $device > "${WORK}/at-once-${device%% *}.log" 2>&1 &
    pids+=($!)
  done
  for device in "${pids[@]}"; do
    wait "$device"
    statuses+="$?"
  done
  echo "$statuses"
}
if command -v flock > /dev/null 2>&1; then
  setup_case
  reset_networks
  check "Linux: the starts at once all succeed (no failed unit)" "00000" "$(at_once devices)"
  check "Linux: a network of its own for each device" "4" "$(find "${WORK}/nets" -type f | grep -c .)"
  check "Linux: the subnets of the networks differ" "10.233.0.0/28 10.233.0.16/28 10.233.0.32/28 10.233.0.48/28" "$(subnets)"
  check "Linux: each network is created once, no overlap (the lock of the networks)" "4" "$(calls docker | grep -c '^network|create|')"
  check_not_contains "Linux: no device failed" "NOT created" "$(cat "${WORK}"/at-once-*.log)"
  check "Linux: the lock file of the networks is readable by the users of docker" "644" \
    "$(stat -c '%a' "${WORK}/mcloud-device-networks.lock" 2> /dev/null || stat -f '%Lp' "${WORK}/mcloud-device-networks.lock")"
  # without the lock file (an unusable lock directory) the overlaps are retried with the next free subnets
  setup_case
  reset_networks
  check "Linux without the lock: the starts at once all succeed" "00000" "$(LOCK_DIR="${WORK}/no-such-dir" at_once devices)"
  check "Linux without the lock: the subnets of the networks differ" "4" "$(subnets | tr ' ' '\n' | sort -u | grep -c .)"
else
  skip_check "the starts at once with the lock of the networks" "no flock (util-linux)"
fi
# macOS: no lock, the overlaps are retried with the next free subnets
setup_case
reset_networks
check "macOS: the starts at once all succeed" "00000" "$(at_once mac-devices)"
check "macOS: a network of its own for each device" "4" "$(find "${WORK}/nets" -type f | grep -c .)"
check "macOS: the subnets of the networks differ" "4" "$(subnets | tr ' ' '\n' | sort -u | grep -c .)"
mv "${WORK}/docker.saved" "${WORK}/bin/docker"

section "a connection after a start of the device"
# the unit of udev of a connection (MCLOUD_DEVICE_EVENT=connect) waited for the lock of the device while a
# zebrunner-farm start (the autostart at a boot) created its containers: they are kept, created once. The time of the
# symlink of udev is ${STUB_DIR}/link_time (stat), its USB bus /dev/bus/usb/001/002 (readlink)
# the stub bodies are expanded when the stubs run
# shellcheck disable=SC2016
stub stat 'cat "${STUB_DIR}/link_time"'
stub readlink 'echo /dev/bus/usb/001/002'
# the GNU date of Linux the Linux role uses for the times of docker (epoch), gdate of Homebrew on macOS
gnu_date=""
if date -d @0 > /dev/null 2>&1; then
  gnu_date="date"
elif command -v gdate > /dev/null 2>&1; then
  ln -s "$(command -v gdate)" "${WORK}/bin/date"
  gnu_date="${WORK}/bin/date"
fi
galaxy="device-Galaxy-R28M1384YQY"
# connection_case <created> <devices of the connector>: the containers of Galaxy run, the connector created then with
# these devices, plugged in 100 seconds ago; the docker ps of the stub does not change, so a restart removes the
# containers and creates none: the removal is the check
connection_case() {
  setup_case
  echo "iSerial R28M1384YQY" > "${WORK}/usb"
  printf '%s\n' "${galaxy}-connector running" "${galaxy}-stf running" "${galaxy}-appium running" > "${WORK}/docker_ps"
  echo $(($(date +%s) - 100)) > "${WORK}/link_time"
  echo "true|$1|$2" > "${WORK}/docker_connector"
}
# iso <seconds>: the time of docker of the seconds ago
iso() {
  "$gnu_date" -u -d "@$(($(date +%s) - $1))" +%Y-%m-%dT%H:%M:%S.123456789Z
}
if [[ -n "$gnu_date" ]]; then
  connection_case "$(iso 50)" "/dev/bus/usb/001/002 "
  output="$(MCLOUD_DEVICE_EVENT=connect farm devices restart R28M1384YQY)"
  check "the containers of this connection: the unit succeeds" "0" "$?"
  check_contains "the containers of this connection are kept" "the containers run for this connection already" "$output"
  check "the containers of this connection are created once (no removal, no creation)" "" "$(calls docker | grep -E '^(rm|run|stop)\|')"
  connection_case "$(iso 500)" "/dev/bus/usb/001/002 "
  MCLOUD_DEVICE_EVENT=connect farm devices restart R28M1384YQY > /dev/null
  check_contains "containers of an earlier connection or boot are created again" "rm|-f|${galaxy}-connector" "$(calls docker)"
  connection_case "$(iso 50)" "/dev/bus/usb/001/007 "
  MCLOUD_DEVICE_EVENT=connect farm devices restart R28M1384YQY > /dev/null
  check_contains "a connector of another USB bus is created again" "rm|-f|${galaxy}-connector" "$(calls docker)"
  connection_case "$(iso 50)" "/dev/bus/usb/001/002 "
  printf '%s\n' "${galaxy}-connector running" "${galaxy}-stf exited" "${galaxy}-appium running" > "${WORK}/docker_ps"
  MCLOUD_DEVICE_EVENT=connect farm devices restart R28M1384YQY > /dev/null
  check_contains "a stopped container of the device: created again" "rm|-f|${galaxy}-connector" "$(calls docker)"
  connection_case "$(iso 50)" "/dev/bus/usb/001/002 "
  farm devices restart R28M1384YQY > /dev/null
  check_contains "a restart of a person recreates the containers anyway" "rm|-f|${galaxy}-connector" "$(calls docker)"
  connection_case "$(iso 50)" "/dev/bus/usb/001/002 "
  MCLOUD_DEVICE_EVENT=connect farm mac-devices restart R28M1384YQY > /dev/null
  check_contains "macOS (no unit of udev): the restart recreates the containers" "rm|-f|${galaxy}-connector" "$(calls docker)"
else
  skip_check "a connection after a start of the device" "no GNU date"
fi
rm -f "${WORK}/bin/stat" "${WORK}/bin/readlink" "${WORK}/docker_connector"
[[ ! -L "${WORK}/bin/date" ]] || rm -f "${WORK}/bin/date"

section "the lock file of a device"
if command -v flock > /dev/null 2>&1; then
  lock="${WORK}/mcloud-device-192.168.1.50.lock"
  rm -f "$lock"
  setup_case
  farm devices stop WiFi > /dev/null
  check "the lock file is readable by the users of docker, writable by its owner only" "644" \
    "$(stat -c '%a' "$lock" 2> /dev/null || stat -f '%Lp' "$lock")"
  rm -f "$lock"
  # a symlink planted in the world-writable lock directory
  ln -s "${WORK}/planted" "$lock"
  setup_case
  farm devices stop WiFi > /dev/null
  check "the lock creates no file through a symlink" "no" "$([[ -e "${WORK}/planted" ]] && echo yes || echo no)"
  check_contains "the device runs its command without its lock file" "device-WiFi-192.168.1.50-appium" "$(calls docker | grep '^stop|')"
  rm -f "$lock"
else
  skip_check "the lock file of a device" "no flock (util-linux)"
fi

finish
