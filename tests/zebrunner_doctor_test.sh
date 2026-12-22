#!/bin/bash
# ./zebrunner.sh doctor of an enrolled Linux host (tests/zebrunner_doctor_lib.sh): the enrollment in MCloud, the
# certificate of MCloud, the private network, the USB devices, the autostart, the secrets and the address of the host.
source "$(dirname "$0")/lib.sh"
# shellcheck source=zebrunner_doctor_lib.sh
source "${REPO}/tests/zebrunner_doctor_lib.sh"

section "doctor"
reset_calls
output="$(doctor_run)"
check "an enrolled host passes" "0" "$?"
check_contains "the enrollment is checked with MCloud" "this host is enrolled and active in MCloud as host-2" "$output"
check_contains "the check goes to MCLOUD_URL with the pinned key" "--pinnedpubkey|sha256//${pin}|" "$(calls curl)"
check_contains "the check URL" "https://192.168.88.2:443/api/v1/nodes/self" "$(calls curl)"
# a certificate of a public CA (MCLOUD_TLS_PUBLIC of the deploy): the CAs of the system and the name PUBLIC_IP on the
# address of MCLOUD_URL, no pin (README.md#tls-of-mcloud)
echo "MCLOUD_TLS_PUBLIC=true" > "${WORK}/farm.env"
reset_calls
check_contains "a public CA: the enrollment is checked" "this host is enrolled and active in MCloud as host-2" "$(doctor_run)"
check_contains "a public CA: the name PUBLIC_IP on the address of MCLOUD_URL with the CAs of the system" \
  "-sS|--connect-to|farm.example.com:443:192.168.88.2:443|--max-time|15|-H|@-|https://farm.example.com:443/api/v1/nodes/self|" "$(calls curl)"
check_contains "a public CA: the check URL" "https://farm.example.com:443/api/v1/nodes/self" "$(calls curl)"
check_not_contains "a public CA: no pin" "pinnedpubkey" "$(calls curl)"
check_not_contains "a public CA: never without a verification" "|-k|" "$(calls curl)"
echo 60 > "${WORK}/mcloud/self_exit"
check_contains "a public CA: a certificate the CAs of the system refuse is a problem" \
  "the certificate of MCloud https://farm.example.com:443 (on https://192.168.88.2:443) is not valid with the CAs of this host" \
  "$(doctor_run)"
rm -f "${WORK}/mcloud/self_exit" "${WORK}/farm.env"
reset_calls
check_contains "the token goes in the header on stdin" "Authorization: Bearer ${node_token}" "$(cat "${WORK}/mcloud/self_input")"
check_not_contains "the token is not in the arguments of curl" "$node_token" "$(calls curl)"
check_contains "the devices of STF are counted" "STF knows 2 devices of this host, 1 bound to it" "$output"
check_contains "an unbound device is reported" "STF refuses the device emu1 (android) of this host" "$output"
check_contains "an absent device is reported" "STF knows the device emu1 (android), it is not connected now" "$output"
check_contains "the endpoints of the server are checked" "mcloud-grid (SELENIUM_HUB_HOST): 192.168.88.2:4446 (192.168.88.2) accepts connections" "$output"
check_contains "an address of this host" "STF_PROVIDER_HOST 192.168.77.2 is an address of this host" "$output"
check_contains "without the tunnel the private network is checked" \
  "The traffic to MCloud stays in a private network (STF_PROVIDER_HOST, SELENIUM_HUB_HOST)" "$output"
check_contains "Appium registers over TLS" "Appium registers with the grid over the TLS of MCloud (https://" "$output"
echo "192.168.88.2" > "${WORK}/net/public"
output="$(doctor_run)"
check "without the tunnel a public MCloud fails" "1" "$?"
check_contains "without the tunnel a public MCloud is a problem" \
  "WG_ENABLED is false and the traffic to MCloud is not in a private network (192.168.88.2 public 192.168.88.2): the hub would reach Appium" "$output"
echo "MCLOUD_ALLOW_PLAINTEXT_NODE: true" >> "$vars"
echo "GRID_TLS: false" >> "$vars"
output="$(doctor_run)"
check_contains "MCLOUD_ALLOW_PLAINTEXT_NODE makes it a warning" \
  "MCLOUD_ALLOW_PLAINTEXT_NODE is true and the traffic to MCloud is not in a private network (192.168.88.2 public 192.168.88.2)" "$output"
