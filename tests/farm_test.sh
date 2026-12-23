#!/bin/bash
# zebrunner-farm of both roles (tests/farm_lib.sh): device selection, container creation arguments, existing and
# failing containers, wireless devices, the ZeroMQ security, the devices list, the grid registration and the network
# of a device.
source "$(dirname "$0")/lib.sh"
# shellcheck source=farm_lib.sh
source "${REPO}/tests/farm_lib.sh"

section "device selection"
for role in devices mac-devices; do
  while IFS='=' read -r query expected; do
    setup_case
    farm "$role" down "$query" > /dev/null
    check "${role}: down '${query}' selects '${expected}'" "$expected" "$(removed)"
  done << 'EOF'
R28M1384YQY=Galaxy
Galaxy=Galaxy
iPhone_8_Plus=iPhone_8_Plus
R28=
7421=
ios=iPhone_8_Plus AppleTV iPhoneWiFi Sim
android=Galaxy WiFi Emu
=Galaxy WiFi iPhone_8_Plus AppleTV iPhoneWiFi Emu Sim
EOF
done

section "unknown device"
for role in devices mac-devices; do
  for command in start stop down status; do
    setup_case
    output="$(farm "$role" "$command" NO_SUCH)"
    check "${role}: ${command} of an unknown device fails" "1" "$?"
    check_contains "${role}: ${command} of an unknown device is reported" "device not found: NO_SUCH" "$output"
    check_not_contains "${role}: ${command} of an unknown device does not touch containers" "|device-" "|$(calls docker | tr '\n' '|')"
    check_not_contains "${role}: utility.sh is sourced without the user's environment" "command not found" "$output"
  done
done

section "Linux container creation"
setup_case
echo "iSerial R28M1384YQY" > "${WORK}/usb"
farm devices start Galaxy > /dev/null
connector="$(run_args device-Galaxy-R28M1384YQY-connector)"
check_contains "USB android connector gets the device" "|--device=/dev/device-Galaxy-R28M1384YQY:" "$connector"
check_not_contains "USB android connector has no empty argument" "||" "$connector"
appium="$(run_args device-Galaxy-R28M1384YQY-appium)"
check_contains "appium relaxed security is off by the defaults" "|RELAXED_SECURITY=false|" "$appium"
check_contains "appium adb shell (mobile: shell) is on by the defaults" "|ADB_SHELL=true|" "$appium"
check_contains "appium chromedriver autodownload is on by the defaults" "|CHROMEDRIVER_AUTODOWNLOAD=true|" "$appium"
check_contains "appium app size check flag is lower case" "|APPIUM_APP_SIZE_DISABLE=false|" "$appium"
check_contains "appium links the stf container" "|--link|device-Galaxy-R28M1384YQY-stf:device|" "$appium"
check_not_contains "appium gets no proxy ports" "PROXY_PORT" "$appium"
stf="$(run_args device-Galaxy-R28M1384YQY-stf)"
check_not_contains "stf gets no setting of the cleanup by default: the one of the image" "STF_PROVIDER_CLEANUP" "$stf"
check_not_contains "stf gets no keep list of the host by default" "CLEANUP_KEEP_PACKAGES" "$stf"
check_not_contains "stf gets no forward networks by default" "STF_FORWARD_ALLOW" "$stf"
check_not_contains "stf gets the defaults of the remote debug" "STF_CONNECT_" "$stf"

setup_case
echo "iSerial R28M1384YQY" > "${WORK}/usb"
cp "${WORK}/farm-devices.env" "${WORK}/farm-devices.env.orig"
printf "STF_PROVIDER_CLEANUP=false\nCLEANUP_KEEP_PACKAGES='com.example.app,com.example.tools.*'\nSTF_FORWARD_ALLOW='10.1.2.0/24'\n" \
  >> "${WORK}/farm-devices.env"
