#!/bin/bash
# zebrunner-farm of both roles (tests/farm_lib.sh): the pair watchdog (README.md#pair-watchdog), the iOS devices whose
# lockdown refuses the pair record of the host. `docker exec` runs the script of the connector on this machine with a
# stubbed go-ios.
source "$(dirname "$0")/lib.sh"
# shellcheck source=farm_lib.sh
source "${REPO}/tests/farm_lib.sh"

PASSWORD="pw-s3cret'x"
printf 'the identity\n' > "${WORK}/supervision.p12"
for role in devices mac-devices; do
  sed -i.bak -e "s|^MDM_SUPERVISION_P12=.*|MDM_SUPERVISION_P12=${WORK}/supervision.p12|" \
    -e "s|^MDM_SUPERVISION_P12_PASSWORD=.*|MDM_SUPERVISION_P12_PASSWORD='pw-s3cret'\\\\''x'|" "${WORK}/farm-${role}.env"
  sed "s|^MDM_SUPERVISION_P12=.*|MDM_SUPERVISION_P12=|" "${WORK}/farm-${role}.env" > "${WORK}/farm-${role}-none.env"
done

# docker exec: `cat` of the file of a refused lockdown answers ${STUB_DIR}/refused/<container>; `exec -i` runs the
# script of the connector here with go-ios of ${STUB_DIR}/container and the variables of its --env NAME only, its stdin
# and its arguments; the arguments of every exec go to ${STUB_DIR}/exec.log. The other commands: the docker of farm_lib.sh
mv "${WORK}/bin/docker" "${WORK}/bin/docker-farm"
cat > "${WORK}/bin/docker" << 'EOF'
#!/bin/bash
[[ "$1" == "exec" ]] || exec "${STUB_DIR}/bin/docker-farm" "$@"
printf '%s\n' "$*" >> "${STUB_DIR}/exec.log"
shift
env_args=()
while [[ "$1" == -* ]]; do
  if [[ "$1" == "--env" ]]; then
    env_args+=("${2}=$(printenv "$2")")
    shift
  fi
  shift
done
name="$1"
shift
if [[ "$*" == "cat /run/mcloud/lockdown-refused" ]]; then
  cat "${STUB_DIR}/refused/${name}" 2> /dev/null
  exit
fi
mkdir -p "${STUB_DIR}/container-tmp"
env -i PATH="${STUB_DIR}/container:/usr/bin:/bin" TMPDIR="${STUB_DIR}/container-tmp" STUB_DIR="$STUB_DIR" \
  "${env_args[@]+"${env_args[@]}"}" "$@"
EOF
chmod +x "${WORK}/bin/docker"
mkdir -p "${WORK}/container"
# go-ios of the connector: records its calls, the identity of --p12file, its mode and P12_PASSWORD; pair fails with
# ${STUB_DIR}/pair_fails, info with ${STUB_DIR}/info_fails
cat > "${WORK}/container/ios" << 'EOF'
#!/bin/bash
echo "ios $*" >> "${STUB_DIR}/ios.log"
case "$1" in
  pair)
    file="${2#--p12file=}"
    cat "$file" > "${STUB_DIR}/pair_identity"
    ls -l "$file" | cut -c 1-10 > "${STUB_DIR}/pair_mode"
    printf '%s' "${P12_PASSWORD-unset}" > "${STUB_DIR}/pair_password"
    if [[ -e "${STUB_DIR}/pair_fails" ]]; then
      printf 'line 1\nline 2\nline 3\nline 4\nline 5\nfailed pairing: SupervisedDeviceNotTrusted\n' >&2
      exit 1
    fi
    echo "Successfully paired"
    ;;
  info)
    if [[ -e "${STUB_DIR}/info_fails" ]]; then
      echo "failed connecting to lockdown: InvalidHostID" >&2
      exit 1
    fi
    ;;
esac
EOF
# timeout of busybox in the connector, not on every test machine; mktemp in TMPDIR, as the one of busybox
printf '#!/bin/bash\nshift\nexec "$@"\n' > "${WORK}/container/timeout"
# the stub body is expanded when the stub runs
# shellcheck disable=SC2016
printf '#!/bin/bash\nexec /usr/bin/mktemp "${TMPDIR}/tmp.XXXXXXXX"\n' > "${WORK}/container/mktemp"
chmod +x "${WORK}/container/ios" "${WORK}/container/timeout" "${WORK}/container/mktemp"

UDID="d6afc6b3a65584ca0813eb8957c6479b9b6ebb11"
STATE="${WORK}/state/pair-watchdog"

