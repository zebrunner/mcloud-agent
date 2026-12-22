#!/bin/bash
# zebrunner-farm restart --when-free of both roles (tests/farm_lib.sh): the busy devices (an owner in STF, an Appium
# session) wait, the free ones are restarted, the busy ones are skipped after the timeout with the status 3.
source "$(dirname "$0")/lib.sh"
# shellcheck source=farm_lib.sh
source "${REPO}/tests/farm_lib.sh"

WIFI="device-WiFi-192.168.1.50"
EMU="device-Emu-emu1"
TV="device-AppleTV-aaaa1111"

# running <containers...>: the containers run
running() {
  printf '%s running\n' "$@" > "${WORK}/docker_ps"
}

# owned <container> <email>: the STF container logged the user who took its device
owned() {
  echo "$1 2026-12-22T10:00:00.000Z INF/device:plugins:group 42 [x] Now owned by \"$2\"" >> "${WORK}/docker_logs"
}

# released <container> <email>: the STF container logged the release of its device
released() {
  echo "$1 2026-12-22T10:05:00.000Z INF/device:plugins:group 42 [x] No longer owned by \"$2\" (reason: unknown)" >> "${WORK}/docker_logs"
}

# removed_devices: the devices whose containers were removed, in their order
removed_devices() {
  calls docker | grep '^rm|-f|' | sed 's/^rm|-f|device-//; s/-.*//' | uniq | paste -s -d ' ' -
}

# wait_calls <pattern> <count>: waits up to 30 s for the docker calls of the pattern to happen the count of times
wait_calls() {
  local i=0
  until [[ "$(calls docker | grep -c -- "$1")" -ge "$2" ]]; do
    i=$((i + 1))
    [[ "$i" -lt 300 ]] || return 1
    sleep 0.1
  done
}

section "busy devices"
for role in devices mac-devices; do
  setup_case
  running "${WIFI}-stf" "${WIFI}-appium" "${EMU}-stf" "${EMU}-appium"
  owned "${WIFI}-stf" user@example.com
  echo "${EMU}-appium {\"value\":[{\"id\":\"5e55-1\",\"capabilities\":{\"platformName\":\"Android\"}}]}" > "${WORK}/docker_exec"
  output="$(farm "$role" restart WiFi Emu iPhoneWiFi --rolling --when-free --timeout 0 -q)"
  check "${role}: a busy device at the timeout: the status is 3" "3" "$?"
  check_contains "${role}: an owner in STF is busy" "busy: owner user@example.com: not restarted (--timeout 0)" "$output"
  check_contains "${role}: an Appium session is busy" "busy: Appium session 5e55-1" "$output"
  check "${role}: only the free device is restarted" "iPhoneWiFi" "$(removed_devices)"
  check_contains "${role}: the busy devices are warnings of the summary" "1 ok, 2 warn, 0 fail" "$output"
  check_contains "${role}: the summary lists a busy device with the owner" "WiFi: not restarted, busy: owner user@example.com" "$output"
  check_contains "${role}: the summary lists a busy device with the session" "Emu: not restarted, busy: Appium session 5e55-1" "$output"
  check_contains "${role}: the command to restart them later" "retry: zebrunner-farm restart WiFi Emu --rolling --when-free" "$output"
  check_not_contains "${role}: --timeout 0 waits for nobody" "Waiting up to" "$output"
  check "${role}: Appium is asked for its sessions in its container" \
    "exec|${EMU}-appium|curl|-fsS|--max-time|5|http://127.0.0.1:7471/wd/hub/appium/sessions" "$(calls docker | grep "^exec|${EMU}")"

  setup_case
  running "${WIFI}-stf" "${WIFI}-appium"
  owned "${WIFI}-stf" user@example.com
  released "${WIFI}-stf" user@example.com
  echo "${WIFI}-appium {\"value\":[]}" > "${WORK}/docker_exec"
  output="$(farm "$role" restart WiFi --when-free --timeout 0)"
  check "${role}: a released device without a session is restarted" "0" "$?"
  check "${role}: the free device is restarted" "WiFi" "$(removed_devices)"
  check_not_contains "${role}: a free device is not busy" "busy" "$output"

  setup_case
  # the owner of an earlier run of the STF container: its log since the start only
  running "${WIFI}-stf"
  owned "${WIFI}-stf" user@example.com
  DOCKER_STARTED_AT=2026-12-22T11:00:00.123456789Z farm "$role" restart WiFi --when-free --timeout 0 > /dev/null
  check "${role}: the log of STF since its start" "logs|--since|2026-12-22T11:00:00.123456789Z|${WIFI}-stf" \
    "$(calls docker | grep '^logs|')"

  setup_case
  # a stopped STF and appium have no owner and no session
  printf '%s\n' "${WIFI}-stf exited" "${WIFI}-appium exited" > "${WORK}/docker_ps"
  owned "${WIFI}-stf" user@example.com
  farm "$role" restart WiFi --when-free --timeout 0 > /dev/null
  check "${role}: a device of stopped containers is free" "0" "$?"

  setup_case
  running "${WIFI}-stf" "${WIFI}-appium"
  owned "${WIFI}-stf" user@example.com
  output="$(DOCKER_FAIL_RUN=Emu-emu1-appium farm "$role" restart WiFi Emu --when-free --timeout 0 -q)"
  check "${role}: a failed device and a busy one: the status is 1" "1" "$?"
  check_contains "${role}: both in the summary" "0 ok, 1 warn, 1 fail" "$output"