farm devices start Galaxy > /dev/null
stf="$(run_args device-Galaxy-R28M1384YQY-stf)"
mv "${WORK}/farm-devices.env.orig" "${WORK}/farm-devices.env"
check_contains "stf gets the setting of the cleanup of the host" "|-e|STF_PROVIDER_CLEANUP=false|" "$stf"
check_contains "stf gets the keep list of the host" "|-e|CLEANUP_KEEP_PACKAGES=com.example.app,com.example.tools.*|" "$stf"
check_contains "stf gets the forward networks of the host" "|-e|STF_FORWARD_ALLOW=10.1.2.0/24|" "$stf"

setup_case
echo "iSerial R28M1384YQY" > "${WORK}/usb"
cp "${WORK}/farm-devices.env" "${WORK}/farm-devices.env.orig"
printf "STF_CONNECT_TLS=false\nSTF_CONNECT_ALLOWLIST=true\nSTF_CONNECT_ALLOW='192.168.10.0/24,10.1.2.3'\nSTF_CONNECT_PROXY_FROM=192.168.77.1\n" \
  >> "${WORK}/farm-devices.env"
farm devices start Galaxy > /dev/null
stf="$(run_args device-Galaxy-R28M1384YQY-stf)"
mv "${WORK}/farm-devices.env.orig" "${WORK}/farm-devices.env"
check_contains "stf gets STF_CONNECT_TLS of the host" "|-e|STF_CONNECT_TLS=false|" "$stf"
check_contains "stf gets STF_CONNECT_ALLOWLIST of the host" "|-e|STF_CONNECT_ALLOWLIST=true|" "$stf"
check_contains "stf gets the networks the remote debug always takes" "|-e|STF_CONNECT_ALLOW=192.168.10.0/24,10.1.2.3|" "$stf"
check_contains "stf gets the address of the adb relay" "|-e|STF_CONNECT_PROXY_FROM=192.168.77.1|" "$stf"

setup_case
farm devices start WiFi > /dev/null
connector="$(run_args device-WiFi-192.168.1.50-connector)"
check_not_contains "wireless android connector gets no device" "--device=" "$connector"
check_not_contains "wireless android connector has no empty argument" "||" "$connector"
check_contains "wireless android is connected over adb tcp" "|ANDROID_DEVICE=192.168.1.50:5555|" "$connector"

setup_case
output="$(farm devices start Galaxy)"
check_contains "disconnected USB device is reported" "NOT connected over USB (lsusb): the containers are not created." "$output"
check "disconnected USB device gets no containers" "" "$(calls docker | grep '^run|')"

setup_case
farm devices start > /dev/null
check "start of all devices creates the non-usb ones only without USB symlinks" \
  "WiFi AppleTV iPhoneWiFi Emu" "$(calls docker | grep '^run|' | grep -o -- '--name|device-[^|]*-stf' | sed 's/.*|device-//; s/-.*//' | paste -s -d ' ' -)"

setup_case
farm devices restart WiFi > /dev/null
check "restart removes the containers before creating them" "rm run" \
  "$(calls docker | grep -E '^(rm|run)\|' | cut -d '|' -f 1 | uniq | paste -s -d ' ' -)"

setup_case
farm devices start iPhoneWiFi > /dev/null
connector="$(run_args device-iPhoneWiFi-bbbb2222-connector)"
check_not_contains "wireless iPhone connector gets no device" "--device=/dev/device-" "$connector"
check_contains "wireless iPhone connector reaches the device by its address" "|DEVICE_CONNECTION=wireless|-e|DEVICE_ADDRESS=192.168.1.60|" "$connector"
stf="$(run_args device-iPhoneWiFi-bbbb2222-stf)"
check_contains "STF of an iPhone uses the shared tunnel of the connector" "|GO_IOS_AGENT_HOST=connector|" "$stf"
check_contains "STF of a wireless iPhone uses usbmuxd of the connector" "|WIRELESS=false|" "$stf"

setup_case
farm devices start AppleTV > /dev/null
connector="$(run_args device-AppleTV-aaaa1111-connector)"
check_contains "proxied WDA is relayed by the connector" "|DEVICE_CONNECTION=proxy|-e|DEVICE_ADDRESS=10.0.0.5|-e|DEVICE_WDA_PORT=8100|" "$connector"
check_contains "proxied WDA has no usbmuxd for appium" "|WIRELESS=true|" "$(run_args device-AppleTV-aaaa1111-appium)"

