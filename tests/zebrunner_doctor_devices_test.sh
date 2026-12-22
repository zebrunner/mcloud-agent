#!/bin/bash
# ./zebrunner.sh doctor (tests/zebrunner_doctor_lib.sh): the remote debug through the adb relay of mcloud, the log of
# Appium, MCloud on this machine, the iOS simulators of macOS and their firewall.
source "$(dirname "$0")/lib.sh"
# shellcheck source=zebrunner_doctor_lib.sh
source "${REPO}/tests/zebrunner_doctor_lib.sh"

section "doctor"
# the remote debug through the adb relay of mcloud
printf '%s\n' "id=emu1|os=android|name=Emu|location=loc|appium_port=7471|adb_port=7472|min_port=7475|max_port=7480|connection=android-sim|wda_file=/dev/null|wda_bundleid=x|address=host:5557|wda_port=|mjpeg_port=|connect_port=" > "${WORK}/devices.txt"
check_contains "the deployed devices are checked" "Emu: no running container" "$(doctor_run)"
# the log of Appium: a refused registration with the grid, then (after STF bound the device) a registration
echo "device-Emu-emu1-appium running" > "${WORK}/docker-ps"
mkdir -p "${WORK}/docker-logs"
appium_log="${WORK}/docker-logs/device-Emu-emu1-appium"
refused="[Appium] An attempt to register with the grid https://farm.example.com:443 was unsuccessful: Device with udid emu1 is not bound to a node in STF yet."
echo "$refused" > "$appium_log"
output="$(doctor_run)"
check_contains "the running containers of a device" "ok   Emu: 1 containers run" "$output"
check_contains "a refused registration of Appium is reported" \
  "Emu: the hub refuses the Appium node: An attempt to register with the grid https://farm.example.com:443 was unsuccessful" "$output"
echo "[Appium] Appium is registered with the grid https://farm.example.com:443 after 1 failed attempt" >> "$appium_log"
check_not_contains "a registration after the refused one is not a problem" "the hub refuses the Appium node" "$(doctor_run)"
echo "[Appium] Appium successfully registered with the Selenium Grid 3 hub at https://farm.example.com:443" >> "$appium_log"
check_not_contains "nor the next registrations (the debug level)" "the hub refuses the Appium node" "$(doctor_run)"
echo "[Appium] An attempt to register with the grid https://farm.example.com:443 was unsuccessful again: Request failed with code 503" >> "$appium_log"
check_contains "a refused registration after a registration is reported" \
  "Emu: the hub refuses the Appium node: An attempt to register with the grid https://farm.example.com:443 was unsuccessful again" "$(doctor_run)"
rm -rf "${WORK}/docker-ps" "${WORK}/docker-logs"
check_contains "the remote debug of a private address is explained" \
  "adb connect of STF (the remote debug) reaches 192.168.77.2 from its network only" "$(doctor_run)"
sed -i.bak 's/^REMOTE_CONNECT_HOST:.*/REMOTE_CONNECT_HOST: farm.example.com/' "$vars" && rm -f "${vars}.bak"
check_contains "the adb relay is checked on the remote debug port of the devices" \
  "adb relay of mcloud (REMOTE_CONNECT_HOST): farm.example.com:7476 (192.168.88.2) accepts connections" "$(doctor_run)"
printf '%s\n' "id=emu1|os=android|name=Emu|location=loc|appium_port=7471|adb_port=7472|min_port=7475|max_port=7480|connection=android-sim|wda_file=/dev/null|wda_bundleid=x|address=host:5557|wda_port=|mjpeg_port=|connect_port=7499" > "${WORK}/devices.txt"
check_contains "connect_port is the remote debug port" "the remote debug ports of this host (ADB_RELAY_PORTS of mcloud must have them): 192.168.77.2:7499" "$(doctor_run)"
echo "farm.example.com:7499" > "${WORK}/net/closed"
check_contains "a missing relay tells the setting of mcloud" "ADB_RELAY=true of .env of mcloud" "$(doctor_run)"
: > "${WORK}/net/closed"
check_contains "the relay needs the address of the server for the allowlist" \
  "the adb relay of mcloud sends the address of the user in a PROXY protocol header, taken from STF_CONNECT_PROXY_FROM only" "$(doctor_run)"
