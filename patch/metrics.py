#!/usr/bin/env python3
"""The Prometheus metrics of the devices of this host (README.md#metrics): their containers, USB and kernel log.

metrics.py [--address ADDRESS] [--port PORT] [--devices FILE]

METRICS_TOKEN of the environment is the token a scrape sends as Bearer (required). Between the scrapes only the events
of docker (the exits and the OOM kills of the containers of the devices) and, on Linux, the kernel log (the USB
disconnections) are read: both wait on a socket or a pipe and cost nothing while nothing happens. A scrape reads the
devices list, one list of the containers of the docker API, the cgroups of the running containers and the device nodes
of udev (Linux) or the USB devices of ioreg (macOS). The counters of every device start at 0 (a series that starts
with its first event loses it in the increase() of Prometheus). The status is 0 for an invalid configuration: systemd
and launchd start again an exporter that failed only, and no restart fixes it.
The standard library only, Python 3.8+.

The tests give the paths with METRICS_DOCKER_SOCKET, METRICS_CGROUP_ROOT, METRICS_DEV_DIR, METRICS_SYSFS,
METRICS_IOREG_COMMAND and METRICS_KERNEL_LOG_COMMAND instead of the ones of the host, and the OS with METRICS_OS.
"""

import argparse
import contextlib
import hmac
import http.client
import http.server
import json
import os
import platform
import re
import resource
import socket
import subprocess
import sys
import threading
import time
import urllib.parse

ROLES = ("connector", "stf", "appium", "uploader")
HEALTH = re.compile(r"\((healthy|unhealthy|health: starting)\)")
# the kernel log (journalctl -o cat): the serial of the device of a port at its connection, the disconnection of a port
SERIAL = re.compile(r"^usb (\d+-[\d.]+): SerialNumber: (\S+)")
DISCONNECT = re.compile(r"^\S+ (\d+-[\d.]+): USB disconnect")
EXIT_CODE = re.compile(r"^[0-9]{1,3}$")
# the tests take the code of either OS with METRICS_OS (linux or darwin)
LINUX = (os.environ.get("METRICS_OS") or platform.system()).lower() == "linux"
# the docker API is answered in this time or the scrape goes on without it
DOCKER_TIMEOUT = 5
# a reader of the events of docker or of the kernel log that stopped starts again after it, s
RETRY = 30


def log(message):
    print("metrics: " + message, file=sys.stderr, flush=True)


def escape(value):
    return str(value).replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")


def labels(**values):
    return ",".join(f'{name}="{escape(value)}"' for name, value in values.items())


def number(value):
    return str(int(value)) if float(value).is_integer() else repr(float(value))


def plain_serial(value):
    """The serial of a device as the kernel names it: an iOS udid without its dash, upper case."""
    return value.replace("-", "").upper()


#### Devices


def load_devices(path):
    """The devices of mcloud-devices.txt (zebrunner-farm): the key=value fields of a device per line."""
    devices = []
    try:
        with open(path, encoding="utf-8") as listing:
            for line in listing:
                line = line.strip()
                if not line or line.startswith("#"):
                    continue
                fields = dict(field.split("=", 1) for field in line.split("|") if "=" in field)
                if fields.get("id") and fields.get("name"):
                    devices.append(
                        {
                            "udid": fields["id"],
                            "device": fields["name"],
                            "platform": fields.get("os", "").upper(),
                            "connection": fields.get("connection") or "usb",
                        }
                    )
    except OSError as error:
        log(f"the devices list {path} is not readable: {error}")
    return devices


#### Docker


class UnixConnection(http.client.HTTPConnection):
    def __init__(self, path, timeout):
        super().__init__("localhost", timeout=timeout)
        self.path = path

    def connect(self):
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.settimeout(self.timeout)
        self.sock.connect(self.path)


def docker_socket():
    path = os.environ.get("METRICS_DOCKER_SOCKET")
    if path:
        return path
    host = os.environ.get("DOCKER_HOST", "")
    if host.startswith("unix://"):
        return host[len("unix://") :]
    desktop = os.path.expanduser("~/.docker/run/docker.sock")
    if not LINUX and os.path.exists(desktop):
        return desktop
    return "/var/run/docker.sock"


