#!/bin/bash
# zebrunner-farm of both roles (tests/farm_lib.sh): the devices watchdog (README.md#devices-watchdog), the connected
# devices whose containers stopped by themselves or are missing; the devices stopped on purpose and the disconnected
# ones stay as they are.
source "$(dirname "$0")/lib.sh"
# shellcheck source=farm_lib.sh
source "${REPO}/tests/farm_lib.sh"

GALAXY="device-Galaxy-R28M1384YQY"
WIFI="device-WiFi-192.168.1.50"
IPHONE_WIFI="device-iPhoneWiFi-bbbb2222"
EMU="device-Emu-emu1"

# started: the containers the last runs started (docker start) and created (docker run), `start|<name>` and
# `run|<name>` lines in the order of the calls
started() {
  calls docker | awk -F '|' '$1 == "start" { print "start|" $2 } $1 == "run" {
      for (i = 2; i < NF; i++) if ($i == "--name") { print "run|" $(i + 1); break }
    }'
}

# marker <role> <udid>: the marker of the device stopped on purpose: the lock folder on Linux, the state folder on macOS
marker() {
  if [[ "$1" == "mac-devices" ]]; then
    echo "${WORK}/state/stopped/mcloud-device-$2.stopped"
  else
    echo "${WORK}/mcloud-device-$2.stopped"
  fi
}

# last_run <role> [<arguments of status>]: the line of the last run of the devices watchdog under status, its age <t>
last_run() {
  farm "$1" status "${@:2}" | grep 'devices watchdog' | sed -E 's/ - [0-9]+s ago - / - <t> ago - /; s/^ +//'
}

section "devices watchdog"
for role in devices mac-devices; do
  setup_case
  rm -rf "${WORK}/state/devices-watchdog"
  check "${role}: status tells no run of the watchdog before the first one" "" "$(last_run "$role")"
  output="$(farm "$role" __devices-watchdog)"
  check_contains "${role}: no container: nothing to start" "No device stopped by itself: nothing to start" "$output"
  check "${role}: no container: no docker change" "" "$(started)"
  check "${role}: status tells the last run of the watchdog" "devices watchdog - <t> ago - nothing to start" \
    "$(last_run "$role")"
  check "${role}: status of one device too" "devices watchdog - <t> ago - nothing to start" "$(last_run "$role" WiFi)"
  check_not_contains "${role}: the watchdog is not in the help" "__devices" "$(farm "$role" help)"

  # WiFi (wireless): STF exited (0: STF was unreachable), the connector runs; iPhoneWiFi (wireless): the connector
  # exited (DEVICE_UNAVAILABLE_TIMEOUT); Emu (android-sim): the connector exited, its STF and appium are missing;
  # AppleTV (proxy): everything runs; Galaxy (usb): its appium exhausted RESTARTS_LIMIT, plugged in on macOS only
  setup_case
  printf '%s\n' "${WIFI}-connector running" "${WIFI}-stf exited" "${WIFI}-appium running" \
    "${IPHONE_WIFI}-connector exited" "${IPHONE_WIFI}-stf running" "${IPHONE_WIFI}-appium running" \
    "${EMU}-connector exited" "device-AppleTV-aaaa1111-connector running" "device-AppleTV-aaaa1111-stf running" \
    "device-AppleTV-aaaa1111-appium running" "${GALAXY}-connector running" "${GALAXY}-stf running" \
    "${GALAXY}-appium exited" > "${WORK}/docker_ps"
  echo "${IPHONE_WIFI}-connector [27/11/2026 10:00:00] [ERROR] Device is unavailable for 600 seconds. Exiting!" \
    > "${WORK}/docker_logs"
  echo "iSerial R28M1384YQY" > "${WORK}/usb"
  echo '"USB Serial Number" = "R28M1384YQY"' >> "${WORK}/usb"
  output="$(DOCKER_RESTARTS=50 farm "$role" __devices-watchdog)"
  check "${role}: the watchdog of the stopped devices succeeds" "0" "$?"
  check_contains "${role}: an exited container is told with its exit code and restarts" \
    "warn WiFi: ${WIFI}-stf exited (exit code 1, 50 restarts: RESTARTS_LIMIT reached)" "$output"
  check_contains "${role}: a missing container is told" "warn Emu: ${EMU}-stf is missing" "$output"
  check_not_contains "${role}: a device without S3 has no uploader: it is not missing" "uploader is missing" "$output"
  if [[ "$role" == "mac-devices" ]]; then
    check_contains "${role}: the devices that stopped by themselves are told" \
      "The containers of 4 devices stopped by themselves: starting them" "$output"
    check "${role}: their stopped containers are started, the missing ones created, the running ones kept" \
      "start|${GALAXY}-appium
