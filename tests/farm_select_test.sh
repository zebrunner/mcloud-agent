#!/bin/bash
# zebrunner-farm of both roles (tests/farm_lib.sh): the selection and the confirmation of several devices, the restart
# strategies, allow_reboot and DEVICE_UNAVAILABLE_TIMEOUT.
source "$(dirname "$0")/lib.sh"
# shellcheck source=farm_lib.sh
source "${REPO}/tests/farm_lib.sh"

section "selection of several devices"
for role in devices mac-devices; do
  while IFS='=' read -r query expected; do
    setup_case
    # the query words are the arguments, their patterns are not expanded by this shell
    set -f
    # shellcheck disable=SC2086
    farm "$role" down $query > /dev/null
    set +f
    check "${role}: down ${query} selects '${expected}'" "$expected" "$(removed)"
  done << 'EOF'
Galaxy WiFi=Galaxy WiFi
Galaxy,Sim=Galaxy Sim
wireless=WiFi iPhoneWiFi
android-sim ios-sim proxy=AppleTV Emu Sim
iPhone*=iPhone_8_Plus iPhoneWiFi
??=
lo?=Galaxy WiFi iPhone_8_Plus AppleTV iPhoneWiFi Emu Sim
android -x WiFi=Galaxy Emu
-x ios -x Emu=Galaxy WiFi
--exclude ios,android-sim=Galaxy WiFi
ios --exclude iPhone*=AppleTV Sim
EOF
done
setup_case
farm devices down --exclude=ios,android-sim,Galaxy > /dev/null
check "--exclude= takes the devices too" "WiFi" "$(removed)"
setup_case
farm devices down -e=ios,android-sim -e Galaxy > /dev/null
check "-e is -x (also -e=)" "WiFi" "$(removed)"
setup_case
farm devices down '*WiFi' > /dev/null
check "a pattern matches the names" "WiFi iPhoneWiFi" "$(removed)"
setup_case
output="$(farm devices stop ios -x ios)"
check "an empty selection fails" "1" "$?"
check_contains "an empty selection is reported" "No device matches: ios without ios" "$output"
check "an empty selection changes no container" "" "$(calls docker | grep -v '^network|')"
setup_case
output="$(farm devices stop android -x NO_SUCH)"
check "an excluded unknown device fails" "1" "$?"
check_contains "an excluded unknown device is reported" "device not found: NO_SUCH" "$output"
output="$(farm devices stop android --bad)"
check_contains "an unknown option is reported" "unknown option: --bad" "$output"
output="$(farm devices stop android -x)"
check_contains "the exclusion needs devices" "-x needs the devices to skip" "$output"