check_not_contains "MCLOUD_ALLOW_PLAINTEXT_NODE: no problem of it" "the deploy refuses it" "$output"
check_contains "GRID_TLS false is a warning" "GRID_TLS is false: Appium registers with the grid on 192.168.88.2:4446 in plaintext" "$output"
rm -f "${WORK}/net/public"
cp "${WORK}/vars.joined" "$vars"
chmod 600 "$vars"
check_contains "not deployed agent" "zebrunner-farm is not deployed" "$output"
check_contains "doctor starts with the banner" "[ ZEBRUNNER ] MCloud Agent doctor" "$output"
check_contains "the checks are grouped in sections, badges without colors" "[ HOST ] ---" "$output"
check_contains "a warning tells the fix under it" $'   warn zebrunner-farm is not deployed\n     `- fix ./zebrunner.sh ansible' "$output"
check "the summary counts every status without colors" \
  "  $(grep -c '^   ok ' <<< "$output") ok, $(grep -c '^   warn ' <<< "$output") warn, 0 fail" \
  "$(grep -E '^  [0-9]+ ok, [0-9]+ warn, [0-9]+ fail$' <<< "$output")"
check_contains "the advice follows the summary" "No problems, $(grep -c '^   warn ' <<< "$output") warnings" "$output"
check "the output is plain text without a terminal" "0" "$(grep -c $'\033' <<< "$output")"
check_contains "the USB stability of a host without a flapping port" "no USB port flapped (more than 10 disconnects a day) in 7 days" "$output"
# a port that flaps on a day: a warning with the summary of patch/usb_stats.py
python3 -c 'import datetime
day = datetime.date.today() - datetime.timedelta(days=1)
print("\n".join(["%sT10:00:00+0100 host kernel: usb 1-6.4.2: SerialNumber: R28M1384YQY" % day]
    + ["%sT10:%02d:00+0100 host kernel: usb 1-6.4.2: USB disconnect, device number 5" % (day, i) for i in range(12)]))' \
  > "${WORK}/kernel.log"
usb_output="$(doctor_run)"
check "a flapping USB port is a warning, not a problem" "0" "$?"
check_contains "a flapping USB port is reported with its counts" "USB port 1-6.4.2 (unknown device R28M1384YQY): 12 disconnects in 7 days, up to 12 a day; unknown: one device on one port" "$usb_output"
check_contains "the fix of a flapping USB port" "zebrunner-farm doctor usb-stats: the details and the hint" "$usb_output"
check_contains "no USB device of the farm is missing" "every USB device of the farm is on USB" "$usb_output"
# a USB device of the farm that is not on USB: a warning with the last port of the kernel log
printf '%s\n' "id=R28M1384YQY|os=android|name=Galaxy|location=R2_A1|connection=usb" \
  "id=emu1|os=android|name=Emu|location=|connection=android-sim" > "${WORK}/devices.txt"
usb_output="$(doctor_run)"
check "a device not on USB is a warning, not a problem" "0" "$?"
check_contains "a device not on USB is reported with its last port" \
  "Galaxy (R2_A1) R28M1384YQY is not on USB (last seen $(date -d yesterday +%F 2> /dev/null || date -v-1d +%F) 10:11:00 on 1-6.4.2)" \
  "$usb_output"
check_contains "the fix of a device not on USB" "zebrunner-farm doctor usb-map shows the hubs and the free ports" "$usb_output"
check_not_contains "a simulator is not on USB" "Emu is not on USB" "$usb_output"
mkdir -p "${WORK}/usb-sysfs/1-6"
echo R28M1384YQY > "${WORK}/usb-sysfs/1-6/serial"
check_contains "a device on USB" "every USB device of the farm is on USB" "$(doctor_run)"
# the autostart (README.md#autostart): no systemctl of the test answers that mcloud-farm.service is enabled
autostart_output="$(doctor_run)"
check_contains "doctor: the autostart is off" "info autostart of the devices after a boot: off" "$autostart_output"
check_contains "doctor: AUTOSTART true without the autostart: the deploy installs it" \
  "warn AUTOSTART: true of config/settings.yml, but the autostart is not installed" "$autostart_output"
