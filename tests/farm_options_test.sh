#!/bin/bash
# zebrunner-farm of both roles (tests/farm_lib.sh): the wireless watchdog, WDA_BIND_ADDRESS, SHARE_WDA_LOG, the memory
# limits, the remote debug port, the WireGuard tunnel, the remote connect host and the containers of a device.
source "$(dirname "$0")/lib.sh"
# shellcheck source=farm_lib.sh
source "${REPO}/tests/farm_lib.sh"

section "wireless watchdog"
for role in devices mac-devices; do
  setup_case
  output="$(farm "$role" __wireless-watchdog)"
  check_contains "${role}: no container of a wireless device: nothing to start" "No wireless device stopped by itself: nothing to start" "$output"
  check "${role}: no container of a wireless device: no docker change" "" "$(calls docker | grep -E '^(start|run)\|')"
  # iPhoneWiFi: the connector stopped by itself (DEVICE_UNAVAILABLE_TIMEOUT); WiFi: STF exited, the connector runs;
  # Emu (not wireless) exited; Galaxy (usb) exited
  printf '%s\n' "device-iPhoneWiFi-bbbb2222-connector exited" "device-iPhoneWiFi-bbbb2222-stf running" \
    "device-iPhoneWiFi-bbbb2222-appium running" "device-WiFi-192.168.1.50-connector running" \
    "device-WiFi-192.168.1.50-stf exited" "device-WiFi-192.168.1.50-appium running" \
    "device-Emu-emu1-connector exited" "device-Galaxy-R28M1384YQY-connector exited" > "${WORK}/docker_ps"
  printf '%s\n' "device-iPhoneWiFi-bbbb2222-connector [27/11/2026 10:00:00] [ERROR] Device is unavailable for 600 seconds (not more than 600 allowed, is it unpaired?). Exiting!" \
    > "${WORK}/docker_logs"
  reset_calls
  output="$(farm "$role" __wireless-watchdog)"
  check_contains "${role}: the wireless devices that stopped by themselves are told" \
    "The containers of 2 wireless devices stopped by themselves: starting them" "$output"
  check "${role}: their stopped containers are started, the running ones kept" "start|device-WiFi-192.168.1.50-stf
start|device-iPhoneWiFi-bbbb2222-connector" "$(calls docker | grep '^start|')"
  check "${role}: the other connections are not started" "" "$(calls docker | grep -E '^(start|run)\|.*(Emu|Galaxy)')"
  check "${role}: the watchdog asks nothing and succeeds" "0" "$(
    farm "$role" __wireless-watchdog > /dev/null
    echo "$?"
  )"
  # iPhoneWiFi stopped by a person (zebrunner-farm stop: SIGTERM); WiFi removed by zebrunner-farm down
  printf '%s\n' "device-iPhoneWiFi-bbbb2222-connector exited" "device-iPhoneWiFi-bbbb2222-stf exited" \
    "device-iPhoneWiFi-bbbb2222-appium exited" > "${WORK}/docker_ps"
  printf '%s\n' "device-iPhoneWiFi-bbbb2222-connector [27/11/2026 10:00:00] [WARN] Stopped. Exiting!" > "${WORK}/docker_logs"
  reset_calls
  output="$(farm "$role" __wireless-watchdog)"
  check_contains "${role}: a connector stopped on purpose is told" "iPhoneWiFi: its connector was stopped (zebrunner-farm stop, docker stop), it stays stopped" "$output"
  check_contains "${role}: nothing stopped by itself: nothing to start" "No wireless device stopped by itself: nothing to start" "$output"
  check "${role}: a device stopped or removed on purpose stays as it is" "" "$(calls docker | grep -E '^(start|run)\|')"
  # the connector restarting by docker: the device is left to docker
  printf '%s\n' "device-iPhoneWiFi-bbbb2222-connector restarting" "device-iPhoneWiFi-bbbb2222-stf exited" > "${WORK}/docker_ps"
  : > "${WORK}/docker_logs"
  reset_calls
  farm "$role" __wireless-watchdog > /dev/null
  check "${role}: a device of a restarting connector is left to docker" "" "$(calls docker | grep -E '^(start|run|restart)\|')"
  check_not_contains "${role}: the watchdog is not in the help" "__wireless" "$(farm "$role" help)"
