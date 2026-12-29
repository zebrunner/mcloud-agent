#!/bin/bash
# Tests of patch/metrics.py (the metrics of the devices, README.md#metrics): a fake docker API on a unix socket (the
# containers and their events), the cgroups, the device nodes, sysfs, the kernel log and ioreg are fixtures of the test;
# no docker and no USB device are needed. The code of both OS runs on any OS (METRICS_OS).
source "$(dirname "$0")/lib.sh"
require_cmd python3
require_cmd curl
cd "$REPO" || exit 1

TOKEN="0123456789abcdef0123456789abcdef-token"
# a unix socket path is short: not in a long WORK of macOS
SOCKET_DIR="$(mktemp -d /tmp/metrics-test.XXXXXX)"
export METRICS_DOCKER_SOCKET="${SOCKET_DIR}/docker.sock"
export METRICS_CGROUP_ROOT="${WORK}/cgroup"
export METRICS_DEV_DIR="${WORK}/dev"
export METRICS_SYSFS="${WORK}/sysfs"
GALAXY="R3CX00000AA"
IPHONE="00008110-000A1B2C3D4E0001"
EMULATOR="emulator-5554"
GALAXY_ID="1111111111111111111111111111111111111111111111111111111111111111"
APPIUM_ID="2222222222222222222222222222222222222222222222222222222222222222"
cat > "${WORK}/devices.txt" << EOF
# the devices list of the deploy
id=${GALAXY}|os=android|name=Samsung_Galaxy_S24|location=lab-1|connection=usb
id=${IPHONE}|os=ios|name=iPhone_15|location=lab-1|connection=usb
id=${EMULATOR}|os=android|name=Emulator|connection=android-sim
EOF

PIDS=()
# cleanup: stops the exporters and the fake docker, removes the socket folder
# the EXIT trap of tests/lib.sh runs it
# shellcheck disable=SC2329
cleanup() {
  local pid
  for pid in "${PIDS[@]}"; do
    kill "$pid" 2> /dev/null
  done
  rm -rf "$SOCKET_DIR"
}

# the fake docker API: the containers of the devices and one of another tool, then the events of /events (one die with
# its code, one OOM kill, one die of another container), kept open as docker does
cat > "${WORK}/docker.py" << EOF
import http.server, json, os, socketserver, sys, time

CONTAINERS = [
    {"Id": "${GALAXY_ID}", "Names": ["/device-Samsung_Galaxy_S24-${GALAXY}-connector"], "State": "running",
     "Status": "Up 2 hours (healthy)"},
    {"Id": "${APPIUM_ID}", "Names": ["/device-Samsung_Galaxy_S24-${GALAXY}-appium"], "State": "running",
     "Status": "Up 2 hours (health: starting)"},
    {"Id": "3333", "Names": ["/device-iPhone_15-${IPHONE}-connector"], "State": "restarting", "Status": "Restarting (1) 5 seconds ago"},
    {"Id": "4444", "Names": ["/device-iPhone_15-${IPHONE}-stf"], "State": "exited", "Status": "Exited (0) 1 hour ago"},
]
EVENTS = [
    {"Type": "container", "Action": "die", "Actor": {"Attributes": {"name": "device-iPhone_15-${IPHONE}-connector", "exitCode": "1"}}},
    {"Type": "container", "Action": "die", "Actor": {"Attributes": {"name": "device-iPhone_15-${IPHONE}-connector", "exitCode": "1"}}},
    {"Type": "container", "Action": "oom", "Actor": {"Attributes": {"name": "device-Samsung_Galaxy_S24-${GALAXY}-appium"}}},
    {"Type": "container", "Action": "die", "Actor": {"Attributes": {"name": "grafana", "exitCode": "0"}}},
]

class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def address_string(self):
        return "docker"

    def log_message(self, *args):
        with open(os.environ["DOCKER_LOG"], "a") as log:
            log.write(self.path + "\n")

    def do_GET(self):
        if self.path.startswith("/containers/json"):
            body = json.dumps(CONTAINERS).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        elif self.path.startswith("/events"):
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Transfer-Encoding", "chunked")
            self.end_headers()
            for event in EVENTS:
                data = (json.dumps(event) + "\n").encode()
                self.wfile.write(b"%x\r\n%s\r\n" % (len(data), data))
                self.wfile.flush()
            time.sleep(600)
        else:
            self.send_response(404)
            self.send_header("Content-Length", "0")
            self.end_headers()

