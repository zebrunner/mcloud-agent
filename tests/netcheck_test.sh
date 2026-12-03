#!/bin/bash
# Tests of patch/netcheck.py scope: the private networks a node may talk to MCloud in without the WireGuard tunnel (the
# deploy and doctor, README.md#wireguard-tunnel); addresses only, no name but localhost and a name of .invalid
source "$(dirname "$0")/lib.sh"
require_cmd python3
cd "$REPO" || exit 1

# scope <host>...: the output and the status of patch/netcheck.py scope
scope() {
  python3 patch/netcheck.py scope "$@" 2>&1
  echo "status $?"
}

section "private networks"
for address in 10.1.2.3 172.16.0.1 172.31.255.254 192.168.1.5 100.64.0.1 100.127.255.254 127.0.0.1 169.254.1.1 ::1 \
  fe80::1 fd12:3456::1 fc00::1 ::ffff:192.168.1.5; do
  check "${address} is private" "${address} private
status 0" "$(scope "$address")"
done
check "localhost is private" "localhost private
status 0" "$(scope localhost)"
check "every host is private" "10.1.2.3 private
192.168.1.5 private
status 0" "$(scope 10.1.2.3 192.168.1.5)"

section "public networks"
# the documentation ranges are public here, while Python counts them as private
for address in 1.2.3.4 172.32.0.1 100.128.0.1 192.0.2.10 198.51.100.10 203.0.113.10 2001:db8::1 ::ffff:1.2.3.4; do
  check "${address} is public" "${address} public ${address}
status 1" "$(scope "$address")"
done
check "one public host of several fails" "10.1.2.3 private
1.2.3.4 public 1.2.3.4
status 1" "$(scope 10.1.2.3 1.2.3.4)"
check "a name that is not resolved fails" "mcloud.invalid unresolved
status 1" "$(scope mcloud.invalid)"
check "an empty host fails" " unresolved
status 1" "$(scope '')"

finish