done

section "WDA_BIND_ADDRESS"
# usb_iphone: the USB iPhone is plugged into the host
usb_iphone() {
  echo "iSerial d6afc6b3a65584ca0813eb8957c6479b9b6ebb11" > "${WORK}/usb"
  echo '"USB Serial Number" = "d6afc6b3a65584ca0813eb8957c6479b9b6ebb11"' >> "${WORK}/usb"
}
for role in devices mac-devices; do
  check_contains "${role}: WDA_BIND_ADDRESS is empty by default" "WDA_BIND_ADDRESS=''" "$(cat "${WORK}/farm-${role}.env")"
  setup_case
  usb_iphone
  farm "$role" start iPhone_8_Plus > /dev/null
  farm "$role" start iPhoneWiFi > /dev/null
  check_contains "${role}: the USB iPhone is started" "|--name|${IPHONE}-connector|" "$(run_args "${IPHONE}-connector")"
  check_not_contains "${role}: without WDA_BIND_ADDRESS the connector chooses the address" "WDA_BIND_ADDRESS" \
    "$(run_args "${IPHONE}-connector")$(run_args device-iPhoneWiFi-bbbb2222-connector)"
  cp "${WORK}/farm-${role}.env" "${WORK}/farm-${role}.env.saved"
  sed -i.bak "s/^WDA_BIND_ADDRESS=.*/WDA_BIND_ADDRESS=all/" "${WORK}/farm-${role}.env"
  setup_case
  usb_iphone
  farm "$role" start iPhone_8_Plus > /dev/null
  farm "$role" start iPhoneWiFi WiFi > /dev/null
  check_contains "${role}: WDA_BIND_ADDRESS is passed to the iOS connector" "|-e|WDA_BIND_ADDRESS=all|" \
    "$(run_args "${IPHONE}-connector")"
  check_contains "${role}: WDA_BIND_ADDRESS is passed to the wireless iOS connector" "|-e|WDA_BIND_ADDRESS=all|" \
    "$(run_args device-iPhoneWiFi-bbbb2222-connector)"
  check_not_contains "${role}: the Android connector gets no WDA_BIND_ADDRESS" "WDA_BIND_ADDRESS" \
    "$(run_args device-WiFi-192.168.1.50-connector)"
  mv "${WORK}/farm-${role}.env.saved" "${WORK}/farm-${role}.env"
done