section "confirmation of the devices"
# ask <role> <answers> <arguments...>: zebrunner-farm as a person at a terminal answering the question
ask() {
  local role="$1"
  local answers="$2"
  shift 2
  printf '%b' "$answers" | MCLOUD_FARM_INTERACTIVE=true farm "$role" "$@"
}
for role in devices mac-devices; do
  setup_case
  printf '%s\n' "device-WiFi-192.168.1.50-stf running" "device-WiFi-192.168.1.50-appium exited" > "${WORK}/docker_ps"
  output="$(ask "$role" "\n" down android)"
  check "${role}: the devices are listed with their numbers" "1" "$(grep -cE '^ +2 +WiFi +192\.168\.1\.50 +android +wireless ' <<< "$output")"
  check_contains "${role}: the containers of a device are summarized" "1 of 2 running" "$output"
  check_contains "${role}: a device without containers" "Galaxy" "$output"
  check "${role}: Enter runs the command" "Galaxy WiFi Emu" "$(removed)"

  setup_case
  output="$(ask "$role" "n\n" down android)"
  check_contains "${role}: n cancels" "Cancelled." "$output"
  check "${role}: a cancelled command changes no container" "" "$(calls docker | grep -v '^ps|')"

  setup_case
  ask "$role" "x 2\ny\n" down android > /dev/null
  check "${role}: x excludes a device by its number" "Galaxy Emu" "$(removed)"
  setup_case
  ask "$role" "x\nEmu,1\n\n" down android > /dev/null
  check "${role}: x asks the devices to exclude" "WiFi" "$(removed)"
  setup_case
  ask "$role" "f ios\nf Sim 2\ny\n" down > /dev/null
  # the numbers are the ones of the list shown last: 2 is AppleTV of the iOS devices
  check "${role}: f filters the list, again and again" "AppleTV Sim" "$(removed)"
  setup_case
  output="$(ask "$role" "x android\n" down android)"
  check_contains "${role}: no device left cancels" "No device is left." "$output"
  check "${role}: no device left changes no container" "" "$(removed)"
  setup_case
  output="$(ask "$role" "what\ny\n" down Emu WiFi)"
  check_contains "${role}: a wrong answer is explained" "Answer y (run), n (cancel)" "$output"
  check "${role}: a wrong answer asks again" "WiFi Emu" "$(removed)"
  setup_case
  output="$(ask "$role" "" down android)"
  check "${role}: no answer (end of input) cancels" "" "$(removed)"

  setup_case
  output="$(ask "$role" "n\n" down android -q)"
  check_not_contains "${role}: -q asks nothing" "The devices to" "$output"
  check "${role}: -q runs the command" "Galaxy WiFi Emu" "$(removed)"
  setup_case
  output="$(ask "$role" "n\n" down WiFi)"
  check_not_contains "${role}: a device named exactly is not confirmed" "The devices to" "$output"
  check "${role}: a device named exactly runs at once" "WiFi" "$(removed)"
  setup_case
  output="$(ask "$role" "n\n" status android)"
  check_not_contains "${role}: status asks nothing" "The devices to" "$output"
  setup_case
  output="$(farm "$role" down android < /dev/null)"
  check_not_contains "${role}: without a terminal (udev, launchd, scripts) nothing is asked" "The devices to" "$output"
done

section "restart strategies"
# phases: the order of the removals and the creations of the containers, repeats collapsed
phases() {
  calls docker | grep -E '^(rm|run)\|' | cut -d '|' -f 1 | uniq | paste -s -d ' ' -
}
for role in devices mac-devices; do
  setup_case
  output="$(farm "$role" restart android -q)"
  check "${role}: batch is the default: all removed, then created" "rm run" "$(phases)"
  check_contains "${role}: the batch phases are reported" "Removing the containers of 3 devices (batch restart)" "$output"
  setup_case
  farm "$role" restart android -q --rolling > /dev/null
  check "${role}: rolling removes and creates device by device" "rm run rm run" "$(phases)"
  setup_case
  farm "$role" restart android -q --strategy=rolling > /dev/null
  check "${role}: --strategy=rolling" "rm run rm run" "$(phases)"
  setup_case
  farm "$role" restart android -q --strategy batch > /dev/null
  check "${role}: --strategy batch" "rm run" "$(phases)"
  check_contains "${role}: an unknown strategy fails" "--strategy is batch or rolling" "$(farm "$role" restart --strategy=fast)"
  setup_case
  output="$(printf 's\ny\n' | MCLOUD_FARM_INTERACTIVE=true farm "$role" restart android)"
  check_contains "${role}: the question shows the strategy" "Strategy: batch - the containers of all the devices are removed" "$output"
  check_contains "${role}: s switches the strategy" "Strategy: rolling - device by device" "$output"
  check "${role}: the switched strategy runs" "rm run rm run" "$(phases)"
  setup_case
  output="$(printf 'n\n' | MCLOUD_FARM_INTERACTIVE=true farm "$role" stop android)"
  check_not_contains "${role}: other commands have no strategy" "Strategy:" "$output"
done

section "allow_reboot"
cp "${WORK}/devices.txt" "${WORK}/devices.saved"
sed -e 's/^\(id=bbbb2222|.*\)$/\1|allow_reboot=true/' -e 's/^\(id=aaaa1111|.*\)$/\1|allow_reboot=false/' \
  -e 's/^\(id=192.168.1.50|.*\)$/\1|allow_reboot=true/' "${WORK}/devices.saved" > "${WORK}/devices.txt"