echo "STF_CONNECT_PROXY_FROM: 192.168.88.2" >> "$vars"
check_not_contains "with STF_CONNECT_PROXY_FROM" "STF_CONNECT_PROXY_FROM only" "$(doctor_run)"
sed -i.bak '/^STF_CONNECT_PROXY_FROM:/d' "$vars" && rm -f "${vars}.bak"
echo "STF_CONNECT_ALLOWLIST: false" >> "$vars"
check_not_contains "nor with the allowlist off" "STF_CONNECT_PROXY_FROM only" "$(doctor_run)"
sed -i.bak '/^STF_CONNECT_ALLOWLIST:/d' "$vars" && rm -f "${vars}.bak"
check_not_contains "Linux: no warning of Docker Desktop" "Docker Desktop shows its own address" "$(doctor_run)"
cp "${WORK}/vars.joined" "$vars"
chmod 600 "$vars"

# MCloud on this machine: the devices must not use its ports
echo "192.168.88.2" >> "${WORK}/net/local"
printf '%s\n' "id=emu1|os=android|name=Emu|location=loc|appium_port=4446|adb_port=7472|min_port=7475|max_port=7480|connection=android-sim|wda_file=/dev/null|wda_bundleid=x|address=host:5557|wda_port=|mjpeg_port=|connect_port=" > "${WORK}/devices.txt"
output="$(doctor_run)"
check_contains "MCloud on this machine is reported" "MCloud runs on this machine (192.168.88.2)" "$output"
check_contains "a port of MCloud used by a device is a problem" "the devices use the ports 4446 of MCloud on this machine" "$output"
printf '%s\n' "id=emu1|os=android|name=Emu|location=loc|appium_port=7471|adb_port=7472|min_port=7475|max_port=7480|connection=android-sim|wda_file=/dev/null|wda_bundleid=x|address=host:5557|wda_port=|mjpeg_port=|connect_port=" > "${WORK}/devices.txt"
check_contains "no port of MCloud used by the devices" "the devices use no port of MCloud on this machine" "$(doctor_run)"
echo "192.168.77.2" > "${WORK}/net/local"
rm -f "${WORK}/devices.txt"

# the iOS simulators of macOS (README.md#ios-simulators): ssh answers the simulators of the user of the simulators from
# ${WORK}/simulators.json, id knows the users of ${WORK}/users
# the stub bodies are expanded when the stubs run
# shellcheck disable=SC2016
# the check of the firewall of the simulators (nc -z) prints ${WORK}/sim_reach, what the user of the simulators reaches
stub ssh '(IFS="|"; echo "ssh|$*") >> "${STUB_DIR}/calls.log"
[[ -f "${STUB_DIR}/simulators.json" ]] || { echo "Permission denied (publickey)." >&2; exit 255; }
if [[ "$*" == *"nc -z"* ]]; then
  [[ -f "${STUB_DIR}/sim_noexec" ]] && exit 255
  cat "${STUB_DIR}/sim_reach" 2> /dev/null
  echo done
  exit 0
fi
cat "${STUB_DIR}/simulators.json"'
# shellcheck disable=SC2016
stub id '[[ "$1" == "-u" && -n "$2" ]] && { grep -qx "$2" "${STUB_DIR}/users" 2> /dev/null && echo 502 && exit 0; exit 1; }
exec /usr/bin/id "$@"'
# doctor_run_macos: doctor of a macOS host
doctor_run_macos() {
  printf '' | env -i HOME="${WORK}/home" PATH="${WORK}/bin:/usr/bin:/bin:/usr/sbin:/sbin" TERM=dumb STUB_DIR="$WORK" \
    FAKE_UNAME=Darwin DOCTOR_FARM="${WORK}/farm" DOCTOR_FARM_ENV="${WORK}/farm.env" DOCTOR_DEVICES="${WORK}/devices.txt" \
    DOCTOR_SIM_FIREWALL="${WORK}/sim-firewall" DOCTOR_WG_SERVICE="${WORK}/wg-service" ZEBRUNNER_PYTHON="$YAML_PYTHON" \
    /bin/bash "${AGENT}/zebrunner.sh" doctor 2>&1 | unwrap
}
sim_udid="B1B07E76-0000-0000-0000-000000000001"
printf '%s\n' "id=${sim_udid}|os=ios|name=Sim|location=loc|appium_port=7481|adb_port=7482|min_port=7485|max_port=7490|connection=ios-sim|wda_file=|wda_bundleid=|address=|wda_port=8110|mjpeg_port=|connect_port=" > "${WORK}/devices.txt"
: > "${WORK}/users"
check_contains "the missing user of the simulators is a problem" "the user mcloud-sim of the simulators does not exist" "$(doctor_run_macos)"
echo mcloud-sim > "${WORK}/users"
reset_calls
output="$(doctor_run_macos)"
check_contains "the simulators run as the user of the simulators" "the simulators run as mcloud-sim, not as the user of the deploy" "$output"
check_contains "a refused key of the simulators is a problem" "xcrun simctl of mcloud-sim over the ssh key of the simulators failed: Permission denied (publickey)." "$output"
check_contains "doctor runs xcrun simctl as the user of the simulators with the key of the agent" \
  "-i|ssh/id_ed25519|" "$(calls ssh)"
