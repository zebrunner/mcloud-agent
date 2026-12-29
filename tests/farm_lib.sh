#!/bin/bash
# The setup of the tests of zebrunner-farm of both roles with the devices of the deploy (tests/farm_test.sh and the
# farm_*_test.sh sourcing this file), sourced after tests/lib.sh: zebrunner-farm runs with stubbed docker, lsusb/ioreg and
# launchctl in a udev/launchd-like empty environment (farm). Keep it compatible with the macOS system bash 3.2.
# shellcheck disable=SC2034
require_cmd ansible

# the devices list of the deploy: the fields key=value separated by '|'
cat > "${WORK}/devices.txt" << 'EOF'
id=R28M1384YQY|os=android|name=Galaxy|location=loc|appium_port=7421|adb_port=7422|min_port=7425|max_port=7430|connection=usb|wda_file=/dev/null|wda_bundleid=x|address=|wda_port=|mjpeg_port=|connect_port=
id=192.168.1.50|os=android|name=WiFi|location=loc|appium_port=7431|adb_port=7432|min_port=7435|max_port=7440|connection=wireless|wda_file=/dev/null|wda_bundleid=x|address=|wda_port=|mjpeg_port=|connect_port=
id=d6afc6b3a65584ca0813eb8957c6479b9b6ebb11|os=ios|name=iPhone_8_Plus|location=loc|appium_port=7441|adb_port=7442|min_port=7445|max_port=7450|connection=usb|wda_file=/dev/null|wda_bundleid=com.facebook.WebDriverAgentRunner.xctrunner|address=|wda_port=|mjpeg_port=|connect_port=
id=aaaa1111|os=ios|name=AppleTV|location=loc|appium_port=7451|adb_port=7452|min_port=7455|max_port=7460|connection=proxy|wda_file=/dev/null|wda_bundleid=com.facebook.WebDriverAgentRunner.xctrunner|address=10.0.0.5|wda_port=8100|mjpeg_port=|connect_port=
id=bbbb2222|os=ios|name=iPhoneWiFi|location=loc|appium_port=7461|adb_port=7462|min_port=7465|max_port=7470|connection=wireless|wda_file=/dev/null|wda_bundleid=com.facebook.WebDriverAgentRunner.xctrunner|address=192.168.1.60|wda_port=|mjpeg_port=|connect_port=
id=emu1|os=android|name=Emu|location=loc|appium_port=7471|adb_port=7472|min_port=7475|max_port=7480|connection=android-sim|wda_file=/dev/null|wda_bundleid=x|address=host.docker.internal:5557|wda_port=|mjpeg_port=|connect_port=
id=B1B07E76|os=ios|name=Sim|location=loc|appium_port=7481|adb_port=7482|min_port=7485|max_port=7490|connection=ios-sim|wda_file=/tmp/wda-sim.zip|wda_bundleid=com.facebook.WebDriverAgentRunner.xctrunner|address=|wda_port=8110|mjpeg_port=|connect_port=
EOF
IPHONE="device-iPhone_8_Plus-d6afc6b3a65584ca0813eb8957c6479b9b6ebb11"