section "SHARE_WDA_LOG"
for role in devices mac-devices; do
  check_contains "${role}: SHARE_WDA_LOG is false by default" "SHARE_WDA_LOG=false" "$(cat "${WORK}/farm-${role}.env")"
  setup_case
  usb_iphone
  farm "$role" start iPhone_8_Plus > /dev/null
  farm "$role" start iPhoneWiFi WiFi > /dev/null
  for container in "${IPHONE}-connector" "${IPHONE}-appium" device-iPhoneWiFi-bbbb2222-connector device-iPhoneWiFi-bbbb2222-appium; do
    check_contains "${role}: SHARE_WDA_LOG false is passed to ${container}" "|-e|SHARE_WDA_LOG=false|" "$(run_args "$container")"
  done
  check_not_contains "${role}: the Android containers get no SHARE_WDA_LOG" "SHARE_WDA_LOG" \
    "$(run_args device-WiFi-192.168.1.50-connector)$(run_args device-WiFi-192.168.1.50-appium)"
  cp "${WORK}/farm-${role}.env" "${WORK}/farm-${role}.env.saved"
  sed -i.bak "s/^SHARE_WDA_LOG=.*/SHARE_WDA_LOG=true/" "${WORK}/farm-${role}.env"
  setup_case
  usb_iphone
  farm "$role" start iPhone_8_Plus > /dev/null
  farm "$role" start iPhoneWiFi WiFi > /dev/null
  check_contains "${role}: SHARE_WDA_LOG is passed to the iOS connector" "|-e|SHARE_WDA_LOG=true|" "$(run_args "${IPHONE}-connector")"
  check_contains "${role}: SHARE_WDA_LOG is passed to the iOS appium" "|-e|SHARE_WDA_LOG=true|" "$(run_args "${IPHONE}-appium")"
  check_contains "${role}: SHARE_WDA_LOG is passed to the wireless iOS connector" "|-e|SHARE_WDA_LOG=true|" \
    "$(run_args device-iPhoneWiFi-bbbb2222-connector)"
  check_contains "${role}: SHARE_WDA_LOG is passed to the wireless iOS appium" "|-e|SHARE_WDA_LOG=true|" \
    "$(run_args device-iPhoneWiFi-bbbb2222-appium)"
  check_not_contains "${role}: the Android containers get no SHARE_WDA_LOG with true" "SHARE_WDA_LOG" \
    "$(run_args device-WiFi-192.168.1.50-connector)$(run_args device-WiFi-192.168.1.50-appium)"
  # the settings of an earlier deploy have no SHARE_WDA_LOG
  sed -i.bak "/^SHARE_WDA_LOG=/d" "${WORK}/farm-${role}.env"
  setup_case
  usb_iphone
  farm "$role" start iPhone_8_Plus > /dev/null
  check_contains "${role}: without SHARE_WDA_LOG in the settings the iOS connector gets false" "|-e|SHARE_WDA_LOG=false|" \
    "$(run_args "${IPHONE}-connector")"
  check_contains "${role}: without SHARE_WDA_LOG in the settings the iOS appium gets false" "|-e|SHARE_WDA_LOG=false|" \
    "$(run_args "${IPHONE}-appium")"
  mv "${WORK}/farm-${role}.env.saved" "${WORK}/farm-${role}.env"
done

section "memory limits"
for role in devices mac-devices; do
  env_file="${WORK}/farm-${role}.env"
  for setting in APPIUM_MEMORY_LIMIT=1g STF_MEMORY_LIMIT=1g CONNECTOR_MEMORY_LIMIT=512m UPLOADER_MEMORY_LIMIT=512m; do
    check_contains "${role}: ${setting} by default" $'\n'"${setting}"$'\n' $'\n'"$(cat "$env_file")"$'\n'
  done
  cp "$env_file" "${env_file}.saved"
  # with S3: the devices get their uploaders
  sed -i.bak -e "s/^S3_BUCKET=.*/S3_BUCKET=bucket/" \
    -e "s/^APPIUM_MEMORY_LIMIT=.*/APPIUM_MEMORY_LIMIT=2g/" -e "s/^STF_MEMORY_LIMIT=.*/STF_MEMORY_LIMIT=768m/" \
    -e "s/^CONNECTOR_MEMORY_LIMIT=.*/CONNECTOR_MEMORY_LIMIT=256m/" -e "s/^UPLOADER_MEMORY_LIMIT=.*/UPLOADER_MEMORY_LIMIT=1g/" "$env_file"
  setup_case
  usb_iphone
  farm "$role" start iPhone_8_Plus > /dev/null
  farm "$role" start WiFi > /dev/null
  for device in "$IPHONE" device-WiFi-192.168.1.50; do
    check_contains "${role}: ${device} appium gets APPIUM_MEMORY_LIMIT" "|-m|2g|" "$(run_args "${device}-appium")"
    check_contains "${role}: ${device} stf gets STF_MEMORY_LIMIT" "|-m|768m|" "$(run_args "${device}-stf")"
    check_contains "${role}: ${device} connector gets CONNECTOR_MEMORY_LIMIT" "|-m|256m|" "$(run_args "${device}-connector")"
    check_contains "${role}: ${device} uploader gets UPLOADER_MEMORY_LIMIT" "|-m|1g|" "$(run_args "${device}-uploader")"
  done
  # the settings of an earlier deploy have no limits but the one of appium
  sed -i.bak "/^[A-Z]*_MEMORY_LIMIT=/d" "$env_file"
  setup_case
  farm "$role" start WiFi > /dev/null
  for limit in appium:1g stf:1g connector:512m uploader:512m; do
    check_contains "${role}: without the setting ${limit%%:*} gets ${limit#*:}" "|-m|${limit#*:}|" \
      "$(run_args "device-WiFi-192.168.1.50-${limit%%:*}")"
  done
  mv "${env_file}.saved" "$env_file"