def docker_get(path, timeout=DOCKER_TIMEOUT):
    connection = UnixConnection(docker_socket(), timeout)
    connection.request("GET", path)
    return connection, connection.getresponse()


def device_containers():
    """The containers of the devices (device-<name>-<udid>-<role>): name -> (id, state, health); None without docker."""
    query = urllib.parse.urlencode({"all": "1", "filters": json.dumps({"name": ["^/device-"]})})
    try:
        connection, response = docker_get("/containers/json?" + query)
        try:
            if response.status != 200:
                raise OSError(f"HTTP {response.status}")
            listed = json.loads(response.read())
        finally:
            connection.close()
    except (OSError, ValueError, http.client.HTTPException) as error:
        log(f"the containers are not listed by docker: {error}")
        return None
    containers = {}
    for container in listed:
        for name in container.get("Names") or []:
            name = name.lstrip("/")
            if name.startswith("device-"):
                health = HEALTH.search(container.get("Status") or "")
                containers[name] = (
                    container.get("Id", ""),
                    container.get("State", ""),
                    health.group(1).replace("health: ", "") if health else None,
                )
    return containers


def cgroup_usage(container_id):
    """CPU seconds and memory bytes of a running container from its cgroup (Linux), (None, None) without them."""
    root = os.environ.get("METRICS_CGROUP_ROOT", "/sys/fs/cgroup")
    # cgroup v2 with the systemd driver of docker, or with cgroupfs
    for folder in (
        os.path.join(root, "system.slice", f"docker-{container_id}.scope"),
        os.path.join(root, "docker", container_id),
    ):
        try:
            with open(os.path.join(folder, "cpu.stat"), encoding="ascii") as stat:
                usec = next((int(line.split()[1]) for line in stat if line.startswith("usage_usec ")), None)
            with open(os.path.join(folder, "memory.current"), encoding="ascii") as memory:
                current = int(memory.read().strip())
            return (None if usec is None else usec / 1e6), current
        except (OSError, ValueError):
            continue
    # cgroup v1
    try:
        with open(os.path.join(root, "cpuacct", "docker", container_id, "cpuacct.usage"), encoding="ascii") as usage:
            cpu = int(usage.read().strip()) / 1e9
        with open(
            os.path.join(root, "memory", "docker", container_id, "memory.usage_in_bytes"), encoding="ascii"
        ) as memory:
            return cpu, int(memory.read().strip())
    except (OSError, ValueError):
        return None, None


#### Readers of the events


class Counters:
    """The counters of the readers, shared with the scrapes."""

    def __init__(self):
        self.lock = threading.Lock()
        # container name -> exits; -> the code of its last exit
        self.exits = {}
        self.exit_codes = {}
        # container name -> OOM kills
        self.ooms = {}
        # plain serial -> disconnections; all of the ports
        self.disconnects = {}
        self.all_disconnects = 0
        self.events_up = 0
        self.kernel_up = 0


def read_events(counters):
    """The exits and the OOM kills of the containers of the devices, from the events of docker; runs for ever."""
    query = urllib.parse.urlencode({"filters": json.dumps({"type": ["container"], "event": ["die", "oom"]})})
    while True:
        try:
            # no timeout: the stream waits for the next event
            connection, response = docker_get("/events?" + query, timeout=None)
            try:
                if response.status != 200:
                    raise OSError(f"HTTP {response.status}")
                with counters.lock:
                    counters.events_up = 1
                while True:
                    line = response.readline()
                    if not line:
                        break
                    count_event(counters, json.loads(line))
            finally:
                connection.close()
        except (OSError, ValueError, http.client.HTTPException) as error:
            log(f"the events of docker are not read: {error}")
        with counters.lock:
            counters.events_up = 0
        time.sleep(RETRY)