for role in devices mac-devices; do
  setup_case
  farm "$role" start iPhoneWiFi AppleTV WiFi Emu > /dev/null
  check_contains "${role}: allow_reboot lets the iOS connector reboot the device" "|-e|ALLOW_REBOOT=true|" \
    "$(run_args device-iPhoneWiFi-bbbb2222-connector)"
  check_contains "${role}: allow_reboot lets the Android connector reboot the device" "|-e|ALLOW_REBOOT=true|" \
    "$(run_args device-WiFi-192.168.1.50-connector)"
  check_not_contains "${role}: allow_reboot=false passes nothing" "ALLOW_REBOOT" "$(run_args device-AppleTV-aaaa1111-connector)"
  check_not_contains "${role}: an Android device without allow_reboot gets no ALLOW_REBOOT" "ALLOW_REBOOT" \
    "$(run_args device-Emu-emu1-connector)"
done
mv "${WORK}/devices.saved" "${WORK}/devices.txt"
setup_case
farm devices start iPhoneWiFi WiFi > /dev/null
check_not_contains "without allow_reboot the connector gets no ALLOW_REBOOT" "ALLOW_REBOOT" \
  "$(run_args device-iPhoneWiFi-bbbb2222-connector)$(run_args device-WiFi-192.168.1.50-connector)"

section "DEVICE_UNAVAILABLE_TIMEOUT"
cp "${WORK}/devices.txt" "${WORK}/devices.saved"
sed -e 's/^\(id=bbbb2222|.*\)$/\1|unavailable_timeout=0/' "${WORK}/devices.saved" > "${WORK}/devices.with-timeout"
for role in devices mac-devices; do
  setup_case
  farm "$role" start iPhoneWiFi > /dev/null
  check_not_contains "${role}: without unavailable_timeout and the setting the connector keeps its default" \
    "DEVICE_UNAVAILABLE_TIMEOUT" "$(run_args device-iPhoneWiFi-bbbb2222-connector)"
  cp "${WORK}/devices.with-timeout" "${WORK}/devices.txt"
  setup_case
  farm "$role" start iPhoneWiFi AppleTV > /dev/null
  check_contains "${role}: unavailable_timeout of the device goes to its connector" "|-e|DEVICE_UNAVAILABLE_TIMEOUT=0|" \
    "$(run_args device-iPhoneWiFi-bbbb2222-connector)"
  render_farm "$role" "${WORK}/farm-${role}.env" --extra-vars '{"DEVICE_UNAVAILABLE_TIMEOUT": 1800}' || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
  setup_case
  farm "$role" start iPhoneWiFi AppleTV > /dev/null
  check_contains "${role}: unavailable_timeout of the device overrides the setting of the host" \
    "|-e|DEVICE_UNAVAILABLE_TIMEOUT=0|" "$(run_args device-iPhoneWiFi-bbbb2222-connector)"
  check_not_contains "${role}: a proxy connector gets no DEVICE_UNAVAILABLE_TIMEOUT" "DEVICE_UNAVAILABLE_TIMEOUT" \
    "$(run_args device-AppleTV-aaaa1111-connector)"
  cp "${WORK}/devices.saved" "${WORK}/devices.txt"
  setup_case
  farm "$role" start iPhoneWiFi > /dev/null
  check_contains "${role}: DEVICE_UNAVAILABLE_TIMEOUT of the host goes to the connectors" "|-e|DEVICE_UNAVAILABLE_TIMEOUT=1800|" \
    "$(run_args device-iPhoneWiFi-bbbb2222-connector)"
  render_farm "$role" "${WORK}/farm-${role}.env" || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
done
mv "${WORK}/devices.saved" "${WORK}/devices.txt"
rm -f "${WORK}/devices.with-timeout"

finish