done

section "remote debug port"
cp "${WORK}/devices.txt" "${WORK}/devices.saved"
# WiFi: the port in the range, Emu: the port out of it
sed -e 's/^\(id=192.168.1.50|.*\)connect_port=$/\1connect_port=7436/' -e 's/^\(id=emu1|.*\)connect_port=$/\1connect_port=7999/' \
  "${WORK}/devices.saved" > "${WORK}/devices.txt"
for role in devices mac-devices; do
  setup_case
  farm "$role" start WiFi Emu -q > /dev/null
  stf="$(run_args device-WiFi-192.168.1.50-stf)"
  check_contains "${role}: connect_port goes to STF" "|STF_PROVIDER_CONNECT_PORT=7436|" "$stf"
  check_not_contains "${role}: connect_port in the range is not published twice" "|7436:7436|" "$stf"
  check_contains "${role}: connect_port out of the range is published" "|-p|7999:7999|" "$(run_args device-Emu-emu1-stf)"
  check_contains "${role}: appium knows the remote debug port" "|ADB_PORT=7999|" "$(run_args device-Emu-emu1-appium)"
done
mv "${WORK}/devices.saved" "${WORK}/devices.txt"

for role in devices mac-devices; do
  setup_case
  farm "$role" start WiFi > /dev/null
  check_not_contains "${role}: STF picks the remote debug port without connect_port" "STF_PROVIDER_CONNECT_PORT" "$(run_args device-WiFi-192.168.1.50-stf)"
  check_contains "${role}: the remote debug port is the second one of the range by default" "|ADB_PORT=7436|" \
    "$(run_args device-WiFi-192.168.1.50-appium)"
  farm "$role" start AppleTV > /dev/null
  check_contains "${role}: an iOS appium keeps adb_port" "|ADB_PORT=7452|" "$(run_args device-AppleTV-aaaa1111-appium)"
done

