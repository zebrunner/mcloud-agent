#!/bin/bash
# zebrunner-farm of both roles (tests/farm_lib.sh): the environment of the containers, the recordings, the secrets, the
# variables of the containers of the env files and the handling of the macOS device listener.
source "$(dirname "$0")/lib.sh"
# shellcheck source=farm_lib.sh
source "${REPO}/tests/farm_lib.sh"

section "the environment of the containers"
for role in devices mac-devices; do
  render_farm "$role" "${WORK}/farm-${role}.env" --extra-vars "STF_API_URL=https://mcloud.example.com/api/v1" || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
  # <name>:<container prefix> of an Android and an iOS device
  for device in WiFi:device-WiFi-192.168.1.50 AppleTV:device-AppleTV-aaaa1111; do
    setup_case
    farm "$role" start "${device%%:*}" > /dev/null
    appium="$(run_args "${device#*:}-appium")"
    check_contains "${role}: ${device%%:*}: appium reports the errors of the device to STF" \
      "|STF_API_URL=https://mcloud.example.com/api/v1|" "$appium"
    check_not_contains "${role}: ${device%%:*}: appium gets no access token of an admin of STF" "STF_AUTH_TOKEN" "$appium"
    check_contains "${role}: ${device%%:*}: appium knows the location for the recording card" "|DEVICE_LOCATION=loc|" "$appium"
    for env in RETAIN_TASK CUSTOM_NODE_CONFIG ANDROID_DEVICE=; do
      check_not_contains "${role}: ${device%%:*}: appium gets no ${env%=}, it does not read it" "|${env}" "$appium"
    done
  done
  setup_case
  farm "$role" start WiFi > /dev/null
  stf="$(run_args device-WiFi-192.168.1.50-stf)"
  check_not_contains "${role}: a public CA: STF gets no certificate of MCloud" "MCLOUD_CA_PEM" "$stf"
  check_not_contains "${role}: STF verifies the certificate of MCloud by default" "NODE_TLS_REJECT_UNAUTHORIZED" "$stf"
  appium="$(run_args device-WiFi-192.168.1.50-appium)"
  check_not_contains "${role}: a public CA: appium gets no certificate of MCloud" "MCLOUD_CA_PEM" "$appium"
  check_not_contains "${role}: appium verifies the certificate of MCloud by default" "STF_TLS_INSECURE" "$appium"
  pem=$'-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----'
  render_farm "$role" "${WORK}/farm-${role}.env" --extra-vars "{\"common_farm_tls\": {\"stdout\": \"${pem//$'\n'/\\n}\"}}" || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
  setup_case
  farm "$role" start WiFi > /dev/null
  check_contains "${role}: the pinned certificate of MCloud goes to STF" "|-e|MCLOUD_CA_PEM|" \
    "$(run_args device-WiFi-192.168.1.50-stf)"
  # the log of the environment has one line per call: the first line of the PEM
  check_contains "${role}: the certificate is in the environment of docker" "|MCLOUD_CA_PEM=-----BEGIN CERTIFICATE-----" \
    "$(run_env device-WiFi-192.168.1.50-stf)"
  check_contains "${role}: appium trusts the pinned certificate of MCloud for STF_API_URL" "|-e|MCLOUD_CA_PEM|" \
    "$(run_args device-WiFi-192.168.1.50-appium)"
  check_contains "${role}: the certificate is in the environment of docker of appium" \
    "|MCLOUD_CA_PEM=-----BEGIN CERTIFICATE-----" "$(run_env device-WiFi-192.168.1.50-appium)"
  render_farm "$role" "${WORK}/farm-${role}.env" --extra-vars "STF_TLS_INSECURE=true" || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
  setup_case
  farm "$role" start WiFi > /dev/null
  check_contains "${role}: STF_TLS_INSECURE: STF does not verify the certificate" "|-e|NODE_TLS_REJECT_UNAUTHORIZED=0|" \
    "$(run_args device-WiFi-192.168.1.50-stf)"
  appium="$(run_args device-WiFi-192.168.1.50-appium)"
  check_contains "${role}: STF_TLS_INSECURE: appium does not verify the certificate of STF_API_URL" \
    "|-e|STF_TLS_INSECURE=true|" "$appium"
  check_not_contains "${role}: STF_TLS_INSECURE: appium verifies its other requests (the downloads of the apps)" \
    "NODE_TLS_REJECT_UNAUTHORIZED" "$appium"
  # the peer filter of the connectors (CONNECTOR_PEER_FILTER, README.md#docker-network)
  render_farm "$role" "${WORK}/farm-${role}.env" || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
  setup_case
  farm "$role" start WiFi iPhoneWiFi > /dev/null
  for device in WiFi-192.168.1.50 iPhoneWiFi-bbbb2222; do
    check_contains "${role}: ${device%%-*}: only the stf and appium of the device reach its connector" \
      "|-e|CONNECTOR_PEERS=stf,appium|" "$(run_args "device-${device}-connector")"
    for container in stf appium; do
      check_contains "${role}: ${device%%-*}: ${container} has its alias on the network of the device" \
        "|--net=device-${device}|--network-alias|${container}|" "$(run_args "device-${device}-${container}")"
    done
    check "${role}: ${device%%-*}: the connector has NET_ADMIN once" "1" \
      "$(run_args "device-${device}-connector" | grep -o -- '--cap-add=NET_ADMIN' | wc -l | tr -d ' ')"
    for container in stf appium; do
      check_not_contains "${role}: ${device%%-*}: ${container} gets no NET_ADMIN" "NET_ADMIN" "$(run_args "device-${device}-${container}")"
    done
  done
  render_farm "$role" "${WORK}/farm-${role}.env" --extra-vars "CONNECTOR_PEER_FILTER=false" || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
  setup_case
  farm "$role" start WiFi > /dev/null
  check_not_contains "${role}: CONNECTOR_PEER_FILTER false: no peer filter" "CONNECTOR_PEERS" \
    "$(run_args device-WiFi-192.168.1.50-connector)"
  render_farm "$role" "${WORK}/farm-${role}.env" || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
  setup_case
  farm "$role" start WiFi > /dev/null
  connector="$(run_args device-WiFi-192.168.1.50-connector)"
  check_contains "${role}: the Android connector is created" "|ANDROID_DEVICE=192.168.1.50:5555|" "$connector"
  for env in PLATFORM_NAME DEVICE_UDID; do
    check_not_contains "${role}: the Android connector gets no ${env}, it does not read it" "|${env}=" "$connector"
  done
  # the pin of the TLS key of MCloud (STF_TLS_PINNED the deploy decides: STF_TLS_PIN and a self-signed or private-CA
  # certificate, README.md#tls-of-mcloud)
  tls_pin="$(printf '%043d' 0 | tr 0 p)="
  check_not_contains "${role}: no pin without the join: STF verifies the certificate as before" "MCLOUD_TLS_PIN" \
    "$(run_args device-WiFi-192.168.1.50-stf)"
  for case in "https|true|self-signed|yes" "https|false|public|no" "http|true|self-signed|no"; do
    IFS='|' read -r protocol pinned certificate expected <<< "$case"
    render_farm "$role" "${WORK}/farm-${role}.env" \
      --extra-vars "MCLOUD_TLS_PIN=${tls_pin} common_farm_tls_pinned=${pinned} PUBLIC_IP_PROTOCOL=${protocol}" || exit 1
    sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
    setup_case
    farm "$role" start WiFi > /dev/null
    for container in stf appium; do
      if [[ "$expected" == yes ]]; then
        check_contains "${role}: ${protocol}, a ${certificate} certificate: ${container} sends the node token to the pinned key only" \
          "|-e|MCLOUD_TLS_PIN=${tls_pin}|" "$(run_args "device-WiFi-192.168.1.50-${container}")"
      else
        check_not_contains "${role}: ${protocol}, a ${certificate} certificate: no pin for ${container}" "MCLOUD_TLS_PIN" \
          "$(run_args "device-WiFi-192.168.1.50-${container}")"
      fi
    done
  done

  render_farm "$role" "${WORK}/farm-${role}.env" || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
done
setup_case
echo "iSerial d6afc6b3a65584ca0813eb8957c6479b9b6ebb11" > "${WORK}/usb"
farm devices start iPhone_8_Plus > /dev/null
connector="$(run_args "${IPHONE}-connector")"
check_contains "Linux: the USB iPhone is passed into the connector" "|--device=/dev/${IPHONE}:" "$connector"
check_not_contains "Linux: the iOS connector gets no DEVICE_BUS, it does not read it" "|DEVICE_BUS=" "$connector"
check_not_contains "Linux: appium of a USB iPhone takes usbmuxd from the connector, not the USB device" "--device=" \
  "$(run_args "${IPHONE}-appium")"

section "recordings"
# the example settings have no S3: appium records no video, the device has no uploader
for role in devices mac-devices; do
  setup_case
  farm "$role" start WiFi > /dev/null
  check "${role}: without S3 the device has no uploader" "connector stf appium" \
    "$(calls docker | grep '^run|' | grep -o -- '--name|device-WiFi-192.168.1.50-[a-z]*' | sed 's/.*-//' | paste -s -d ' ' -)"
  check_contains "${role}: without S3 appium records no video" "|RECORD_ARTIFACTS=false|" "$(run_args device-WiFi-192.168.1.50-appium)"
  render_farm "$role" "${WORK}/farm-${role}.env" --extra-vars "S3_BUCKET=bucket S3_TENANT=tenant" || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
  setup_case
  farm "$role" start WiFi > /dev/null
  check_contains "${role}: with S3 appium records the sessions" "|RECORD_ARTIFACTS=true|" "$(run_args device-WiFi-192.168.1.50-appium)"
  check_contains "${role}: with S3 the uploader uploads them" "|S3_KEY_PATTERN=s3://bucket/tenant/artifacts/test-sessions|" \
    "$(run_args device-WiFi-192.168.1.50-uploader)"
  render_farm "$role" "${WORK}/farm-${role}.env" || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
done

section "secrets"
# the secrets of the host with the characters a shell would change; the containers of every device get them in the
# environment of docker, none of them is an argument of a process (ps shows them to every local user)
host_token="node token \$HOME"
curve_key="curve key *"
s3_key_id="access key id"
s3_secret="s3 \$ecret 'x'"
# shellcheck disable=SC2016
secrets='{"MCLOUD_NODE_TOKEN": "node token $HOME", "STF_ZMQ_CURVE_SECRET_KEY": "curve key *",
  "S3_ACCESS_KEY_ID": "access key id", "S3_SECRET": "s3 $ecret '"'x'"'",
  "S3_BUCKET": "bucket"}'
