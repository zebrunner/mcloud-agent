#!/bin/bash
# The setup of the tests of ./zebrunner.sh doctor (tests/zebrunner_doctor*_test.sh) over tests/zebrunner_lib.sh, sourced
# after tests/lib.sh: the host the sections of tests/zebrunner_test.sh before doctor leave, set up and enrolled by
# join with the WireGuard tunnel (vars.wireguard) and without it (vars.joined, config/settings.yml), a fake network, a
# fake certificate of MCloud, docker of no container and doctor_run. Keep it compatible with the macOS system bash 3.2.
# shellcheck disable=SC2034
# shellcheck source=zebrunner_lib.sh
source "${REPO}/tests/zebrunner_lib.sh"

# setup, the launch agents of macOS deployed, then join with and without the tunnel
output="$(OS=Linux zbr "" setup)" || {
  echo "$output"
  exit 1
}
mkdir -p "${WORK}/home/Library/LaunchAgents"
touch "${WORK}/home/Library/LaunchAgents/ZebrunnerDevicesListener.plist" "${WORK}/home/Library/LaunchAgents/ZebrunnerUsbmuxd.plist"
fake_mcloud
cp "${AGENT}/config/settings.yml.original" "$vars"
echo 200 > "${WORK}/mcloud/enroll_code"
enroll_answer "$node_token" 192.168.77.2 > "${WORK}/mcloud/enroll_answer"
output="$(OS=Linux zbr "${join_string}\n" join)" || {
  echo "$output"
  exit 1
}
cp "$vars" "${WORK}/vars.joined"
enroll_answer_wg 10.234.0.2 10.234.0.1 10.234.0.0/24 > "${WORK}/mcloud/enroll_answer"
output="$(OS=Linux zbr "${join_string}\n" join)" || {
  echo "$output"
  exit 1
}
cp "$vars" "${WORK}/vars.wireguard"
enroll_answer "$node_token" 192.168.77.2 > "${WORK}/mcloud/enroll_answer"
rm -f "${vars}".bak-join-*
reset_calls

# a fake network of ${WORK}/net: `hosts` (<name> <address>), `closed` (<host>:<port>), `local` and `source` (addresses)
mkdir -p "${WORK}/net"
cp "${AGENT}/patch/netcheck.py" "${WORK}/netcheck.py"
cat > "${AGENT}/patch/netcheck.py" << 'PYTHON'
import ipaddress
import os
import sys

net = os.path.join(os.environ["STUB_DIR"], "net")


def lines(name):
    path = os.path.join(net, name)
    return open(path).read().split("\n") if os.path.exists(path) else []


def address(host):
    try:
        return str(ipaddress.ip_address(host))
    except ValueError:
        return next((line.split()[1] for line in lines("hosts") if line.split()[:1] == [host]), "")


command, args = sys.argv[1], sys.argv[2:]
if command == "resolve":
    print(address(args[0]))
    sys.exit(0 if address(args[0]) else 1)
if command == "tcp":
    if "%s:%s" % (args[0], args[1]) in lines("closed"):
        print("Connection refused", file=sys.stderr)
        sys.exit(1)
elif command == "source":
    print(lines("source")[0])
elif command == "local":
    sys.exit(0 if args[0] in lines("local") else 1)
elif command == "kind":
    ip = ipaddress.ip_address(args[0])
    print("loopback" if ip.is_loopback else "private" if ip.is_private else "public")
elif command == "scope":
    # the addresses of `public` are public
    private = True
    for host in args:
        found = address(host) if host else ""
        if not found:
            print(host + " unresolved")
            private = False
        elif found in lines("public") or not ipaddress.ip_address(found).is_private:
            print(host + " public " + found)
            private = False
        else:
            print(host + " private")
    sys.exit(0 if private else 1)
PYTHON
# the certificate of MCloud: ${WORK}/net/tls is "pinned" (a self-signed one of the pin) or "fail <reason>", a public CA
# without it
cp "${AGENT}/patch/tlstrust.py" "${WORK}/tlstrust.py"
cat > "${AGENT}/patch/tlstrust.py" << 'PYTHON'
import os
import sys

path = os.path.join(os.environ["STUB_DIR"], "net", "tls")
state = open(path).read().strip() if os.path.exists(path) else ""
with open(os.path.join(os.environ["STUB_DIR"], "tls-args"), "a") as log:
    log.write(" ".join(sys.argv[1:]) + "\n")
if state == "pinned":
    print("-----BEGIN CERTIFICATE-----")
elif state.startswith("fail "):
    print(state[5:], file=sys.stderr)
    sys.exit(1)
PYTHON
cp "${WORK}/bin/docker" "${WORK}/docker"
# docker of no container (inspect fails) and no device; `ps` prints ${WORK}/docker-ps (<name> <state>), `logs <options...>
# <container>` the log ${WORK}/docker-logs/<container>
# the stub body is expanded when the stub runs
# shellcheck disable=SC2016
stub docker '[[ "$1" == "inspect" ]] && exit 1
[[ "$1" == "ps" ]] && cat "${STUB_DIR}/docker-ps" 2> /dev/null
[[ "$1" == "logs" ]] && cat "${STUB_DIR}/docker-logs/${*: -1}" 2> /dev/null
exit 0'
echo "farm.example.com 192.168.88.2" > "${WORK}/net/hosts"
echo "192.168.77.2" > "${WORK}/net/local"
echo "192.168.77.2" > "${WORK}/net/source"
: > "${WORK}/net/closed"
# the answer of MCloud about this host: a bound present device and an unbound absent one
self_answer() {
  printf '{"label":"host-2","address":"%s","status":"active","devices":[' "$1"
  printf '{"serial":"R28M1384YQY","platform":"android","present":true,"bound":true},'
  printf '{"serial":"emu1","platform":"android","present":false,"bound":false}]}'
}
self_answer 192.168.77.2 > "${WORK}/mcloud/self_answer"
echo 200 > "${WORK}/mcloud/self_code"
# doctor_run: ./zebrunner.sh doctor of a Linux host without the deployed files
doctor_run() {
  printf '' | env -i HOME="${WORK}/home" PATH="${WORK}/bin:/usr/bin:/bin:/usr/sbin:/sbin" TERM=dumb STUB_DIR="$WORK" \
    FAKE_UNAME=Linux DOCTOR_FARM="${WORK}/farm" DOCTOR_FARM_ENV="${WORK}/farm.env" DOCTOR_DEVICES="${WORK}/devices.txt" \
    DOCTOR_WG_SERVICE="${WORK}/wg-service" ZEBRUNNER_PYTHON="$YAML_PYTHON" USB_STATS_KERNEL_LOG="${WORK}/kernel.log" USB_STATS_DOCKER_LOG="${WORK}/docker.log" \
    USB_STATS_SYSFS="${WORK}/sysfs" USB_MAP_SYSFS="${WORK}/usb-sysfs" /bin/bash "${AGENT}/zebrunner.sh" doctor 2>&1 | unwrap
  return "${PIPESTATUS[1]}"
}
# the kernel log of the USB stability (patch/usb_stats.py): no disconnection
: > "${WORK}/kernel.log"
# the USB tree of sysfs (patch/usb_map.py): a root hub
mkdir -p "${WORK}/usb-sysfs/usb1"
echo 09 > "${WORK}/usb-sysfs/usb1/bDeviceClass"
echo 4 > "${WORK}/usb-sysfs/usb1/maxchild"
: > "${WORK}/docker.log"
rm -f "${WORK}/farm" "${WORK}/devices.txt"
cp "${WORK}/vars.joined" "$vars"
chmod 600 "$vars"