check_contains "on the loopback" "|mcloud-sim@127.0.0.1|xcrun|simctl|list|devices|--json" "$(calls ssh)"
echo '{"devices": {"com.apple.CoreSimulator.SimRuntime.iOS-18-2": [{"udid": "OTHER"}]}}' > "${WORK}/simulators.json"
check_contains "a simulator of another user is a problem" "the simulators ${sim_udid} of the devices are not simulators of mcloud-sim" \
  "$(doctor_run_macos)"
echo "{\"devices\": {\"com.apple.CoreSimulator.SimRuntime.iOS-18-2\": [{\"udid\": \"${sim_udid}\"}]}}" > "${WORK}/simulators.json"
check_contains "the simulators of the user of the simulators" "xcrun simctl of mcloud-sim knows the simulators of the devices" \
  "$(doctor_run_macos)"
# the firewall of the simulators (README.md#ios-simulators)
check_contains "the firewall of the simulators not deployed is a warning" \
  "the firewall of the simulators is not deployed: their apps under test reach the adb server, usbmuxd and the ports of the devices of this host" \
  "$(doctor_run_macos)"
touch "${WORK}/sim-firewall"
reset_calls
check_contains "the user of the simulators reaches neither adb nor usbmuxd" \
  "ok   the firewall of the simulators is on: mcloud-sim reaches neither the adb server nor usbmuxd of this host" "$(doctor_run_macos)"
check_contains "doctor tries the relay of usbmuxd and the adb server as the user of the simulators" \
  "for p in 2222 5037; do nc -z -G 3 127.0.0.1" "$(cat "${WORK}/calls.log")"
printf '5037\nusbmuxd\n' > "${WORK}/sim_reach"
check_contains "the user of the simulators reaching adb and usbmuxd is a warning" \
  "warn the firewall of the simulators is off: mcloud-sim reaches the adb server (port 5037), the socket of usbmuxd of this host" \
  "$(doctor_run_macos)"
echo "127.0.0.1:5037" >> "${WORK}/net/closed"
reset_calls
doctor_run_macos > /dev/null
check_contains "a port the user of the deploy does not reach is not tried" "for p in 2222; do nc -z" "$(cat "${WORK}/calls.log")"
sed -i.bak '/^127.0.0.1:5037$/d' "${WORK}/net/closed" && rm -f "${WORK}/net/closed.bak"
touch "${WORK}/sim_noexec"
check_contains "a key that runs no command is reported" "the firewall of the simulators is not checked: the ssh key of the simulators runs no command" \
  "$(doctor_run_macos)"
rm -f "${WORK}/sim_noexec" "${WORK}/sim_reach"
echo "SIMULATOR_USER: $(whoami)" >> "$vars"
check_contains "the simulators as the user of the deploy are a warning" \
  "the simulators run as the user of the deploy $(whoami): their apps under test read the secrets of this host" "$(doctor_run_macos)"
sed -i.bak '/^SIMULATOR_USER:/d' "$vars" && rm -f "${vars}.bak"
check_not_contains "Linux: no check of the simulators" "iOS simulators" "$(doctor_run)"
printf '%s\n' "id=emu1|os=android|name=Emu|location=loc|appium_port=7471|adb_port=7472|min_port=7475|max_port=7480|connection=android-sim|wda_file=/dev/null|wda_bundleid=x|address=host:5557|wda_port=|mjpeg_port=|connect_port=" > "${WORK}/devices.txt"
check_contains "macOS: Docker Desktop hides the address of the users from the allowlist" \
  "Docker Desktop shows its own address to the device containers instead of the users" "$(doctor_run_macos)"
echo "STF_CONNECT_ALLOW: 192.168.65.1" >> "$vars"
check_not_contains "macOS: with STF_CONNECT_ALLOW" "Docker Desktop shows its own address" "$(doctor_run_macos)"
sed -i.bak '/^STF_CONNECT_ALLOW:/d' "$vars" && rm -f "${vars}.bak"
rm -f "${WORK}/devices.txt" "${WORK}/simulators.json" "${WORK}/users" "${WORK}/bin/ssh" "${WORK}/bin/id" "${WORK}/sim-firewall"

finish