setup_case
farm devices start Emu > /dev/null
check "Android emulator gets the containers of a device, the farm does not create it" "connector stf appium" \
  "$(calls docker | grep '^run|' | grep -o -- '--name|device-Emu-emu1-[a-z]*' | sed 's/.*-//' | paste -s -d ' ' -)"
connector="$(run_args device-Emu-emu1-connector)"
check_contains "Android emulator is connected by its adb address" "|ANDROID_DEVICE=host.docker.internal:5557|" "$connector"
check_not_contains "Android emulator connector gets no device" "--device=" "$connector"
check_contains "Android emulator is the device of STF" "|DEVICE_UDID=host.docker.internal:5557|" "$(run_args device-Emu-emu1-stf)"
check_contains "appium of an Android emulator knows the connection" "|DEVICE_CONNECTION=android-sim|" "$(run_args device-Emu-emu1-appium)"
setup_case
farm devices start WiFi > /dev/null
check_contains "appium of a wireless Android device knows the connection" "|DEVICE_CONNECTION=wireless|" \
  "$(run_args device-WiFi-192.168.1.50-appium)"

setup_case
output="$(farm devices start Sim)"
check_contains "iOS simulator on Linux is reported" "The iOS simulators run on a macOS host only" "$output"
check "iOS simulator on Linux gets no containers" "" "$(calls docker | grep '^run|')"