class Server(socketserver.ThreadingMixIn, socketserver.UnixStreamServer):
    daemon_threads = True

Server(sys.argv[1], Handler).serve_forever()
EOF
export DOCKER_LOG="${WORK}/docker.log"
python3 "${WORK}/docker.py" "$METRICS_DOCKER_SOCKET" > /dev/null 2> "${WORK}/docker.err" &
PIDS+=($!)

# the cgroup v2 of the connector of the Galaxy (the systemd driver of docker) and of its Appium (cgroupfs)
mkdir -p "${METRICS_CGROUP_ROOT}/system.slice/docker-${GALAXY_ID}.scope" "${METRICS_CGROUP_ROOT}/docker/${APPIUM_ID}"
printf 'usage_usec 12500000\nuser_usec 10000000\n' > "${METRICS_CGROUP_ROOT}/system.slice/docker-${GALAXY_ID}.scope/cpu.stat"
echo 104857600 > "${METRICS_CGROUP_ROOT}/system.slice/docker-${GALAXY_ID}.scope/memory.current"
printf 'usage_usec 2000000\n' > "${METRICS_CGROUP_ROOT}/docker/${APPIUM_ID}/cpu.stat"
echo 52428800 > "${METRICS_CGROUP_ROOT}/docker/${APPIUM_ID}/memory.current"
# udev made the node of the Galaxy only: the iPhone is unplugged
mkdir -p "$METRICS_DEV_DIR"
ln -s bus/usb/001/007 "${METRICS_DEV_DIR}/device-Samsung_Galaxy_S24-${GALAXY}"
# the Galaxy on the port 1-2.1 (sysfs), the iPhone known by its connection in the kernel log; the kernel log stays open
mkdir -p "${METRICS_SYSFS}/1-2.1"
echo "$GALAXY" > "${METRICS_SYSFS}/1-2.1/serial"
cat > "${WORK}/kernel.log" << EOF
usb 1-2.1: USB disconnect, device number 7
usb 1-2.1: SerialNumber: ${GALAXY}
usb 1-2.1: USB disconnect, device number 8
usb 1-4: SerialNumber: ${IPHONE//-/}
apple-mfi-fastcharge 1-4: USB disconnect, device number 9
usb 3-1: USB disconnect, device number 2
EOF
printf '#!/bin/bash\ncat "%s"\nexec sleep 600\n' "${WORK}/kernel.log" > "${WORK}/kernel-log"
chmod +x "${WORK}/kernel-log"
export METRICS_KERNEL_LOG_COMMAND="${WORK}/kernel-log"
# ioreg of macOS: the iPhone is plugged in
printf '#!/bin/bash\necho "  | +-o iPhone@01100000  <class IOUSBHostDevice>"\necho "  |     \\"USB Serial Number\\" = \\"%s\\""\n' \
  "${IPHONE//-/}" > "${WORK}/ioreg"
chmod +x "${WORK}/ioreg"
export METRICS_IOREG_COMMAND="${WORK}/ioreg"

# free_port: a free TCP port of the loopback address
free_port() {
  python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])'
}

# start_exporter <OS>: the exporter of the OS on a free port in PORT, waits for it
start_exporter() {
  PORT="$(free_port)"
  METRICS_OS="$1" METRICS_TOKEN="$TOKEN" python3 patch/metrics.py --address 127.0.0.1 --port "$PORT" \
    --devices "${WORK}/devices.txt" > /dev/null 2>> "${WORK}/exporter.log" &
  PIDS+=($!)

  for _ in $(seq 50); do
    if curl -s -o /dev/null --max-time 1 "http://127.0.0.1:${PORT}/"; then
      return 0
    fi
    sleep 0.1
  done
  return 1
}