check_not_contains "doctor: AUTOSTART true: no other warning of the autostart" "the autostart is off:" "$autostart_output"
sed -i.bak 's/^AUTOSTART:.*/AUTOSTART: false/' "$vars" && rm -f "${vars}.bak"
autostart_output="$(doctor_run)"
check_contains "doctor: the autostart off: the devices nothing starts after a reboot are a warning" \
  "warn the autostart is off: after a reboot the containers of Emu stay stopped until zebrunner-farm start" "$autostart_output"
check_not_contains "doctor: the autostart off: a USB device of Linux starts by udev" "containers of Galaxy" "$autostart_output"
check_contains "doctor: the autostart off: its fix" "./zebrunner.sh autostart enable" "$autostart_output"
# the stub body is expanded when the stub runs
# shellcheck disable=SC2016
stub systemctl '[[ "$1" == "is-enabled" ]]'
autostart_output="$(doctor_run)"
check_contains "doctor: the autostart on" "info autostart of the devices after a boot: on (/etc/systemd/system/mcloud-farm.service)" "$autostart_output"
check_contains "doctor: AUTOSTART false with the autostart: the deploy removes it" \
  "warn AUTOSTART: false of config/settings.yml: the next deploy removes the autostart" "$autostart_output"
rm -f "${WORK}/bin/systemctl"
sed -i.bak 's/^AUTOSTART:.*/AUTOSTART: true/' "$vars" && rm -f "${vars}.bak"
rm -rf "${WORK}/usb-sysfs/1-6" "${WORK}/devices.txt"
: > "${WORK}/kernel.log"
rm -f "${WORK}/kernel.log"
check_contains "unreadable logs of the USB stability are a fact" "info not checked: The logs are not readable" "$(doctor_run)"
: > "${WORK}/kernel.log"
for secret in "$node_token" "$(sed -n 's/^STF_ZMQ_CURVE_SECRET_KEY: "\(.*\)"$/\1/p' "$vars")"; do
  check_not_contains "a secret is not printed" "$secret" "$output"
done

self_answer 192.168.77.9 > "${WORK}/mcloud/self_answer"
check_contains "another address of the host in MCloud is a problem" \
  "STF_PROVIDER_HOST 192.168.77.2 is not the address of this host in MCloud (192.168.77.9)" "$(doctor_run)"
self_answer 192.168.77.2 > "${WORK}/mcloud/self_answer"
echo 401 > "${WORK}/mcloud/self_code"
check_contains "an unknown token is a problem" "MCloud does not know the token of this host" "$(doctor_run)"
echo 403 > "${WORK}/mcloud/self_code"
check_contains "a revoked host is a problem" "MCloud revoked this host" "$(doctor_run)"
echo 200 > "${WORK}/mcloud/self_code"
echo 90 > "${WORK}/mcloud/self_exit"
check_contains "another TLS key of MCloud is a problem" "the TLS key of MCloud https://192.168.88.2:443 is not the pinned one" "$(doctor_run)"
rm -f "${WORK}/mcloud/self_exit"

# the public address of a NAT as the address of the host while MCloud is in its network
sed -i.bak 's/^STF_PROVIDER_HOST:.*/STF_PROVIDER_HOST: "1.2.3.4"/' "$vars" && rm -f "${vars}.bak"
self_answer 1.2.3.4 > "${WORK}/mcloud/self_answer"
output="$(doctor_run)"
check "a broken agent fails" "1" "$?"
# the NAT and the plain traffic of a public address of the host without the tunnel
check "the summary counts the problems" "  $(grep -c '^   ok ' <<< "$output") ok, $(grep -c '^   warn ' <<< "$output") warn, 2 fail" \
  "$(grep -E '^  [0-9]+ ok, [0-9]+ warn, [0-9]+ fail$' <<< "$output")"
check_contains "the advice of the problems" "2 problems and" "$output"
check_contains "a public address of the host without the tunnel is a problem" "(1.2.3.4 public 1.2.3.4)" "$output"
check_contains "the public address of a NAT in the network of the server is a problem" \
  "STF_PROVIDER_HOST 1.2.3.4 (1.2.3.4) is a public address of a NAT" "$output"
check_contains "a new invite with the address of this host in that network is the fix" \
  "a new invite of this host with the address 192.168.77.2 (./zebrunner.sh node-invite <label> 192.168.77.2 of mcloud)" "$output"
cp "${WORK}/vars.joined" "$vars"
chmod 600 "$vars"
self_answer 192.168.77.2 > "${WORK}/mcloud/self_answer"

finish