# pair_case: the running connectors of the iOS devices (the USB iPhone, the wireless one, the proxy and the simulator),
# no refused lockdown, no state of the watchdog, no exec and no pairing of the last case
pair_case() {
  setup_case
  printf '%s running\n' "${IPHONE}-connector" device-iPhoneWiFi-bbbb2222-connector device-AppleTV-aaaa1111-connector \
    device-Sim-B1B07E76-connector > "${WORK}/docker_ps"
  rm -rf "${WORK}/refused" "${WORK}/state" "${WORK}/container-tmp" "${WORK}/pair_fails" "${WORK}/info_fails"
  mkdir -p "${WORK}/refused"
  : > "${WORK}/exec.log"
  : > "${WORK}/ios.log"
}

# watchdog <role> [<env file>]: one run of the pair watchdog
watchdog() {
  ZEBRUNNER_FARM_ENV="${2:-${WORK}/farm-${1}.env}"
  env -i HOME="${WORK}" PATH="${WORK}/bin:/usr/bin:/bin:/usr/sbin:/sbin" TERM=dumb STUB_DIR="$WORK" \
    MCLOUD_STATE_DIR="${WORK}/state" ZEBRUNNER_FARM_ENV="$ZEBRUNNER_FARM_ENV" /bin/bash "$FARM_SCRIPT" __pair-watchdog 2>&1
}

section "nothing refused"
for role in devices mac-devices; do
  pair_case
  output="$(watchdog "$role")"
  check_contains "${role}: nothing refused is one line" "No iOS device refuses the pair record of this host" "$output"
  check "${role}: one exec per running connector of a USB or wireless device: no simulator, no proxy" \
    "exec ${IPHONE}-connector cat /run/mcloud/lockdown-refused
exec device-iPhoneWiFi-bbbb2222-connector cat /run/mcloud/lockdown-refused" "$(cat "${WORK}/exec.log")"
  check "${role}: nothing is paired" "" "$(cat "${WORK}/ios.log")"
  printf '%s\n' "${IPHONE}-connector exited" "device-iPhoneWiFi-bbbb2222-connector restarting" > "${WORK}/docker_ps"
  echo InvalidHostID > "${WORK}/refused/${IPHONE}-connector"
  : > "${WORK}/exec.log"
  watchdog "$role" > /dev/null
  check "${role}: a connector that does not run is not asked" "" "$(cat "${WORK}/exec.log")"
done
check_not_contains "the watchdog is not in the help" "__pair" "$(farm devices help)"

section "Linux: paired again with the supervision identity"
pair_case
echo InvalidHostID > "${WORK}/refused/${IPHONE}-connector"
output="$(watchdog devices)"
check_contains "the device is paired again and told" \
  "warn The device 'iPhone_8_Plus' (${UDID}) forgot this host (InvalidHostID); paired again with the supervision identity" "$output"
check "go-ios pairs the device with the identity of a temporary file, then checks lockdown" "ios pair --p12file=<tmp> --udid=${UDID}
ios info --udid=${UDID}" "$(sed "s|--p12file=${WORK}/container-tmp/tmp\.[^ ]*|--p12file=<tmp>|" "${WORK}/ios.log")"
check "the identity is streamed into the connector" "the identity" "$(cat "${WORK}/pair_identity")"
check "the file of the identity is of mode 600" "-rw-------" "$(cat "${WORK}/pair_mode")"
check "the file of the identity is removed" "" "$(ls -A "${WORK}/container-tmp")"
check "go-ios gets the password in P12_PASSWORD" "$PASSWORD" "$(cat "${WORK}/pair_password")"
check "the exec takes the password from the environment of docker: --env P12_PASSWORD" "exec -i --env P12_PASSWORD ${IPHONE}-connector sh -c" \
  "$(grep -o "^exec -i --env P12_PASSWORD ${IPHONE}-connector sh -c" "${WORK}/exec.log")"
check_not_contains "the password is in no argument of docker" "s3cret" "$(cat "${WORK}/exec.log" "${WORK}/calls.log")"
check_not_contains "the password is not logged" "s3cret" "$output"
check "the time of the pairing is kept" "yes" "$([[ "$(cat "${STATE}/pair-${UDID}")" =~ ^[0-9]+$ ]] && echo yes)"
check "the wireless device is not asked again" "1" "$(grep -c 'iPhoneWiFi' "${WORK}/exec.log")"