# metrics: the metrics of the exporter with the token
metrics() {
  curl -s --max-time 10 -H "Authorization: Bearer ${TOKEN}" "http://127.0.0.1:${PORT}/metrics"
}

section "configuration"
check "no token: the status 0, no restart helps" "0" \
  "$(
    METRICS_TOKEN="" python3 patch/metrics.py --port "$(free_port)" 2> /dev/null
    echo $?
  )"
check "a short token: the status 0" "0" \
  "$(
    METRICS_TOKEN=short python3 patch/metrics.py --port "$(free_port)" 2> /dev/null
    echo $?
  )"
check_contains "the reason is logged" "METRICS_TOKEN is not set" \
  "$(METRICS_TOKEN="" python3 patch/metrics.py --port "$(free_port)" 2>&1)"

section "access"
# not run_check: its subshell would keep the exporter and its port
if start_exporter linux; then
  pass "the exporter of Linux starts"
else
  fail "the exporter of Linux starts" "no answer" "$(cat "${WORK}/exporter.log")"
  finish
fi
code() {
  curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$@"
}
check "the metrics need the token" "401 401 401" \
  "$(code "http://127.0.0.1:${PORT}/metrics") $(code -H "Authorization: Bearer wrong" "http://127.0.0.1:${PORT}/metrics") $(code -H "Authorization: ${TOKEN}" "http://127.0.0.1:${PORT}/metrics")"
check "another path is not found" "404" "$(code -H "Authorization: Bearer ${TOKEN}" "http://127.0.0.1:${PORT}/")"
check_contains "a refusal asks for a Bearer token" 'WWW-Authenticate: Bearer realm="mcloud-agent"' \
  "$(curl -s -D - -o /dev/null --max-time 10 "http://127.0.0.1:${PORT}/metrics" | tr -d '\r')"
check "the token as Bearer" "200" "$(code -H "Authorization: Bearer ${TOKEN}" "http://127.0.0.1:${PORT}/metrics")"

section "Linux"
# the readers of the events and of the kernel log run in the background: wait for them
for _ in $(seq 50); do
  out="$(metrics)"
  if [[ "$out" == *"mcloud_node_docker_events_up 1"* && "$out" == *"mcloud_node_usb_disconnects_total 4"* &&
    "$out" == *"mcloud_device_container_oom_kills_total{"* ]]; then
    break
  fi
  sleep 0.1