done

section "waiting for a busy device"
for role in devices mac-devices; do
  setup_case
  running "${WIFI}-stf" "${WIFI}-appium" "${EMU}-stf" "${EMU}-appium"
  owned "${WIFI}-stf" user@example.com
  MCLOUD_WHEN_FREE_POLL=1 farm "$role" restart WiFi Emu --when-free --timeout 1 -q > "${WORK}/output" &
  pid=$!
  # the busy device is checked again after the restart of the free one, then released
  if wait_calls "^logs|.*${WIFI}-stf$" 2; then
    pass "${role}: a busy device is checked again"
  else
    fail "${role}: a busy device is checked again" "$(cat "${WORK}/calls.log")"
  fi
  released "${WIFI}-stf" user@example.com
  wait "$pid"
  check "${role}: the device released in time: the status is 0" "0" "$?"
  output="$(cat "${WORK}/output")"
  check "${role}: the free device first, the busy one once it is free" "Emu WiFi" "$(removed_devices)"
  check_contains "${role}: the wait is told" "Waiting up to 1 min for 1 busy devices, checked every 1 s" "$output"
  check_contains "${role}: the title has the strategy" "2 devices - rolling - when free" "$output"
  check_contains "${role}: both are restarted" "2 ok, 0 warn, 0 fail" "$output"
done
# the devices listener of macOS: unloaded for the restarts, loaded while the restart waits
setup_case
running "${TV}-stf" "${TV}-appium"
echo "${TV}-appium {\"value\":[{\"id\":\"5e55-2\",\"capabilities\":{}}]}" > "${WORK}/docker_exec"
# the USB iPhone is plugged in
echo '"USB Serial Number" = "d6afc6b3a65584ca0813eb8957c6479b9b6ebb11"' > "${WORK}/usb"
MCLOUD_WHEN_FREE_POLL=1 farm mac-devices restart ios --when-free --timeout 1 -q > "${WORK}/output" &
pid=$!
wait_calls "^exec|${TV}-appium" 2
: > "${WORK}/docker_exec"
wait "$pid"
check "macOS: the busy device restarted once it is free" "0" "$?"
check "macOS: the listener is loaded while the restart waits and after it" \
  "unload load unload load unload load" "$(calls launchctl | cut -d '|' -f 1 | paste -s -d ' ' -)"
check "macOS: the busy device is the last one" "AppleTV" "$(removed_devices | awk '{ print $NF }')"

section "--dry-run --when-free"
for role in devices mac-devices; do
  setup_case
  running "${WIFI}-stf" "${WIFI}-appium" "${EMU}-connector"
  owned "${WIFI}-stf" user@example.com
  output="$(farm "$role" restart WiFi Emu --when-free --dry-run)"
  check "${role}: --dry-run --when-free succeeds" "0" "$?"
  check_contains "${role}: the busy device is told" "busy: owner user@example.com: would wait for it up to 60 min" "$output"
  check_contains "${role}: the free one would be restarted" "would remove  ${EMU}-connector" "$output"
  check_contains "${role}: the summary lists the busy devices" "WiFi: busy: owner user@example.com" "$output"
  check "${role}: --dry-run --when-free changes nothing" "" \
    "$(calls docker | grep -E '^(run|start|stop|rm|create|kill)\||^(volume|network)\|(rm|create)\|')"
  check_not_contains "${role}: --dry-run waits for nobody" "Waiting up to" "$output"
done

section "the options of --when-free"
setup_case
output="$(farm devices restart WiFi --when-free --batch)"
check "--when-free with --batch is refused" "1" "$?"
check_contains "--when-free with --batch is explained" "--when-free restarts device by device: --rolling, not --batch" "$output"
output="$(farm devices restart WiFi --timeout 5)"
check "--timeout without --when-free is refused" "1" "$?"
check_contains "--timeout without --when-free is explained" "--timeout is the wait of --when-free" "$output"
output="$(farm devices restart WiFi --when-free --timeout=soon)"
check "--timeout takes the minutes" "1" "$?"
output="$(farm devices start WiFi --when-free)"
check_contains "--when-free is an option of restart only" "--when-free is an option of restart only" "$output"
check "a refused option changes nothing" "" "$(calls docker | grep -E '^(rm|run)\|')"
output="$(farm devices restart WiFi Emu --when-free --timeout=0 -q)"
check_contains "--when-free is rolling without --rolling" "2 devices - rolling - when free" "$output"
check_contains "the help of restart has --when-free" "--when-free" "$(farm devices restart --help)"

finish