section "WireGuard tunnel"
cp "${WORK}/devices.txt" "${WORK}/devices.saved"
sed -e 's/^\(id=emu1|.*\)connect_port=$/\1connect_port=7999/' "${WORK}/devices.saved" > "${WORK}/devices.txt"
for role in devices mac-devices; do
  setup_case
  farm "$role" start WiFi Emu -q > /dev/null
  check_not_contains "${role}: the tunnel off: the ports on every address of the host" "|-p|10.234." \
    "$(run_args device-WiFi-192.168.1.50-stf)$(run_args device-Emu-emu1-stf)$(run_args device-WiFi-192.168.1.50-appium)"
  check_not_contains "${role}: the tunnel off: no adb relay for the remote debug" "STF_CONNECT_PROXY_FROM" \
    "$(run_args device-Emu-emu1-stf)"
  # the registration of Appium over the TLS of MCloud and its port on STF_PROVIDER_HOST (README.md#grid-registration)
  enrolled='{"STF_PROVIDER_HOST": "192.168.1.10", "PUBLIC_IP": "mcloud.example.com", "PUBLIC_IP_PORT": "443",
    "PUBLIC_IP_PROTOCOL": "https", "SELENIUM_HUB_HOST": "192.168.1.2", "SELENIUM_HUB_PORT": "4446"}'
  render_farm "$role" "${WORK}/farm-${role}.env" --extra-vars "$enrolled" || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
  setup_case
  farm "$role" start WiFi -q > /dev/null
  check_contains "${role}: the tunnel off: Appium registers over the TLS of MCloud" \
    "|-e|SELENIUM_PROTOCOL=https|-e|SELENIUM_HOST=mcloud.example.com|-e|SELENIUM_PORT=443|" "$(run_args device-WiFi-192.168.1.50-appium)"
  check_contains "${role}: the tunnel off: the screen ports on every address" "|-p|7435-7440:7435-7440|" \
    "$(run_args device-WiFi-192.168.1.50-stf)"
  if [[ "$role" == devices ]]; then
    check_contains "${role}: the tunnel off: the appium port on STF_PROVIDER_HOST, an address of this host" "|-p|192.168.1.10:7431:7431|" \
      "$(run_args device-WiFi-192.168.1.50-appium)"
  else
    check_contains "${role}: the tunnel off: Docker Desktop publishes the appium port on every address" "|-p|7431:7431|" \
      "$(run_args device-WiFi-192.168.1.50-appium)"
  fi
  setup_case
  echo 192.168.1.11 > "${WORK}/addresses"
  farm "$role" start WiFi -q > /dev/null
  check_contains "${role}: the tunnel off: STF_PROVIDER_HOST of a NAT, the appium port on every address" "|-p|7431:7431|" \
    "$(run_args device-WiFi-192.168.1.50-appium)"
  render_farm "$role" "${WORK}/farm-${role}.env" --extra-vars "$enrolled" --extra-vars '{"GRID_TLS": false}' || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
  setup_case
  farm "$role" start WiFi -q > /dev/null
  check_contains "${role}: GRID_TLS false: Appium registers on SELENIUM_HUB_HOST" "|-e|SELENIUM_HOST=192.168.1.2|-e|SELENIUM_PORT=4446|" \
    "$(run_args device-WiFi-192.168.1.50-appium)"
  check_not_contains "${role}: GRID_TLS false: not over TLS" "SELENIUM_PROTOCOL" "$(run_args device-WiFi-192.168.1.50-appium)"
  render_farm "$role" "${WORK}/farm-${role}.env" \
    --extra-vars '{"WG_ENABLED": true, "WG_ADDRESS": "10.234.0.2", "WG_SERVER_ADDRESS": "10.234.0.1"}' || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
  setup_case
  farm "$role" start WiFi Emu -q > /dev/null
  check_contains "${role}: the tunnel: the adb relay of the remote debug is MCloud in the tunnel" \
    "|-e|STF_CONNECT_PROXY_FROM=10.234.0.1|" "$(run_args device-Emu-emu1-stf)"
  check_contains "${role}: the tunnel: the screen ports on the address of the tunnel only" "|-p|10.234.0.2:7435-7440:7435-7440|" \
    "$(run_args device-WiFi-192.168.1.50-stf)"
  check_contains "${role}: the tunnel: the appium port on the address of the tunnel only" "|-p|10.234.0.2:7431:7431|" \
    "$(run_args device-WiFi-192.168.1.50-appium)"
  check_not_contains "${role}: the tunnel: Appium registers through the tunnel" "SELENIUM_PROTOCOL" \
    "$(run_args device-WiFi-192.168.1.50-appium)"
  check_contains "${role}: the tunnel: the remote debug port on the address of the tunnel only" "|-p|10.234.0.2:7999:7999|" \
    "$(run_args device-Emu-emu1-stf)"
  check "${role}: the tunnel: no port on another address" "" \
    "$(calls docker | grep '^run|' | tr '|' '\n' | grep -A1 -x -- '-p' | grep -v -x -- '-p' | grep -v '^10\.234\.0\.2:' | grep -v -x -- '--')"
  setup_case
  printf '%s\n' 192.168.1.10 10.234.0.1 10.234.0.2 > "${WORK}/addresses"
  farm "$role" start Emu -q > /dev/null
  check_contains "${role}: MCloud on this machine: its relay also from the gateway of the network of the device" \
    "|-e|STF_CONNECT_PROXY_FROM=10.234.0.1,10.233.0.1|" "$(run_args device-Emu-emu1-stf)"
  render_farm "$role" "${WORK}/farm-${role}.env" || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