def count_event(counters, event):
    attributes = (event.get("Actor") or {}).get("Attributes") or {}
    name = attributes.get("name", "")
    if not name.startswith("device-"):
        return
    with counters.lock:
        if event.get("Action") == "oom":
            counters.ooms[name] = counters.ooms.get(name, 0) + 1
        elif event.get("Action") == "die":
            counters.exits[name] = counters.exits.get(name, 0) + 1
            code = attributes.get("exitCode", "")
            if EXIT_CODE.match(code):
                counters.exit_codes[name] = int(code)


def usb_serials():
    """The serials of the USB devices plugged in now by their port (sysfs), for the disconnections of the kernel log."""
    sysfs = os.environ.get("METRICS_SYSFS", "/sys/bus/usb/devices")
    serials = {}
    try:
        ports = os.listdir(sysfs)
    except OSError:
        return serials
    for port in ports:
        try:
            with open(os.path.join(sysfs, port, "serial"), encoding="utf-8", errors="replace") as serial:
                serials[port] = serial.read().strip()
        except OSError:
            continue
    return serials


def read_kernel_log(counters):
    """The USB disconnections of the devices from the kernel log (Linux); runs for ever."""
    command = os.environ.get("METRICS_KERNEL_LOG_COMMAND")
    command = command.split() if command else ["journalctl", "-k", "-f", "-n", "0", "-o", "cat", "--no-pager"]
    while True:
        ports = usb_serials()
        try:
            process = subprocess.Popen(
                command, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, errors="replace"
            )
        except OSError as error:
            log(f"the kernel log is not read: {error}")
            time.sleep(RETRY)
            continue
        with counters.lock:
            counters.kernel_up = 1
        for line in process.stdout:
            match = SERIAL.match(line)
            if match:
                ports[match.group(1)] = match.group(2)
                continue
            match = DISCONNECT.match(line)
            if match:
                serial = plain_serial(ports.get(match.group(1), ""))
                with counters.lock:
                    counters.all_disconnects += 1
                    if serial:
                        counters.disconnects[serial] = counters.disconnects.get(serial, 0) + 1
        process.wait()
        with counters.lock:
            counters.kernel_up = 0
        log(f"the kernel log stopped (status {process.returncode}): {process.stderr.read().strip()[:200]}")
        time.sleep(RETRY)


#### USB


def usb_present(devices):
    """udid -> 1 or 0 for the USB devices: the device node of udev (Linux), the serials of ioreg (macOS)."""
    usb = [device for device in devices if device["connection"] == "usb"]
    if not usb:
        return {}
    if LINUX:
        dev = os.environ.get("METRICS_DEV_DIR", "/dev")
        return {d["udid"]: int(os.path.islink(os.path.join(dev, f"device-{d['device']}-{d['udid']}"))) for d in usb}
    command = os.environ.get("METRICS_IOREG_COMMAND")
    command = command.split() if command else ["ioreg", "-p", "IOUSB", "-w0", "-l"]
    try:
        tree = subprocess.run(command, capture_output=True, text=True, timeout=10, check=False).stdout.upper()
    except (OSError, subprocess.SubprocessError) as error:
        log(f"ioreg failed: {error}")
        return {}
    return {d["udid"]: int(plain_serial(d["udid"]) in tree) for d in usb}


#### Scrape


def process_metrics(out):
    times = os.times()
    out.append("# HELP process_cpu_seconds_total CPU time of the exporter, s.")
    out.append("# TYPE process_cpu_seconds_total counter")
    out.append(f"process_cpu_seconds_total {number(round(times.user + times.system, 2))}")
    rss = None
    try:
        with open("/proc/self/statm", encoding="ascii") as statm:
            rss = int(statm.read().split()[1]) * os.sysconf("SC_PAGE_SIZE")
    except (OSError, ValueError, IndexError):
        # the peak, in bytes on macOS
        rss = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss
    out.append("# HELP process_resident_memory_bytes Resident memory of the exporter, bytes.")
    out.append("# TYPE process_resident_memory_bytes gauge")
    out.append(f"process_resident_memory_bytes {int(rss)}")