# docker: records the calls, prints ${STUB_DIR}/docker_ps for `ps`, fails `run` of a container
# ending with $DOCKER_FAIL_RUN and `stop` of one ending with $DOCKER_FAIL_STOP, has no network with $DOCKER_NO_NETWORK
# and returns $DOCKER_STARTED_AT/$DOCKER_FINISHED_AT for `inspect` (the error of a container: ${STUB_DIR}/docker_errors,
# `<name> <error>`), the lines of ${STUB_DIR}/docker_logs `<name> <line>` for `logs` and of ${STUB_DIR}/docker_exec
# `<name> <output>` for `exec <name> ...`; the variables of
# `run -e NAME` (no value: docker takes it from its environment) as it sees them go to ${STUB_DIR}/run_env.log,
# `<container>|NAME=value|...|`, a NAME missing from its environment is not there
cat > "${WORK}/bin/docker" << 'EOF'
#!/bin/bash
(IFS='|'; echo "docker|$*") >> "${STUB_DIR}/calls.log"
case "$1" in
  ps) cat "${STUB_DIR}/docker_ps" 2> /dev/null ;;
  run)
    name=""
    prev=""
    env_line=""
    for arg in "$@"; do
      [[ "$prev" == "--name" ]] && name="$arg"
      if [[ "$prev" == "-e" && "$arg" != *=* ]] && value="$(printenv "$arg")"; then
        env_line+="${arg}=${value}|"
      fi
      prev="$arg"
    done
    echo "${name}|${env_line}" >> "${STUB_DIR}/run_env.log"
    if [[ -n "$DOCKER_FAIL_RUN" && "$name" == *"$DOCKER_FAIL_RUN" ]]; then
      echo "docker: simulated failure" >&2
      exit 125
    fi
    echo "id-${name}"
    ;;
  stop)
    if [[ -n "$DOCKER_FAIL_STOP" && "${*: -1}" == *"$DOCKER_FAIL_STOP" ]]; then
      echo "Error response from daemon: simulated stop failure" >&2
      exit 1
    fi
    ;;
  network)
    [[ "$2" != "inspect" || -z "$DOCKER_NO_NETWORK" ]] || exit 1
    # the gateway of a network: 10.233.0.1
    [[ "$2 $3" != "inspect --format" ]] || echo "10.233.0.1 "
    ;;
  logs)
    awk -v name="${*: -1}" '$1 == name { sub(/^[^ ]+ /, ""); print }' "${STUB_DIR}/docker_logs" 2> /dev/null
    ;;
  exec)
    awk -v name="$2" '$1 == name { sub(/^[^ ]+ /, ""); print }' "${STUB_DIR}/docker_exec" 2> /dev/null
    ;;
  inspect)
    case "$*" in
      # status: the containers of docker_ps (<name> [<status>], running without it), healthy, started at
      # $DOCKER_STARTED_AT, $DOCKER_RESTARTS restarts, the exit code 1
      *'{{.Name}}|'*)
        for name in "${@:4}"; do
          line="$(awk -v name="$name" '$1 == name { print; exit }' "${STUB_DIR}/docker_ps" 2> /dev/null)"
          [[ -n "$line" ]] || continue
          status="$(cut -s -d ' ' -f 2 <<< "$line")"
          echo "/${name}|${status:-running}|healthy|${DOCKER_STARTED_AT}|${DOCKER_RESTARTS:-0}|1"
        done
        ;;
      # status --json: the state of a container of docker_ps (<name> <status>), healthy, started 100 seconds ago
      *'{{.State.Status}}|'*)
        status="$(grep "^${*: -1} " "${STUB_DIR}/docker_ps" 2> /dev/null | cut -d ' ' -f 2)"
        [[ -n "$status" ]] || exit 1
        echo "${status}|healthy|${DOCKER_STARTED_AT}|2"
        ;;
      *'{{.State.Error}}'*)
        awk -v name="${*: -1}" '$1 == name { sub(/^[^ ]+ /, ""); print; exit }' "${STUB_DIR}/docker_errors" 2> /dev/null
        ;;
      # the connector of a connection: ${STUB_DIR}/docker_connector, `<running>|<created>|<devices in the container> `
      *'{{.State.Running}}|{{.Created}}|'*) cat "${STUB_DIR}/docker_connector" 2> /dev/null ;;
      *StartedAt*) echo "$DOCKER_STARTED_AT" ;;
      *FinishedAt*) echo "${DOCKER_FINISHED_AT:-0001-01-01T00:00:00Z}" ;;
    esac
    ;;
