#!/bin/bash
# zebrunner-sim-firewall of the mac-devices role, the firewall of the iOS simulators (README.md#ios-simulators): up loads
# the rules into the anchor, makes pf.conf evaluate the anchor (once, before the filter rules of macOS), turns pf on with
# a reference of its own and denies the user the socket of usbmuxd by an ACL; uninstall removes all of it. pfctl, sysctl
# and launchctl are stubs, the files are in ${WORK}/root (SIM_FIREWALL_ROOT); the ACL is set for real (macOS).
source "$(dirname "$0")/lib.sh"
require_os Darwin
require_cmd python3
cd "$REPO" || exit 1

ROOT="${WORK}/root"
FIREWALL="${REPO}/roles/mac-devices/files/zebrunner-sim-firewall"
ANCHOR_RULES="${ROOT}/etc/pf.anchors/zebrunner.simulators"
PF_CONF="${ROOT}/etc/pf.conf"
SOCKET="${ROOT}/var/run/usbmuxd"
mkdir -p "${ROOT}/etc/pf.anchors" "${ROOT}/var/run" "${ROOT}/Library/LaunchDaemons" "${ROOT}/usr/local/bin"
# the pf.conf of macOS
cat > "${WORK}/pf.conf.macos" << 'EOF'
scrub-anchor "com.apple/*"
nat-anchor "com.apple/*"
rdr-anchor "com.apple/*"
dummynet-anchor "com.apple/*"
anchor "com.apple/*"
load anchor "com.apple" from "/etc/pf.anchors/com.apple"
EOF
cp "${WORK}/pf.conf.macos" "$PF_CONF"
echo 'block return out quick on lo0 proto tcp from any to any port 5037 user 401 flags S/SA' > "$ANCHOR_RULES"
# the socket of usbmuxd: a unix socket of root, srw-rw-rw-
python3 -c 'import socket, sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$SOCKET"
chmod 666 "$SOCKET"

# pfctl: the main ruleset is ${WORK}/main_rules (the anchors of the loaded pf.conf), pf is on with ${WORK}/pf_on;
# PFCTL_REFUSE=1 refuses a file
# the stub body is expanded when the stub runs
# shellcheck disable=SC2016
stub pfctl '(IFS="|"; echo "pfctl|$*") >> "${STUB_DIR}/calls.log"
case "$*" in
-nf*) [[ "${PFCTL_REFUSE:-0}" == 0 ]] || { echo "syntax error"; exit 1; } ;;
"-s rules") cat "${STUB_DIR}/main_rules" 2> /dev/null ;;
"-s info") [[ -f "${STUB_DIR}/pf_on" ]] && echo "Status: Enabled for 0 days 00:00:01" || echo "Status: Disabled" ;;
-E) touch "${STUB_DIR}/pf_on"; echo "pf enabled"; echo "Token : 4242" ;;
-f*) sed -n "s/^\(anchor .*\)/\1 all/p" "$2" > "${STUB_DIR}/main_rules" ;;
esac
exit 0'
# shellcheck disable=SC2016
stub sysctl 'echo "{ sec = ${BOOT:-1000}, usec = 0 } Thu Jan  1 00:00:00 1970"'
record_stub launchctl

# firewall <arguments...>: zebrunner-sim-firewall on the files of ${WORK}/root with the stubs
firewall() {
  env PATH="${WORK}/bin:${PATH}" STUB_DIR="$WORK" BOOT="${BOOT:-1000}" SIM_FIREWALL_ROOT="$ROOT" SIM_FIREWALL_USBMUXD_WAIT="${WAIT:-60}" \
    /bin/bash "$FIREWALL" "$@" 2>&1
}

# acl: the ACL entries of the socket of usbmuxd
acl() {
  # ls -le shows the ACL
  # shellcheck disable=SC2012
  ls -le "$SOCKET" | sed -n 's/^ *[0-9]*: //p'
}

section "up"
reset_calls
output="$(firewall up nobody)"
check "up passes" "0" "$?"
check_contains "the rules are loaded into the anchor" "-a|zebrunner.simulators|-f|${ANCHOR_RULES}" "$(calls pfctl)"
check "pf.conf evaluates the anchor before the filter rules of macOS" 'scrub-anchor "com.apple/*"
nat-anchor "com.apple/*"
rdr-anchor "com.apple/*"
dummynet-anchor "com.apple/*"
# >>> zebrunner-mcloud simulators
# the firewall of the iOS simulators of Zebrunner MCloud (zebrunner-sim-firewall), removed by ./zebrunner.sh shutdown
anchor "zebrunner.simulators"
# <<< zebrunner-mcloud simulators
anchor "com.apple/*"
load anchor "com.apple" from "/etc/pf.anchors/com.apple"' "$(cat "$PF_CONF")"
check_contains "pfctl checks the new pf.conf first" "-nf|${PF_CONF}.zebrunner-" "$(calls pfctl)"
check_contains "the new pf.conf is loaded" "-f|${PF_CONF}" "$(calls pfctl | grep -v '^-nf|')"
check_contains "pf is on with a reference of its own" "-E" "$(calls pfctl)"
check "the token of the reference is kept with the boot time" "1000 4242" "$(cat "${ROOT}/var/run/zebrunner-sim-firewall.token")"
check "the user is denied the socket of usbmuxd" "user:nobody deny read,write,append" "$(acl)"
check "no temporary file is left" "" "$(find "${ROOT}/etc" -name 'pf.conf.zebrunner-*')"
check_contains "it logs what it did" "zebrunner-sim-firewall: nobody is denied ${SOCKET}" "$output"