: > "${WORK}/ios.log"
output="$(watchdog devices)"
check "within PAIR_REPAIR_INTERVAL: no second pairing" "" "$(cat "${WORK}/ios.log")"
check_contains "within PAIR_REPAIR_INTERVAL: told" \
  "The device 'iPhone_8_Plus' (${UDID}) still refuses the pair record of this host (InvalidHostID): paired" "$output"
check_contains "within PAIR_REPAIR_INTERVAL: the next try" "again after PAIR_REPAIR_INTERVAL (3600s)" "$output"

echo "$(($(date +%s) - 3601))" > "${STATE}/pair-${UDID}"
touch "${WORK}/pair_fails"
output="$(watchdog devices)"
check_contains "after PAIR_REPAIR_INTERVAL: paired again, a failure is told with the last lines of go-ios" \
  "FAIL The device 'iPhone_8_Plus' (${UDID}) refuses the pair record of this host (InvalidHostID); pairing with the supervision identity failed: line 2 line 3 line 4 line 5 failed pairing: SupervisedDeviceNotTrusted" \
  "$output"
check "a failed pairing does not check lockdown" "ios pair" "$(cut -d ' ' -f 1,2 "${WORK}/ios.log")"
check "a failed pairing removes the identity too" "" "$(ls -A "${WORK}/container-tmp")"
check "the watchdog succeeds anyway" "0" "$(
  watchdog devices > /dev/null
  echo "$?"
)"

pair_case
echo InvalidHostID > "${WORK}/refused/${IPHONE}-connector"
touch "${WORK}/info_fails"
output="$(watchdog devices)"
check_contains "lockdown refusing the new pair record is a failure" \
  "pairing with the supervision identity failed: lockdown still refuses the host: failed connecting to lockdown: InvalidHostID" "$output"

section "the hint of a person"
pair_case
echo InvalidHostID > "${WORK}/refused/${IPHONE}-connector"
output="$(watchdog devices "${WORK}/farm-devices-none.env")"
check_contains "no identity: the device is told" \
  "warn The device 'iPhone_8_Plus' (${UDID}) refuses the pair record of this host (InvalidHostID): every session fails; no supervision identity (MDM_SUPERVISION_P12 of config/settings.yml)" \
  "$output"
check_contains "no identity: the command of a person" \
  "fix P12_PASSWORD=... ios pair --p12file=<supervision.p12> --udid=${UDID} in its connector (zebrunner-farm shell iPhone_8_Plus connector), or Trust on the device when it is not supervised" \
  "$output"
check "no identity: nothing is paired" "" "$(cat "${WORK}/ios.log")$(grep -c '^exec -i' "${WORK}/exec.log" | sed 's/^0$//')"
output="$(watchdog devices "${WORK}/farm-devices-none.env")"
check_contains "no identity: told once while refused" "still refuses the pair record of this host (InvalidHostID), told before" "$output"
check_not_contains "no identity: no second hint" "fix P12_PASSWORD" "$output"
rm "${WORK}/refused/${IPHONE}-connector"
watchdog devices "${WORK}/farm-devices-none.env" > /dev/null
echo InvalidHostID > "${WORK}/refused/${IPHONE}-connector"
check_contains "no identity: a new refusal is told again" "fix P12_PASSWORD" "$(watchdog devices "${WORK}/farm-devices-none.env")"

pair_case
echo InvalidHostID > "${WORK}/refused/device-iPhoneWiFi-bbbb2222-connector"
output="$(watchdog devices)"
check_contains "a wireless device: told, it pairs over USB only" \
  "The device 'iPhoneWiFi' (bbbb2222) refuses the pair record of this host (InvalidHostID): every session fails; a wireless device is paired over USB only" \
  "$output"
check "a wireless device: nothing is paired" "" "$(cat "${WORK}/ios.log")"

pair_case
# the characters of a shell are dropped from the reason
# shellcheck disable=SC2016
printf 'Invalid$Host`ID\nsecond line\n' > "${WORK}/refused/${IPHONE}-connector"
check_contains "macOS: the identity is not used, the device is told" \
  "warn The device 'iPhone_8_Plus' (${UDID}) refuses the pair record of this host (InvalidHostID): every session fails; the pair watchdog does not pair again on macOS" \
  "$(watchdog mac-devices)"
check "macOS: nothing is paired" "" "$(cat "${WORK}/ios.log")$(grep -c '^exec -i' "${WORK}/exec.log" | sed 's/^0$//')"
check "macOS: the state is in the folder of the watchdog" "hint-${UDID}" "$(ls "$STATE")"

finish