done
mv "${WORK}/devices.saved" "${WORK}/devices.txt"

section "the devices once the WireGuard tunnel is up"
for role in devices mac-devices; do
  setup_case
  check "${role}: the tunnel off: ready" "0" "$(
    farm "$role" __tunnel-ready > /dev/null
    echo "$?"
  )"
  output="$(farm "$role" __tunnel-up)"
  check "${role}: the tunnel off: nothing to start" ":" "${output}:$(calls docker)"
  render_farm "$role" "${WORK}/farm-${role}.env" --extra-vars '{"WG_ENABLED": true, "WG_ADDRESS": "10.234.0.2"}' || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
  check "${role}: the tunnel down: not ready" "1" "$(
    farm "$role" __tunnel-ready > /dev/null
    echo "$?"
  )"
  output="$(farm "$role" __tunnel-up)"
  check "${role}: the tunnel down: tunnel-up fails" "1" "$(
    farm "$role" __tunnel-up > /dev/null
    echo "$?"
  )"
  check_contains "${role}: the tunnel down is told" "WG_ADDRESS 10.234.0.2 is not an address of this host" "$output"
  check "${role}: the tunnel down: no container started" "" "$(calls docker | grep '^start|')"
  printf '%s\n' 192.168.1.10 10.234.0.2 > "${WORK}/addresses"
  check "${role}: the tunnel up: ready" "0" "$(
    farm "$role" __tunnel-ready > /dev/null
    echo "$?"
  )"
  # WiFi: docker could not start stf and appium at the boot; Emu stopped by a person; AppleTV failed on another address
  printf '%s\n' "device-WiFi-192.168.1.50-connector running" "device-WiFi-192.168.1.50-stf exited" \
    "device-WiFi-192.168.1.50-appium created" "device-Emu-emu1-connector exited" "device-Emu-emu1-stf exited" \
    "device-AppleTV-aaaa1111-appium exited" "device-AppleTV-aaaa1111-stf running" > "${WORK}/docker_ps"
  printf '%s\n' "device-WiFi-192.168.1.50-stf failed to bind host port 10.234.0.2:7435/tcp: cannot assign requested address" \
    "device-WiFi-192.168.1.50-appium Error starting userland proxy: listen tcp4 10.234.0.2:7431: bind: cannot assign requested address" \
    "device-AppleTV-aaaa1111-appium failed to bind host port 10.234.0.20:7451/tcp: cannot assign requested address" > "${WORK}/docker_errors"
  reset_calls
  output="$(farm "$role" __tunnel-up)"
  check_contains "${role}: the devices that failed on the address of the tunnel are told" \
    "The containers of 1 devices failed on WG_ADDRESS 10.234.0.2 before the tunnel was up: starting them" "$output"
  check "${role}: their containers are started again, the running ones kept" "start|device-WiFi-192.168.1.50-stf
start|device-WiFi-192.168.1.50-appium" "$(calls docker | grep '^start|')"
  check "${role}: a container stopped by a person or of another error stays as it is" "" \
    "$(calls docker | grep -E '^(start|run)\|.*(Emu|AppleTV)')"
  : > "${WORK}/docker_errors"
  reset_calls
  output="$(farm "$role" __tunnel-up)"
  check_contains "${role}: nothing failed on the address of the tunnel" "No container of a device failed on WG_ADDRESS 10.234.0.2: nothing to start" "$output"
  check "${role}: nothing failed: no container started" "" "$(calls docker | grep -E '^(start|run)\|')"
  check_not_contains "${role}: the internal commands are not in the help" "__tunnel" "$(farm "$role" help)"
  render_farm "$role" "${WORK}/farm-${role}.env" || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