section "up again"
cp "$PF_CONF" "${WORK}/pf.conf.up"
reset_calls
firewall up nobody > /dev/null
check "up again passes" "0" "$?"
check "pf.conf is not changed" "same" "$(cmp -s "$PF_CONF" "${WORK}/pf.conf.up" && echo same)"
check "the rules are loaded again" "-a|zebrunner.simulators|-f|${ANCHOR_RULES}" "$(calls pfctl | grep '^-a|')"
check "pf.conf is not loaded again: the main ruleset evaluates the anchor" "" "$(calls pfctl | grep -E '^-n?f\|')"
check "no new reference of pf while pf is on" "" "$(calls pfctl | grep -E '^-[EX]')"
check "one ACL entry" "user:nobody deny read,write,append" "$(acl)"

section "another user of the simulators"
firewall up daemon > /dev/null
check "the entry of the earlier user is replaced" "user:daemon deny read,write,append" "$(acl)"

section "pf off"
rm -f "${WORK}/pf_on"
reset_calls
firewall up daemon > /dev/null
check "pf is turned on again, the earlier reference released" "-X|4242
-E" "$(calls pfctl | grep -E '^-[EX]')"

section "a new boot"
reset_calls
BOOT=2000 firewall up daemon > /dev/null
check "the token of an earlier boot is not released, pf is turned on" "-E" "$(calls pfctl | grep -E '^-[EX]')"
check "the token of the new boot" "2000 4242" "$(cat "${ROOT}/var/run/zebrunner-sim-firewall.token")"
rm -f "${WORK}/main_rules"
reset_calls
BOOT=2000 firewall up daemon > /dev/null
check "pf.conf is loaded when the main ruleset does not evaluate the anchor" "-f|${PF_CONF}" "$(calls pfctl | grep '^-f|')"

section "pf.conf without the anchors of macOS"
echo 'set skip on lo1' > "$PF_CONF"
firewall up daemon > /dev/null
check "the anchor is added at the end" 'set skip on lo1
# >>> zebrunner-mcloud simulators
# the firewall of the iOS simulators of Zebrunner MCloud (zebrunner-sim-firewall), removed by ./zebrunner.sh shutdown
anchor "zebrunner.simulators"
# <<< zebrunner-mcloud simulators' "$(cat "$PF_CONF")"

section "refusals"
for user in root "Sim User" ""; do
  output="$(firewall up "$user")"
  check "the user '${user}' is refused" "2" "$?"
  check_contains "with the usage" "usage: zebrunner-sim-firewall up <user of the simulators, not root>" "$output"
done
output="$(firewall start)"
check "an unknown command is refused" "2" "$?"
cp "${WORK}/pf.conf.macos" "$PF_CONF"
output="$(PFCTL_REFUSE=1 firewall up daemon)"
check "a pf.conf refused by pfctl fails" "1" "$?"
check_contains "with the reason" "pfctl refuses the new ${PF_CONF}, it is not changed: syntax error" "$output"
check "pf.conf is not changed" "same" "$(cmp -s "$PF_CONF" "${WORK}/pf.conf.macos" && echo same)"
check "no temporary file is left" "" "$(find "${ROOT}/etc" -name 'pf.conf.zebrunner-*')"
mv "$SOCKET" "${SOCKET}.moved"
output="$(WAIT=0 firewall up daemon)"
check "no socket of usbmuxd fails (KeepAlive of the launch daemon tries again)" "1" "$?"
check_contains "with the reason" "the socket ${SOCKET} of usbmuxd does not exist" "$output"
mv "${SOCKET}.moved" "$SOCKET"
mv "$ANCHOR_RULES" "${ANCHOR_RULES}.moved"
output="$(firewall up daemon)"
check "no rules fail" "1" "$?"
check_contains "with the fix" "the rules ${ANCHOR_RULES} do not exist: ./zebrunner.sh ansible deploys them" "$output"
mv "${ANCHOR_RULES}.moved" "$ANCHOR_RULES"

section "uninstall"
firewall up daemon > /dev/null
touch "${ROOT}/Library/LaunchDaemons/com.zebrunner.sim-firewall.plist"
cp "$FIREWALL" "${ROOT}/usr/local/bin/zebrunner-sim-firewall"
reset_calls
firewall uninstall > /dev/null
check "uninstall passes" "0" "$?"
check "the launch daemon is unloaded" "bootout|system/com.zebrunner.sim-firewall" "$(calls launchctl)"
check_contains "the rules of the anchor are flushed" "-a|zebrunner.simulators|-F|all" "$(calls pfctl)"
check "pf.conf is the one of macOS again" "same" "$(cmp -s "$PF_CONF" "${WORK}/pf.conf.macos" && echo same)"
check_contains "and loaded" "-f|${PF_CONF}" "$(calls pfctl | grep -v '^-nf|')"
check_contains "the reference of pf is released" "-X|4242" "$(calls pfctl)"
check "the ACL is removed" "" "$(acl)"
check "the files are removed" "" "$(find "${ROOT}/etc/pf.anchors" "${ROOT}/Library" "${ROOT}/usr" "${ROOT}/var/run" -type f)"
reset_calls
firewall uninstall > /dev/null
check "uninstall again passes" "0" "$?"
check "pf.conf is not loaded again" "" "$(calls pfctl | grep -E '^-n?f\|')"

finish