start|${WIFI}-stf
start|${IPHONE_WIFI}-connector
start|${EMU}-connector
run|${EMU}-stf
run|${EMU}-appium" "$(started)"
    check "${role}: status tells the started devices" "devices watchdog - <t> ago - started: Galaxy WiFi iPhoneWiFi Emu" \
      "$(last_run "$role")"
  else
    check_contains "${role}: the devices that stopped by themselves are told" \
      "The containers of 3 devices stopped by themselves: starting them" "$output"
    check "${role}: a USB device that is not plugged in gets no container, the others are started" "start|${WIFI}-stf
start|${IPHONE_WIFI}-connector
start|${EMU}-connector
run|${EMU}-stf
run|${EMU}-appium" "$(started)"
  fi

  # a stop and a down of a person mark the device, the watchdog leaves it; a start removes the mark
  setup_case
  farm "$role" stop WiFi > /dev/null
  check "${role}: stop marks the device as stopped on purpose" "yes" "$([[ -f "$(marker "$role" 192.168.1.50)" ]] && echo yes)"
  farm "$role" down iPhoneWiFi > /dev/null
  check "${role}: down marks the device as stopped on purpose" "yes" "$([[ -f "$(marker "$role" bbbb2222)" ]] && echo yes)"
  # the container of iPhoneWiFi that docker left before down removed it
  printf '%s\n' "${WIFI}-connector exited" "${WIFI}-stf exited" "${WIFI}-appium exited" \
    "${IPHONE_WIFI}-connector running" > "${WORK}/docker_ps"
  reset_calls
  output="$(farm "$role" __devices-watchdog)"
  check_contains "${role}: a device stopped on purpose is told" \
    "WiFi: stopped on purpose (zebrunner-farm stop, down), it stays stopped" "$output"
  check_contains "${role}: nothing stopped by itself: nothing to start" "No device stopped by itself: nothing to start" "$output"
  check "${role}: the devices stopped or removed on purpose stay as they are" "" "$(started)"
  farm "$role" start WiFi > /dev/null
  check "${role}: start removes the mark" "no" "$([[ -e "$(marker "$role" 192.168.1.50)" ]] && echo yes || echo no)"
  farm "$role" restart iPhoneWiFi > /dev/null
  check "${role}: restart removes the mark of down" "no" "$([[ -e "$(marker "$role" bbbb2222)" ]] && echo yes || echo no)"
  farm "$role" stop WiFi --dry-run > /dev/null
  check "${role}: stop --dry-run marks nothing" "no" "$([[ -e "$(marker "$role" 192.168.1.50)" ]] && echo yes || echo no)"
  printf '%s\n' "${WIFI}-connector exited" "${WIFI}-stf exited" "${WIFI}-appium exited" > "${WORK}/docker_ps"
  reset_calls
  farm "$role" __devices-watchdog > /dev/null
  check "${role}: once started again the device is watched again" "start|${WIFI}-connector