# expected_env <container>: the secrets of the container as run_env gives them
expected_env() {
  case "$1" in
  *-stf) echo "|STF_NODE_TOKEN=${host_token}|STF_ZMQ_CURVE_SECRET_KEY=${curve_key}|" ;;
  *-appium) echo "|NODE_REGISTRATION_TOKEN=${host_token}|" ;;
  *-uploader) echo "|AWS_ACCESS_KEY_ID=${s3_key_id}|AWS_SECRET_ACCESS_KEY=${s3_secret}|" ;;
  *) echo "|" ;;
  esac
}
for role in devices mac-devices; do
  render_farm "$role" "${WORK}/farm-${role}.env" --extra-vars "$secrets" || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
  setup_case
  # all the devices are plugged in, in the format of lsusb (Linux) and ioreg (macOS)
  awk -F '[=|]' '{ print "iSerial " $2; print "\"USB Serial Number\" = \"" $2 "\"" }' "${WORK}/devices.txt" > "${WORK}/usb"
  farm "$role" start > /dev/null
  containers="$(calls docker | grep '^run|' | grep -o -- '--name|[^|]*' | cut -d '|' -f 2)"
  check_contains "${role}: the devices get their uploaders" "-uploader" "$containers"
  wrong=""
  for name in $containers; do
    [[ "$(run_env "$name")" == "$(expected_env "$name")" ]] || wrong+=" ${name}: $(run_env "$name")"
  done
  check "${role}: every container gets its secrets in the environment of docker" "" "$wrong"
  for secret in "$host_token" "$curve_key" "$s3_key_id" "$s3_secret"; do
    check_not_contains "${role}: the secret '${secret}' is no argument of a process" "$secret" "$(cat "${WORK}/calls.log")"
  done

  render_farm "$role" "${WORK}/farm-${role}.env" || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