done

section "remote connect host"
for role in devices mac-devices; do
  setup_case
  farm "$role" start WiFi > /dev/null
  check_contains "${role}: STF_PROVIDER_HOST is the connect host by default" "|REMOTE_CONNECT_HOST=|" "$(run_args device-WiFi-192.168.1.50-stf)"
  render_farm "$role" "${WORK}/farm-${role}.env" --extra-vars "REMOTE_CONNECT_HOST=mcloud.example.com" || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
  for device in WiFi:device-WiFi-192.168.1.50 AppleTV:device-AppleTV-aaaa1111; do
    setup_case
    farm "$role" start "${device%%:*}" > /dev/null
    check_contains "${role}: ${device%%:*}: the connect host goes to STF" "|REMOTE_CONNECT_HOST=mcloud.example.com|" "$(run_args "${device#*:}-stf")"
  done
  render_farm "$role" "${WORK}/farm-${role}.env" || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
done

section "containers of a device"
for role in devices mac-devices; do
  setup_case
  printf '%s\n' "device-WiFi-192.168.1.50-connector running" "device-WiFi-192.168.1.50-stf exited" > "${WORK}/docker_ps"
  # without the colors of the states
  output="$(farm "$role" start WiFi | sed "s/$(printf '\033')\[[0-9;]*m//g")"
  check_contains "${role}: a running container is kept" "running  device-WiFi-192.168.1.50-connector" "$output"
  check_contains "${role}: a stopped container is started" "started  device-WiFi-192.168.1.50-stf" "$output"
  check_contains "${role}: a missing container is created" "created  device-WiFi-192.168.1.50-appium" "$output"
  check "${role}: only the stopped container is started" "start|device-WiFi-192.168.1.50-stf" "$(calls docker | grep '^start|')"
  check "${role}: only the missing containers are created" "appium" \
    "$(calls docker | grep '^run|' | grep -o -- '--name|device-WiFi-192.168.1.50-[a-z]*' | sed 's/.*-//' | paste -s -d ' ' -)"
  setup_case
  output="$(farm "$role" down WiFi)"
  # the docker stub removes no container
  check_contains "${role}: down reports every container" "no container  device-WiFi-192.168.1.50-uploader" "$output"
  check_contains "${role}: down reports the volume of the logs" "removed  device-WiFi-192.168.1.50  volume of the logs" "$output"
  # appium shares the recordings, the uploader uploads them, the volume of the logs is removed after them
  check "${role}: down stops every container before its removal, appium and the uploader first, the volume last" \
    "stop|-t|40|appium rm|-f|appium stop|-t|130|uploader rm|-f|uploader stop|-t|30|stf rm|-f|stf stop|-t|10|connector rm|-f|connector volume|rm|device-WiFi-192.168.1.50" \
    "$(calls docker | grep -E '^(stop|rm|volume)\|' | sed 's/device-WiFi-192.168.1.50-//' | paste -s -d ' ' -)"
  setup_case
  output="$(farm "$role" stop WiFi)"
  check_contains "${role}: stop reports every container" "stopped  device-WiFi-192.168.1.50-appium" "$output"
  check_contains "${role}: the device is the title of its lines" "  > WiFi  android - wireless - 192.168.1.50 ---" "$output"
  check "${role}: stop waits for the recordings and their upload" \
    "stop|-t|40|appium stop|-t|130|uploader stop|-t|30|stf stop|-t|10|connector" \
    "$(calls docker | grep '^stop|' | sed 's/device-WiFi-192.168.1.50-//' | paste -s -d ' ' -)"
done

finish