done
G='udid="R3CX00000AA",device="Samsung_Galaxy_S24",platform="ANDROID"'
I='udid="00008110-000A1B2C3D4E0001",device="iPhone_15",platform="IOS"'
check_contains "every device of the list" "mcloud_device_info{${G},connection=\"usb\"} 1
mcloud_device_info{${I},connection=\"usb\"} 1
mcloud_device_info{udid=\"emulator-5554\",device=\"Emulator\",platform=\"ANDROID\",connection=\"android-sim\"} 1" "$out"
check_contains "the USB devices by the device nodes of udev" "mcloud_device_usb_present{${G}} 1
mcloud_device_usb_present{${I}} 0" "$out"
check_not_contains "no USB of an emulator" 'mcloud_device_usb_present{udid="emulator-5554"' "$out"
check_contains "the state of every container of a device" "mcloud_device_container_state{${G},role=\"connector\",state=\"running\"} 1
mcloud_device_container_state{${G},role=\"appium\",state=\"running\"} 1
mcloud_device_container_state{${I},role=\"connector\",state=\"restarting\"} 1
mcloud_device_container_state{${I},role=\"stf\",state=\"exited\"} 1" "$out"
check_contains "the health of the containers with a healthcheck" "mcloud_device_container_health{${G},role=\"connector\",health=\"healthy\"} 1
mcloud_device_container_health{${G},role=\"appium\",health=\"starting\"} 1" "$out"
check_contains "the CPU of the running containers (cgroup v2 of both drivers)" "mcloud_device_container_cpu_seconds_total{${G},role=\"connector\"} 12.5
mcloud_device_container_cpu_seconds_total{${G},role=\"appium\"} 2" "$out"
check_contains "the memory of the running containers" "mcloud_device_container_memory_bytes{${G},role=\"connector\"} 104857600
mcloud_device_container_memory_bytes{${G},role=\"appium\"} 52428800" "$out"
check_not_contains "no CPU of a stopped container" "mcloud_device_container_cpu_seconds_total{${I}" "$out"
check_contains "the exits of a container, from the events of docker" \
  "mcloud_device_container_exits_total{${I},role=\"connector\"} 2" "$out"
check_contains "the code of its last exit" "mcloud_device_container_last_exit_code{${I},role=\"connector\"} 1" "$out"
check_contains "the OOM kills of a container" "mcloud_device_container_oom_kills_total{${G},role=\"appium\"} 1" "$out"
check_contains "the counters of every role of a device from 0, also without a container" \
  "mcloud_device_container_exits_total{udid=\"emulator-5554\",device=\"Emulator\",platform=\"ANDROID\",role=\"uploader\"} 0" "$out"
check_contains "the OOM kills from 0" "mcloud_device_container_oom_kills_total{${G},role=\"connector\"} 0" "$out"
check_not_contains "no exit code before an exit" "mcloud_device_container_last_exit_code{${G}" "$out"
check_not_contains "no container of another tool" "grafana" "$out"
check_contains "the USB disconnections of a device by its port and serial (sysfs, the kernel log; an iOS udid without its dash)" \
  "mcloud_device_usb_disconnects_total{${G}} 2
mcloud_device_usb_disconnects_total{${I}} 1" "$out"
check_contains "the disconnections of every port" "mcloud_node_usb_disconnects_total 4" "$out"
check_contains "docker is read" "mcloud_node_docker_up 1" "$out"
check_contains "the kernel log is read" "mcloud_node_kernel_log_up 1" "$out"
check_contains "the exporter tells its memory" "process_resident_memory_bytes " "$out"
check "the metrics are of the Prometheus text format: a HELP and a TYPE of every family" "" \
  "$(python3 -c '
import re, sys
families = {}
for line in sys.stdin.read().splitlines():
    if line.startswith("# TYPE "):
        families[line.split()[2]] = line.split()[3]
    elif line and not line.startswith("#"):
        name = re.match(r"[a-zA-Z_:][a-zA-Z0-9_:]*", line).group(0)
        if name not in families:
            print("no TYPE of " + line)
' <<< "$out")"
check "one list of the containers per scrape, no other request" "1" \
  "$(
    : > "$DOCKER_LOG"
    metrics > /dev/null
    grep -c '^/containers/json' "$DOCKER_LOG"
  )"
check "the list takes the containers of the devices only" "1" \
  "$(grep -c 'filters=.*device-' "$DOCKER_LOG")"

section "macOS"
if start_exporter darwin; then
  pass "the exporter of macOS starts"
else
  fail "the exporter of macOS starts" "no answer" "$(cat "${WORK}/exporter.log")"
fi
out="$(metrics)"
check_contains "the USB devices by ioreg (the serials without the dash)" "mcloud_device_usb_present{${G}} 0
mcloud_device_usb_present{${I}} 1" "$out"
check_not_contains "no cgroups on macOS" "mcloud_device_container_cpu_seconds_total{" "$out"
check_not_contains "no kernel log on macOS" "mcloud_node_kernel_log_up" "$out"
check_contains "the containers on macOS too" "mcloud_device_container_state{${I},role=\"stf\",state=\"exited\"} 1" "$out"

section "without docker"
kill "${PIDS[0]}" 2> /dev/null
wait "${PIDS[0]}" 2> /dev/null
rm -f "$METRICS_DOCKER_SOCKET"
out="$(metrics)"
check_contains "docker is down" "mcloud_node_docker_up 0" "$out"
check_contains "the devices are still listed" "mcloud_device_info{${G},connection=\"usb\"} 1" "$out"
check_not_contains "no state of a container" "mcloud_device_container_state{" "$out"
check_not_contains "the exporter logs no scrape, the refusals only" '" 200 ' "$(cat "${WORK}/exporter.log")"
check_contains "it logs a refusal" '"GET /metrics HTTP/1.1" 401' "$(cat "${WORK}/exporter.log")"

finish