done

section "the variables of the containers"
# the env files of the deploy (README.md#container-variables): the farm one of every container, the one of a device with
# variables of its own; the last argument of docker run is the image
render_container_env '{"STF_ENV": {"STF_PROVIDER_GROUP_TIMEOUT": "7200"},
  "devices": [{"id": "192.168.1.50", "name": "WiFi", "os": "android", "env": {"appium": {"LOG_LEVEL": "debug"}}}]}' || exit 1
env_dir="${WORK}/container-env"
for role in devices mac-devices; do
  render_farm "$role" "${WORK}/farm-${role}.env" --extra-vars "S3_BUCKET=bucket" || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
  setup_case
  farm "$role" start WiFi AppleTV > /dev/null
  for container in connector:android-connector stf:stf uploader:uploader; do
    check_contains "${role}: the ${container%%:*} of an Android device takes the variables of the farm after the options of zebrunner-farm" \
      "|--env-file|${env_dir}/${container#*:}.env|public.ecr.aws/" "$(run_args "device-WiFi-192.168.1.50-${container%%:*}")"
  done
  check_contains "${role}: appium of the device takes its own variables" \
    "|--env-file|${env_dir}/device-WiFi-192.168.1.50-appium.env|public.ecr.aws/" "$(run_args device-WiFi-192.168.1.50-appium)"
  check_contains "${role}: the connector of an iOS device takes the variables of the iOS connector" \
    "|--env-file|${env_dir}/ios-connector.env|public.ecr.aws/" "$(run_args device-AppleTV-aaaa1111-connector)"
  check_contains "${role}: appium of another device takes the variables of the farm" \
    "|--env-file|${env_dir}/appium.env|public.ecr.aws/" "$(run_args device-AppleTV-aaaa1111-appium)"
  check "${role}: one env file per container" "1" "$(run_args device-AppleTV-aaaa1111-stf | grep -o -- '--env-file' | wc -l | tr -d ' ')"
  setup_case
  output="$(farm "$role" restart WiFi --dry-run)"
  check_contains "${role}: --dry-run shows the env file of a container it would create" \
    "--env-file ${env_dir}/device-WiFi-192.168.1.50-appium.env" "$output"
  check_contains "${role}: --dry-run shows a variable of the device" "device   LOG_LEVEL=debug" "$output"
  check_contains "${role}: --dry-run shows a variable of the farm" "farm     STF_PROVIDER_GROUP_TIMEOUT=7200" "$output"
  check_contains "${role}: --dry-run shows a default of the agent" "default  RECORDING_CARD=true" "$output"