def scrape(devices_file, counters, started):
    """The metrics in the Prometheus text format."""
    begin = time.monotonic()
    devices = load_devices(devices_file)
    containers = device_containers()
    present = usb_present(devices)
    with counters.lock:
        exits = dict(counters.exits)
        exit_codes = dict(counters.exit_codes)
        ooms = dict(counters.ooms)
        disconnects = dict(counters.disconnects)
        all_disconnects = counters.all_disconnects
        events_up = counters.events_up
        kernel_up = counters.kernel_up

    info, usb, usb_disconnects = [], [], []
    state, health, cpu, memory, exit_lines, code_lines, oom_lines = [], [], [], [], [], [], []
    for device in devices:
        device_labels = labels(udid=device["udid"], device=device["device"], platform=device["platform"])
        connection = labels(connection=device["connection"])
        info.append(f"mcloud_device_info{{{device_labels},{connection}}} 1")
        if device["udid"] in present:
            usb.append(f"mcloud_device_usb_present{{{device_labels}}} {present[device['udid']]}")
        if LINUX and device["connection"] == "usb":
            count = disconnects.get(plain_serial(device["udid"]), 0)
            usb_disconnects.append(f"mcloud_device_usb_disconnects_total{{{device_labels}}} {count}")
        prefix = f"device-{device['device']}-{device['udid']}-"
        for role in ROLES:
            name = prefix + role
            role_labels = f"{device_labels},{labels(role=role)}"
            # every role from 0: a series that starts with its first event loses it in the increase() of Prometheus
            exit_lines.append(f"mcloud_device_container_exits_total{{{role_labels}}} {exits.get(name, 0)}")
            oom_lines.append(f"mcloud_device_container_oom_kills_total{{{role_labels}}} {ooms.get(name, 0)}")
            if name in exit_codes:
                code_lines.append(f"mcloud_device_container_last_exit_code{{{role_labels}}} {exit_codes[name]}")
            if containers is None or name not in containers:
                continue
            container_id, container_state, container_health = containers[name]
            state_label = labels(state=container_state or "unknown")
            state.append(f"mcloud_device_container_state{{{role_labels},{state_label}}} 1")
            if container_health:
                health.append(f"mcloud_device_container_health{{{role_labels},{labels(health=container_health)}}} 1")
            if LINUX and container_state == "running" and container_id:
                seconds, current = cgroup_usage(container_id)
                if seconds is not None:
                    cpu.append(
                        f"mcloud_device_container_cpu_seconds_total{{{role_labels}}} {number(round(seconds, 3))}"
                    )
                if current is not None:
                    memory.append(f"mcloud_device_container_memory_bytes{{{role_labels}}} {current}")

    out = []

    def family(name, kind, help_text, lines):
        out.append(f"# HELP {name} {help_text}")
        out.append(f"# TYPE {name} {kind}")
        out.extend(lines)

    family("mcloud_device_info", "gauge", "1 for every device of the host (config/devices.yml).", info)
    family("mcloud_device_usb_present", "gauge", "1 while a USB device is plugged into the host.", usb)
    family(
        "mcloud_device_container_state", "gauge", "1 for every container of a device with its state (docker).", state
    )
    family(
        "mcloud_device_container_health", "gauge", "1 for every container of a device with its health (docker).", health
    )
    family(
        "mcloud_device_container_cpu_seconds_total", "counter", "CPU time of a running container of a device, s.", cpu
    )
    family(
        "mcloud_device_container_memory_bytes",
        "gauge",
        "Memory of a running container of a device (its cgroup), bytes.",
        memory,
    )
    family(
        "mcloud_device_container_exits_total",
        "counter",
        "Exits of a container of a device (the restarts of docker, the stops), since the exporter started.",
        exit_lines,
    )
    family(
        "mcloud_device_container_last_exit_code",
        "gauge",
        "The exit code of the last exit of a container of a device, since the exporter started.",
        code_lines,
    )
    family(
        "mcloud_device_container_oom_kills_total",
        "counter",
        "OOM kills of a container of a device, since the exporter started.",
        oom_lines,
    )
    if LINUX:
        family(
            "mcloud_device_usb_disconnects_total",
            "counter",
            "USB disconnections of a device in the kernel log, since the exporter started.",
            usb_disconnects,
        )
        family(
            "mcloud_node_usb_disconnects_total",
            "counter",
            "USB disconnections of every port in the kernel log, since the exporter started.",
            [f"mcloud_node_usb_disconnects_total {all_disconnects}"],
        )
        family(
            "mcloud_node_kernel_log_up",
            "gauge",
            "1 while the kernel log is read.",
            [f"mcloud_node_kernel_log_up {kernel_up}"],
        )
    family(
        "mcloud_node_docker_up",
        "gauge",
        "1 when docker listed the containers.",
        [f"mcloud_node_docker_up {int(containers is not None)}"],
    )
    family(
        "mcloud_node_docker_events_up",
        "gauge",
        "1 while the events of docker are read.",
        [f"mcloud_node_docker_events_up {events_up}"],
    )
    family(
        "mcloud_node_exporter_start_time_seconds",
        "gauge",
        "Start of the exporter, Unix time, s.",
        [f"mcloud_node_exporter_start_time_seconds {int(started)}"],
    )
    process_metrics(out)
    family(
        "mcloud_node_scrape_duration_seconds",
        "gauge",
        "Time of this scrape, s.",
        [f"mcloud_node_scrape_duration_seconds {number(round(time.monotonic() - begin, 4))}"],
    )
    return "\n".join(out) + "\n"