section "ZeroMQ security"
server_key="$(printf '%064d' 0 | tr 0 a)"
secret_key="$(printf '%064d' 0 | tr 0 b)"
for role in devices mac-devices; do
  render_farm "$role" "${WORK}/farm-${role}.env" --extra-vars \
    "STF_ZMQ_CURVE_SERVER_PUBLIC_KEY=${server_key} STF_ZMQ_CURVE_SECRET_KEY=${secret_key}" || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
  # <name>:<container prefix> of an Android and an iOS device
  for device in WiFi:device-WiFi-192.168.1.50 AppleTV:device-AppleTV-aaaa1111; do
    setup_case
    farm "$role" start "${device%%:*}" > /dev/null
    stf="$(run_args "${device#*:}-stf")"
    check_contains "${role}: ${device%%:*}: the CURVE keys are passed, the secret one by its name" \
      "|STF_ZMQ_CURVE_SERVER_PUBLIC_KEY=${server_key}|-e|STF_ZMQ_CURVE_SECRET_KEY|" "$stf"
    check_not_contains "${role}: ${device%%:*}: the secret CURVE key is not an argument of docker" "$secret_key" "$stf"
    check_contains "${role}: ${device%%:*}: the secret CURVE key is in the environment of docker" \
      "|STF_ZMQ_CURVE_SECRET_KEY=${secret_key}|" "$(run_env "${device#*:}-stf")"
    check_not_contains "${role}: ${device%%:*}: no shared storage token" "STF_STORAGE_TOKEN" "$stf"
    check_not_contains "${role}: ${device%%:*}: no RethinkDB" "RETHINKDB" "$stf"
  done

  render_farm "$role" "${WORK}/farm-${role}.env" || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
done

section "devices list"
cp "${WORK}/devices.txt" "${WORK}/devices.saved"
# the fields in another order, a comment, no wda_bundleid: WDA_BUNDLEID of the settings
printf '# a comment\nconnection=proxy|address=10.0.0.5|wda_port=8100|max_port=7460|min_port=7455|appium_port=7451|name=AppleTV|os=ios|id=aaaa1111\n' \
  > "${WORK}/devices.txt"
setup_case
render_farm mac-devices "${WORK}/farm-mac-devices.env" --extra-vars "WDA_BUNDLEID=my.global.wda" || exit 1
sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-mac-devices.env"
farm mac-devices start AppleTV > /dev/null
check_contains "the fields of a device in any order" "|-e|DEVICE_CONNECTION=proxy|-e|DEVICE_ADDRESS=10.0.0.5|" \
  "$(run_args "device-AppleTV-aaaa1111-connector")"
check_contains "WDA_BUNDLEID of the settings for a device without wda_bundleid" "|-e|WDA_BUNDLEID=my.global.wda|" \
  "$(run_args "device-AppleTV-aaaa1111-connector")"
# the empty WDA_FILE and WDA_BUNDLEID of the example settings: the defaults without quotes
for role in devices mac-devices; do
  setup_case
  render_farm "$role" "${WORK}/farm-${role}.env" || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
  farm "$role" start AppleTV > /dev/null
  connector="$(run_args "device-AppleTV-aaaa1111-connector")"
  check_contains "${role}: the default WDA_BUNDLEID without wda_bundleid and WDA_BUNDLEID" \
    "|-e|WDA_BUNDLEID=com.facebook.WebDriverAgentRunner.xctrunner|" "$connector"
  check_contains "${role}: /dev/null is mounted without wda_file and WDA_FILE" "|-v|/dev/null:/tmp/zebrunner/WebDriverAgent.ipa|" "$connector"
done
printf 'R28M1384YQY|android|Galaxy|loc|7421|7422|7425|7430|usb|/dev/null|x|||\n' > "${WORK}/devices.txt"
check_contains "a devices list of an earlier version asks for the deploy" \
  "The devices list ${WORK}/devices.txt is of an earlier version: deploy it with ./zebrunner.sh ansible" "$(farm devices status)"
mv "${WORK}/devices.saved" "${WORK}/devices.txt"
render_farm mac-devices "${WORK}/farm-mac-devices.env" || exit 1
sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-mac-devices.env"

section "macOS container creation"
setup_case
echo '"USB Serial Number" = "d6afc6b3a65584ca0813eb8957c6479b9b6ebb11"' > "${WORK}/usb"
output="$(farm mac-devices start iPhone_8_Plus)"
check "USB iPhone gets all containers" "connector stf appium" \
  "$(calls docker | grep '^run|' | grep -o -- "--name|${IPHONE}-[a-z]*" | sed 's/.*-//' | paste -s -d ' ' -)"
check_contains "appium links the stf container" "|--link|${IPHONE}-stf:device|" "$(run_args "${IPHONE}-appium")"
check_contains "appium links the connector" "|--link|${IPHONE}-connector:connector|" "$(run_args "${IPHONE}-appium")"
check_not_contains "nothing is reported as already created" "already created" "$output"

setup_case
echo "${IPHONE}-stf" > "${WORK}/docker_ps"
echo '"USB Serial Number" = "d6afc6b3a65584ca0813eb8957c6479b9b6ebb11"' > "${WORK}/usb"
farm mac-devices start iPhone_8_Plus > /dev/null
check "existing container is not created again" "connector appium" \
  "$(calls docker | grep '^run|' | grep -o -- "--name|${IPHONE}-[a-z]*" | sed 's/.*-//' | paste -s -d ' ' -)"

setup_case
echo '"USB Serial Number" = "d6afc6b3a65584ca0813eb8957c6479b9b6ebb11"' > "${WORK}/usb"
output="$(DOCKER_FAIL_RUN=-appium farm mac-devices start iPhone_8_Plus)"
check_contains "failed container creation is reported with the error of docker" \
  "NOT created  ${IPHONE}-appium: docker: simulated failure" "$output"
check "the containers after a failed one are not created" "connector stf appium" \
  "$(calls docker | grep '^run|' | grep -o -- "--name|${IPHONE}-[a-z]*" | sed 's/.*-//' | paste -s -d ' ' -)"

setup_case
farm mac-devices start AppleTV > /dev/null
check "proxied device gets a connector too" "connector stf appium" \
  "$(calls docker | grep '^run|' | grep -o -- '--name|device-AppleTV-aaaa1111-[a-z]*' | sed 's/.*-//' | paste -s -d ' ' -)"
check_contains "proxied WDA is relayed by the connector on macOS" \
  "|DEVICE_CONNECTION=proxy|-e|DEVICE_ADDRESS=10.0.0.5|-e|DEVICE_WDA_PORT=8100|-e|DEVICE_MJPEG_PORT=8101|" \
  "$(run_args device-AppleTV-aaaa1111-connector)"
appium="$(run_args device-AppleTV-aaaa1111-appium)"
check_contains "proxied device reaches WDA through the connector" "|WDA_HOST=connector|-e|WDA_PORT=8100|-e|WIRELESS=true|" "$appium"
check_contains "proxied device links the connector" "|--link|device-AppleTV-aaaa1111-connector:connector|" "$appium"
# the images run on the platform of the Mac (arm64 on Apple Silicon), but appium: it is linux/amd64 only
check_contains "macOS: appium is linux/amd64" "|--name|device-AppleTV-aaaa1111-appium|--platform|linux/amd64|" \
  "$(run_args device-AppleTV-aaaa1111-appium)"
for container in connector stf uploader; do
  check_not_contains "macOS: the ${container} runs on the platform of the host" "--platform" \
    "$(run_args "device-AppleTV-aaaa1111-${container}")"
done
check_not_contains "macOS: no default platform" "DOCKER_DEFAULT_PLATFORM=" "$(grep -v '^ *#' "$FARM_SCRIPT")"
output="$(env -i PATH=/usr/bin:/bin ZEBRUNNER_FARM_ENV="${WORK}/missing.env" /bin/bash "$FARM_SCRIPT" status 2>&1)"
check_contains "zebrunner-farm without its settings asks for the deploy" "the settings ${WORK}/missing.env are not readable: deploy them with ./zebrunner.sh ansible" "$output"
sed "s|^ZEBRUNNER_FARM_LIB=.*|ZEBRUNNER_FARM_LIB=${WORK}/no-lib|" "${WORK}/farm-devices.env" > "${WORK}/no-lib.env"
output="$(env -i PATH=/usr/bin:/bin ZEBRUNNER_FARM_ENV="${WORK}/no-lib.env" /bin/bash "$FARM_SCRIPT" status 2>&1)"
check_contains "zebrunner-farm without the scripts of the deploy asks for the deploy" "the scripts of ${WORK}/no-lib are not readable: deploy them with ./zebrunner.sh ansible" "$output"
check_not_contains "zebrunner-farm never sources the scripts of the clone of the agent" "source \"\${ZEBRUNNER_MCLOUD_AGENT_DIR}" \
  "$(cat "$FARM_SCRIPT")"
output="$(farm devices version)"
check_contains "zebrunner-farm runs zebrunner.sh of the agent of its settings" "DEVICE_VERSION:" "$output"
check_not_contains "zebrunner.sh gets the agent dir from zebrunner-farm" "is not set" "$output"

setup_case
farm mac-devices stop AppleTV > /dev/null
check "proxied device stop includes the connector" "appium uploader stf connector" \
  "$(calls docker | grep '^stop|' | sed 's/.*-//' | paste -s -d ' ' -)"
setup_case
farm mac-devices stop iPhone_8_Plus > /dev/null
check "USB device stop includes the connector" "appium uploader stf connector" \
  "$(calls docker | grep '^stop|' | sed 's/.*-//' | paste -s -d ' ' -)"

setup_case
output="$(farm mac-devices start iPhoneWiFi)"
check_not_contains "wireless iPhone skips the USB check" "connected over USB" "$output"
connector="$(run_args device-iPhoneWiFi-bbbb2222-connector)"
check_contains "wireless iPhone uses usbmuxd of the host" "|USBMUXD_SOCKET_ADDRESS=host.docker.internal:2222|-e|DEVICE_CONNECTION=wireless|" "$connector"
check_contains "the connector of macOS starts WDA itself" "|HOST_OS=DARWIN|" "$connector"
check_contains "STF of macOS uses the shared tunnel of the connector" "|GO_IOS_AGENT_HOST=connector|" \
  "$(run_args device-iPhoneWiFi-bbbb2222-stf)"

setup_case
farm mac-devices start Sim > /dev/null
connector="$(run_args device-Sim-B1B07E76-connector)"
check_contains "simulator connector runs simctl of the host as the user of the simulators" "|DEVICE_CONNECTION=ios-sim|-e|HOST_SSH_USER=mcloud-sim|-e|DEVICE_WDA_PORT=8110|-e|DEVICE_MJPEG_PORT=8111|" "$connector"
check_contains "simulator connector gets the ssh key of the agent" "/ssh/id_ed25519:/opt/zebrunner/ssh/id_ed25519:ro|" "$connector"
check_contains "simulator connector gets the simulator build of WDA" "|/tmp/wda-sim.zip:/tmp/zebrunner/wda-sim.zip|" "$connector"
check_contains "simulator connector gets the path of the build" "|WDA_FILE=/tmp/zebrunner/wda-sim.zip|" "$connector"
appium="$(run_args device-Sim-B1B07E76-appium)"
check_contains "simulator appium has no usbmuxd" "|WIRELESS=true|" "$appium"
check_contains "simulator appium runs xcrun of the host as the user of the simulators" "|DEVICE_CONNECTION=ios-sim|-e|HOST_SSH_USER=mcloud-sim|" "$appium"

setup_case
echo '"USB Serial Number" = "R28M1384YQY"' > "${WORK}/usb"
farm mac-devices start Galaxy > /dev/null
connector="$(run_args device-Galaxy-R28M1384YQY-connector)"
check_contains "USB android of macOS stays on the adb server of the host" \
  "|ADB_TRANSPORT_SERVER=host.docker.internal:5037|-e|ADB_TRANSPORT_SERIAL=R28M1384YQY|-e|ADB_TRANSPORT_PORT=7422|" "$connector"
check_contains "USB android of macOS is the forwarded device of the connector" "|DEVICE_UDID=host.docker.internal:7422|" \
  "$(run_args device-Galaxy-R28M1384YQY-stf)"
check_contains "appium of macOS android uses the adb server of the connector" "|ADB_SERVER_SOCKET=tcp:connector:5037|" \
  "$(run_args device-Galaxy-R28M1384YQY-appium)"
# Docker Desktop shows its own address for every user: the allowlist of the remote debug is off by default on macOS
check_contains "macOS: the allowlist of the remote debug is off by default" "|-e|STF_CONNECT_ALLOWLIST=false|" \
  "$(run_args device-Galaxy-R28M1384YQY-stf)"
setup_case
echo '"USB Serial Number" = "R28M1384YQY"' > "${WORK}/usb"
cp "${WORK}/farm-mac-devices.env" "${WORK}/farm-mac-devices.env.orig"
printf "STF_CONNECT_ALLOW='192.168.65.1'\n" >> "${WORK}/farm-mac-devices.env"
farm mac-devices start Galaxy > /dev/null
mv "${WORK}/farm-mac-devices.env.orig" "${WORK}/farm-mac-devices.env"
check_not_contains "macOS: STF_CONNECT_ALLOW keeps the allowlist on" "STF_CONNECT_ALLOWLIST" "$(run_args device-Galaxy-R28M1384YQY-stf)"

setup_case
farm mac-devices start WiFi > /dev/null
check_contains "wireless android of macOS is connected over adb tcp" "|ANDROID_DEVICE=192.168.1.50:5555|" \
  "$(run_args device-WiFi-192.168.1.50-connector)"

setup_case
farm mac-devices start Emu > /dev/null
check "Android emulator of macOS gets the containers of a device" "connector stf appium" \
  "$(calls docker | grep '^run|' | grep -o -- '--name|device-Emu-emu1-[a-z]*' | sed 's/.*-//' | paste -s -d ' ' -)"
check_contains "Android emulator of macOS is connected by its adb address" "|ANDROID_DEVICE=host.docker.internal:5557|" \
  "$(run_args device-Emu-emu1-connector)"
check_contains "appium of an Android emulator of macOS knows the connection" "|DEVICE_CONNECTION=android-sim|" \
  "$(run_args device-Emu-emu1-appium)"

section "grid registration"
for role in devices mac-devices; do
  # the token of this host of ./zebrunner.sh join
  node_token="mcn1.host-2.$(printf '%043d' 0 | tr 0 n)"
  render_farm "$role" "${WORK}/farm-${role}.env" --extra-vars "MCLOUD_NODE_TOKEN=${node_token}" || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
  setup_case
  farm "$role" start WiFi > /dev/null
  farm "$role" start AppleTV > /dev/null
  for device in device-WiFi-192.168.1.50 device-AppleTV-aaaa1111; do
    appium="$(run_args "${device}-appium")"
    check_contains "${role}: ${device}: appium registers with the token of the host" "|-e|NODE_REGISTRATION_TOKEN|" "$appium"
    check_contains "${role}: ${device}: the token of appium is in the environment of docker" \
      "|NODE_REGISTRATION_TOKEN=${node_token}|" "$(run_env "${device}-appium")"
    check_not_contains "${role}: ${device}: the token of appium is not an argument of docker" "$node_token" "$appium"
    stf="$(run_args "${device}-stf")"
    check_contains "${role}: ${device}: STF proves the devices and uses the storage with the token of the host" "|-e|STF_NODE_TOKEN|" "$stf"
    check_contains "${role}: ${device}: the token of STF is in the environment of docker" "|STF_NODE_TOKEN=${node_token}|" \
      "$(run_env "${device}-stf")"
    check_not_contains "${role}: ${device}: the token of STF is not an argument of docker" "$node_token" "$stf"
    check_not_contains "${role}: ${device}: no shared storage token" "STF_STORAGE_TOKEN" "$stf"
  done

  render_farm "$role" "${WORK}/farm-${role}.env" || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
done

section "the network of a device"
# render <role> [ansible arguments...]: the settings of zebrunner-farm with the devices of the test
render_settings() {
  local role="$1"
  shift
  render_farm "$role" "${WORK}/farm-${role}.env" "$@" || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
}
cp "${WORK}/devices.txt" "${WORK}/devices.txt.orig"
echo "id=dummy1|os=android|name=Dummy|location=loc|appium_port=7491|adb_port=7492|min_port=7495|max_port=7500|connection=android-sim|wda_file=/dev/null|wda_bundleid=x|address=mcloud-dummy:15555|wda_port=|mjpeg_port=|connect_port=" \
  >> "${WORK}/devices.txt"
# device-<name>-<id>-appium is 69 characters, more than a DNS label
LONG_NAME="iPhone_13_Pro_Max_ExampleTeam"
LONG_DEVICE="device-${LONG_NAME}-00008110-000A1B2C3D4E0001"
echo "id=00008110-000A1B2C3D4E0001|os=ios|name=${LONG_NAME}|location=loc|appium_port=7501|adb_port=7502|min_port=7505|max_port=7510|connection=wireless|wda_file=/dev/null|wda_bundleid=x|address=192.168.1.70|wda_port=|mjpeg_port=|connect_port=" \
  >> "${WORK}/devices.txt"
network="device-WiFi-192.168.1.50"
for role in devices mac-devices; do
  setup_case
  DOCKER_NO_NETWORK=1 farm "$role" start WiFi > /dev/null
  check_contains "${role}: start creates the network of the device with the first /28 of DEVICE_NETWORK_SUBNETS" \
    "network|create|--driver|bridge|--subnet|10.233.0.0/28|--label|com.zebrunner.mcloud.device=${network}|${network}" \
    "$(calls docker)"
  for container in connector stf appium; do
    check_contains "${role}: the ${container} is on the network of the device only" "|--net=${network}|" \
      "$(run_args "${network}-${container}")"
  done
  check_not_contains "${role}: no shared network" "infra" "$(calls docker)"
  setup_case
  farm "$role" start "$LONG_NAME" > /dev/null
  check_contains "${role}: a name longer than a DNS label: the connector reaches its peers by their aliases" \
    "|-e|CONNECTOR_PEERS=stf,appium|" "$(run_args "${LONG_DEVICE}-connector")"
  for container in stf appium; do
    check_contains "${role}: a name longer than a DNS label: ${container} has its alias" \
      "|--net=${LONG_DEVICE}|--network-alias|${container}|" "$(run_args "${LONG_DEVICE}-${container}")"
  done
  setup_case
  farm "$role" start WiFi > /dev/null
  check_not_contains "${role}: an existing network is kept" "network|create" "$(calls docker)"
  setup_case
  farm "$role" down WiFi > /dev/null
  check_contains "${role}: down removes the network of the device" "network|rm|${network}" "$(calls docker)"
  setup_case
  DOCKER_NO_NETWORK=1 farm "$role" start Dummy > /dev/null
  check_contains "${role}: the container of the emulator joins the network of the device" \
    "network|connect|device-Dummy-dummy1|mcloud-dummy" "$(calls docker)"
  setup_case
  DOCKER_NO_NETWORK=1 farm "$role" start Emu > /dev/null
  check_not_contains "${role}: host.docker.internal is not a container" "network|connect" "$(calls docker)"

  render_settings "$role" --extra-vars "DEVICE_NETWORK_SUBNETS=10.233.0.0/30"
  setup_case
  output="$(DOCKER_NO_NETWORK=1 farm "$role" start WiFi 2>&1)"
  check_contains "${role}: no free subnet: the device is not started" "no free /28 subnet in DEVICE_NETWORK_SUBNETS 10.233.0.0/30" "$output"
  check "${role}: no free subnet: no container" "" "$(calls docker | grep '^run|')"

  render_settings "$role" --extra-vars "DEVICE_NETWORK_ISOLATION=false"
  setup_case
  DOCKER_NO_NETWORK=1 farm "$role" start WiFi > /dev/null
  check_contains "${role}: DEVICE_NETWORK_ISOLATION=false: the shared network is created" "network|create|infra" "$(calls docker)"
  check_contains "${role}: DEVICE_NETWORK_ISOLATION=false: the containers share it" "|--net=infra|" \
    "$(run_args "${network}-connector")"
  check_contains "${role}: DEVICE_NETWORK_ISOLATION=false: the connector reaches its peers by their names" \
    "|-e|CONNECTOR_PEERS=${network}-stf,${network}-appium|" "$(run_args "${network}-connector")"
  check_not_contains "${role}: DEVICE_NETWORK_ISOLATION=false: no alias on the shared network" "--network-alias" \
    "$(calls docker)"
  # a name of more than 63 characters (a DNS label) the embedded DNS of docker does not resolve
  setup_case
  farm "$role" start "$LONG_NAME" > /dev/null
  peers="$(run_args "${LONG_DEVICE}-connector" | grep -o 'CONNECTOR_PEERS=[^|]*' | cut -d = -f 2)"
  prefix=""
  [[ "$peers" =~ ^(device-[0-9]+-)stf,device-[0-9]+-appium$ ]] && prefix="${BASH_REMATCH[1]}"
  check "${role}: DEVICE_NETWORK_ISOLATION=false: a long name: the peers are device-<hash>-stf and -appium" "yes" \
    "$([[ -n "$prefix" ]] && echo yes)"
  check "${role}: DEVICE_NETWORK_ISOLATION=false: a long name: unique short aliases of the peers" \
    "${prefix}stf,${prefix}appium" "$peers"
  for container in stf appium; do
    alias="${prefix}${container}"
    check_contains "${role}: DEVICE_NETWORK_ISOLATION=false: a long name: ${container} has the alias of the peer" \
      "|--net=infra|--network-alias|${alias}|" "$(run_args "${LONG_DEVICE}-${container}")"
    check "${role}: DEVICE_NETWORK_ISOLATION=false: a long name: the alias of ${container} is a DNS label" "OK" \
      "$([[ ${#alias} -le 63 ]] && echo OK)"
  done
  setup_case
  farm "$role" down WiFi > /dev/null
  check_not_contains "${role}: DEVICE_NETWORK_ISOLATION=false: down keeps the shared network" "network|rm" "$(calls docker)"
  render_settings "$role"
done
mv "${WORK}/devices.txt.orig" "${WORK}/devices.txt"

finish