done
render_container_env '{"UPLOADER_ENV": {"FINISH_TIMEOUT": 300}}' || exit 1
setup_case
echo "device-WiFi-192.168.1.50-uploader running" > "${WORK}/docker_ps"
farm devices stop WiFi > /dev/null
check_contains "stop waits for the uploads up to FINISH_TIMEOUT of the uploader" "stop|-t|310|device-WiFi-192.168.1.50-uploader" \
  "$(calls docker)"
rm -rf "$env_dir"
setup_case
farm devices start WiFi > /dev/null
check_not_contains "the deploy of an earlier version: no env file" "--env-file" "$(calls docker)"
setup_case
echo "device-WiFi-192.168.1.50-uploader running" > "${WORK}/docker_ps"
farm devices stop WiFi > /dev/null
check_contains "stop waits for the uploads up to the FINISH_TIMEOUT of the image" "stop|-t|130|device-WiFi-192.168.1.50-uploader" \
  "$(calls docker)"
for role in devices mac-devices; do
  render_farm "$role" "${WORK}/farm-${role}.env" || exit 1
  sed -i.bak "s|^MCLOUD_DEVICES=.*|MCLOUD_DEVICES=${WORK}/devices.txt|" "${WORK}/farm-${role}.env"
done

section "macOS device listener"
# -x of a USB iOS device (the ones of the listener) keeps the listener as it is: it keeps working for that device
for command in start stop down; do
  for filter in "" ios android iPhone_8_Plus "-x iPhone_8_Plus" "ios -x AppleTV" "-x Galaxy" "ios -x=iPhone_8_Plus"; do
    setup_case
    # the words of the filter are the arguments
    # shellcheck disable=SC2086
    farm mac-devices "$command" $filter > /dev/null
    expected=""
    case "$filter" in
    "" | ios | "ios -x AppleTV" | "-x Galaxy")
      [[ "$command" == "start" ]] && expected="load" || expected="unload"
      ;;
    esac
    check "${command} '${filter}' handles the listener with '${expected}'" "$expected" "$(calls launchctl | cut -d '|' -f 1 | paste -s -d ' ' -)"
  done
done

finish