start|${WIFI}-stf
start|${WIFI}-appium" "$(started)"

  # docker stop and the stop of docker at a shutdown: the connector logs 'Stopped. Exiting!' on SIGTERM
  setup_case
  printf '%s\n' "${IPHONE_WIFI}-connector exited" "${IPHONE_WIFI}-stf exited" "${IPHONE_WIFI}-appium exited" \
    > "${WORK}/docker_ps"
  echo "${IPHONE_WIFI}-connector [27/11/2026 10:00:00] [WARN] Stopped. Exiting!" > "${WORK}/docker_logs"
  output="$(farm "$role" __devices-watchdog)"
  check_contains "${role}: a connector stopped by docker is told" \
    "iPhoneWiFi: its connector was stopped (docker stop, the stop of docker), it stays stopped" "$output"
  check "${role}: a connector stopped by docker stays stopped" "" "$(started)"

  # the connector restarting by docker: the device is left to docker; a USB device that is not plugged in
  setup_case
  printf '%s\n' "${IPHONE_WIFI}-connector restarting" "${IPHONE_WIFI}-stf exited" "${GALAXY}-connector exited" \
    "${GALAXY}-stf exited" "${GALAXY}-appium exited" > "${WORK}/docker_ps"
  output="$(farm "$role" __devices-watchdog)"
  check "${role}: a device of a restarting connector is left to docker, a disconnected one gets no container" "" "$(started)"
  check_contains "${role}: nothing to start" "No device stopped by itself: nothing to start" "$output"

  # a person stops the device after the watchdog found it: start checks it again under the lock of the device
  setup_case
  printf '%s\n' "${WIFI}-connector running" "${WIFI}-stf exited" "${WIFI}-appium running" > "${WORK}/docker_ps"
  mv "${WORK}/bin/docker" "${WORK}/bin/docker-farm"
  # the stub of farm_lib.sh; the stop of a person at the inspect of the exit codes, after the watchdog found the device.
  # The script of the stub expands its own arguments
  # shellcheck disable=SC2016
  printf '#!/bin/bash\n[[ "$1" != inspect ]] || : > %q\nexec %q "$@"\n' "$(marker "$role" 192.168.1.50)" \
    "${WORK}/bin/docker-farm" > "${WORK}/bin/docker"
  chmod +x "${WORK}/bin/docker"
  output="$(farm "$role" __devices-watchdog)"
  mv "${WORK}/bin/docker-farm" "${WORK}/bin/docker"
  check_contains "${role}: a device stopped meanwhile is kept as it is" \
    "stopped on purpose (zebrunner-farm stop, down): kept as it is" "$output"
  check "${role}: a device stopped meanwhile is not started" "" "$(started)"
  check_contains "${role}: status tells the device kept" "kept as they are: WiFi" "$(last_run "$role")"
  rm -f "$(marker "$role" 192.168.1.50)"

  # a container that cannot start fails the run: the failure of the unit or of the job is the alert
  setup_case
  printf '%s\n' "${WIFI}-connector running" "${WIFI}-stf running" > "${WORK}/docker_ps"
  output="$(DOCKER_FAIL_RUN=WiFi-192.168.1.50-appium farm "$role" __devices-watchdog)"
  check "${role}: a device that fails fails the watchdog" "1" "$?"
  check_contains "${role}: the missing appium is told" "warn WiFi: ${WIFI}-appium is missing" "$output"
  check_contains "${role}: status tells the failed device" "started: none; failed: WiFi" "$(last_run "$role")"

  # the units and the launch agents of an earlier deploy run __wireless-watchdog until the next deploy
  setup_case
  printf '%s\n' "${WIFI}-connector running" "${WIFI}-stf exited" "${WIFI}-appium running" > "${WORK}/docker_ps"
  farm "$role" __wireless-watchdog > /dev/null
  check "${role}: __wireless-watchdog of an earlier deploy runs the devices watchdog" "start|${WIFI}-stf" "$(started)"
done

finish