esac
exit 0
EOF
chmod +x "${WORK}/bin/docker"
# USB connected devices are listed in ${STUB_DIR}/usb
# the stub body is expanded when the stub runs
# shellcheck disable=SC2016
stub lsusb 'cat "${STUB_DIR}/usb" 2> /dev/null'
# the stub body is expanded when the stub runs
# shellcheck disable=SC2016
stub ioreg 'cat "${STUB_DIR}/usb" 2> /dev/null'
record_stub launchctl
# the addresses of the host: ${STUB_DIR}/addresses, as ip (Linux) and ifconfig (macOS) print them
# the stub bodies are expanded when the stubs run
# shellcheck disable=SC2016
stub ip 'sed "s|.*|2: eth0    inet &/24 scope global eth0|" "${STUB_DIR}/addresses" 2> /dev/null'
# shellcheck disable=SC2016
stub ifconfig 'sed "s|.*|    inet & netmask 0xffffff00|" "${STUB_DIR}/addresses" 2> /dev/null'

for role in devices mac-devices; do
  render_farm "$role" "${WORK}/farm-${role}.env" || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
done

# the flock of the test runner for the locks of the Linux role, also one outside the PATH of zebrunner-farm (Homebrew)
if command -v flock > /dev/null 2>&1; then
  ln -s "$(command -v flock)" "${WORK}/bin/flock"
fi

# farm <devices|mac-devices> <arguments...>: runs zebrunner-farm without the user's environment
farm() {
  local role="$1"
  shift
  env -i HOME="${WORK}" PATH="${WORK}/bin:/usr/bin:/bin:/usr/sbin:/sbin" TERM=dumb STUB_DIR="$WORK" \
    DOCKER_FAIL_RUN="${DOCKER_FAIL_RUN:-}" DOCKER_STARTED_AT="${DOCKER_STARTED_AT:-}" DOCKER_FINISHED_AT="${DOCKER_FINISHED_AT:-}" \
    DOCKER_FAIL_STOP="${DOCKER_FAIL_STOP:-}" DOCKER_NO_NETWORK="${DOCKER_NO_NETWORK:-}" DOCKER_RESTARTS="${DOCKER_RESTARTS:-}" \
    MCLOUD_LOCK_DIR="${LOCK_DIR:-$WORK}" MCLOUD_STATE_DIR="${WORK}/state" MCLOUD_LOCK_TIMEOUT="${MCLOUD_LOCK_TIMEOUT:-}" MCLOUD_FARM_INTERACTIVE="${MCLOUD_FARM_INTERACTIVE:-}" \
    MCLOUD_DEVICE_EVENT="${MCLOUD_DEVICE_EVENT:-}" MCLOUD_WHEN_FREE_POLL="${MCLOUD_WHEN_FREE_POLL:-}" ZEBRUNNER_FARM_ENV="${WORK}/farm-${role}.env" /bin/bash "$FARM_SCRIPT" "$@" 2>&1
}

# run_args <container>: arguments of the `docker run` of a container, joined by '|'
run_args() {
  calls docker | grep "^run|.*|--name|$1|"
}

# run_env <container>: the variables of the `docker run -e NAME` of a container as docker sees them, `|NAME=value|...|`
run_env() {
  grep "^$1|" "${WORK}/run_env.log" 2> /dev/null | cut -d '|' -f 2- | sed 's/^/|/'
}

# devices removed by `down`, in the order of the devices list
removed() {
  calls docker | grep '^volume|rm|' | sed 's/^volume|rm|device-//; s/-.*//' | paste -s -d ' ' -
}

# setup_case: a case without the calls, the containers, the USB devices and the docker errors, logs and exec answers of
# the last one
setup_case() {
  reset_calls
  : > "${WORK}/run_env.log"
  : > "${WORK}/docker_ps"
  : > "${WORK}/usb"
  : > "${WORK}/docker_errors"
  : > "${WORK}/docker_logs"
  : > "${WORK}/docker_exec"
  echo 192.168.1.10 > "${WORK}/addresses"
}