#### Server


def handler(token, devices_file, counters, started):
    expected = ("Bearer " + token).encode()

    class Handler(http.server.BaseHTTPRequestHandler):
        server_version = "mcloud-metrics"
        sys_version = ""
        # a scrape is answered in time or dropped: a client that sends nothing does not hold a thread
        timeout = 10

        def do_GET(self):  # noqa: N802 (the name of http.server)
            if urllib.parse.urlsplit(self.path).path != "/metrics":
                self.answer(404, "not found\n")
                return
            given = (self.headers.get("Authorization") or "").encode()
            if not hmac.compare_digest(given, expected):
                self.answer(401, "the metrics token as Bearer\n", {"WWW-Authenticate": 'Bearer realm="mcloud-agent"'})
                return
            self.answer(
                200,
                scrape(devices_file, counters, started),
                {"Content-Type": "text/plain; version=0.0.4; charset=utf-8"},
            )

        def answer(self, status, body, headers=None):
            data = body.encode()
            self.send_response(status)
            for name, value in (headers or {"Content-Type": "text/plain; charset=utf-8"}).items():
                self.send_header(name, value)
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def log_message(self, format, *args):  # noqa: A002 (the signature of http.server)
            # a scrape every few seconds would fill the log: the errors only
            if args and str(args[1] if len(args) > 1 else "").startswith(("4", "5")):
                log(f"{self.address_string()} {format % args}")

    return Handler


class Server(http.server.ThreadingHTTPServer):
    daemon_threads = True

    def __init__(self, address, port, handler_class):
        if ":" in address:
            self.address_family = socket.AF_INET6
        super().__init__((address, port), handler_class)


def main(args):
    parser = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    parser.add_argument("--address", default="0.0.0.0")
    parser.add_argument("--port", type=int, default=9466)
    parser.add_argument("--devices", default="/usr/local/bin/mcloud-devices.txt")
    options = parser.parse_args(args)
    token = os.environ.get("METRICS_TOKEN", "")
    if not re.match(r"^[A-Za-z0-9._~+/=-]{32,}$", token):
        log("METRICS_TOKEN is not set or not at least 32 letters, digits and ._~+/=- (README.md#metrics)")
        return 0
    counters = Counters()
    started = time.time()
    threading.Thread(target=read_events, args=(counters,), name="docker events", daemon=True).start()
    if LINUX:
        threading.Thread(target=read_kernel_log, args=(counters,), name="kernel log", daemon=True).start()
    try:
        server = Server(options.address, options.port, handler(token, options.devices, counters, started))
    except OSError as error:
        log(f"cannot listen on {options.address}:{options.port}: {error}")
        return 1
    log(f"the metrics of the devices of {options.devices} at http://{options.address}:{options.port}/metrics")
    with contextlib.suppress(KeyboardInterrupt):
        server.serve_forever()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
