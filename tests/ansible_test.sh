#!/bin/bash
# Ansible roles: the playbook of both OS, registerDevices tag, duplicates check, prechecks and file tasks of the role of
# the current OS (check mode): the pin of the TLS key, the devices watchdog, the autostart and the WireGuard tunnel. The
# other tests/ansible_*_test.sh: the settings of the devices and of the node enrollment, the download and the templates.
source "$(dirname "$0")/lib.sh"
# shellcheck source=ansible_lib.sh
source "${REPO}/tests/ansible_lib.sh"

section "the playbook of both OS"
# the tasks tagged always only: the check of the OS and the group of the host
output="$(cd "$REPO" && ansible-playbook --inventory hosts agent.yml --tags never < /dev/null 2>&1)"
check_contains "agent.yml: the OS is compatible" "OS is compatible: $(uname)" "$output"
check_contains "agent.yml: the tasks tagged always pass without settings and devices" "failed=0" "$output"
check_contains "agent.yml: the play of the OS has the host" "PLAY [Deploy MCloud agent for the Android and iOS devices of a $([[ "$OS_ROLE" == devices ]] && echo "Linux server" || echo "macOS host")]" "$output"
check_contains "agent.yml: the play of the other OS has no host" "skipping: no hosts matched" "$output"
check_not_contains "agent.yml: the groups of the OS are declared" "Could not match supplied host pattern" "$output"
tasks="$(cd "$REPO" && ansible-playbook --inventory hosts agent.yml --list-tasks --tags registerDevices 2>&1)"
check_contains "agent.yml: the role of Linux" "devices : Copy rules file" "$tasks"
check_contains "agent.yml: the role of macOS" "mac-devices : Copy 'zebrunner-device-listener' script file" "$tasks"
check_contains "devices.yml of the earlier commands imports agent.yml" "Group the hosts by their OS" \
  "$(cd "$REPO" && ansible-playbook --inventory hosts devices.yml --list-tasks 2>&1)"

section "registerDevices tag"
for role in devices mac-devices; do
  tasks="$(playbook "$role" --list-tasks --tags registerDevices)"
  check_contains "${role}: the tag selects the prechecks" "Check OS compatibility" "$tasks"
  check_contains "${role}: the tag selects the files" "Copy 'zebrunner-farm' script file" "$tasks"
  check_contains "${role}: the tag selects the duplicates check" "Check for duplicate device IDs or names" "$tasks"
  check_contains "${role}: the tag selects the enrollment settings check" "Check the settings of the node enrollment" "$tasks"
done

section "duplicates check"
for role in devices mac-devices; do
  while IFS='=' read -r devices expected; do
    output="$(playbook "$role" --tags dedup --extra-vars "{\"devices\": ${devices}}")"
    check_contains "${role}: ${devices}" "$expected" "$output"
  done << 'EOF'
[{"id": "abc", "name": "A"}]=All device IDs and names are unique.
[{"id": "abc", "name": "A"}, {"id": "def", "name": "B"}]=All device IDs and names are unique.
[{"id": 12345, "name": "A"}, {"id": "12345 ", "name": "B"}]=Duplicate IDs: ['12345']
[{"id": "abc", "name": "A"}, {"id": " abc ", "name": "B"}]=Duplicate IDs: ['abc']
[{"id": "abc", "name": "iPhone 8"}, {"id": "def", "name": "iPhone_8"}]=Duplicate Names: ['iPhone_8']
EOF
done

section "prechecks of ${OS_ROLE}"
output="$(playbook "$OS_ROLE" --check --tags precheck)"
check_contains "OS is compatible" "OS is compatible: $(uname)" "$output"
check_contains "setup is done" "Setup is ready" "$output"
check_contains "no settings of an earlier version" "No settings of an earlier version." "$output"
check_contains "prechecks pass" "failed=0" "$output"
check_contains "the settings of the node enrollment pass" "The settings of the node enrollment are set." "$output"
check_contains "the CURVE keys pass" "The CURVE keys of ZeroMQ are valid." "$output"
for file in settings devices; do
  mv "${WORK}/play-${OS_ROLE}/config/${file}.yml" "${WORK}/${file}.yml"
  check_contains "missing config/${file}.yml fails" "You have to set up services in advance using: ./zebrunner.sh setup!" \
    "$(playbook "$OS_ROLE" --check --tags precheck)"
  mv "${WORK}/${file}.yml" "${WORK}/play-${OS_ROLE}/config/${file}.yml"
done
mkdir -p "${WORK}/play-${OS_ROLE}/roles/${OS_ROLE}/vars"
cp "${WORK}/play-${OS_ROLE}/config/settings.yml" "${WORK}/play-${OS_ROLE}/roles/${OS_ROLE}/vars/main.yml"
check_contains "the settings of an earlier version fail" \
  "roles/${OS_ROLE}/vars/main.yml of an earlier version overrides config/: ./zebrunner.sh migrate moves its settings to config/settings.yml" \
  "$(playbook "$OS_ROLE" --check --tags precheck)"
rm -rf "${WORK}/play-${OS_ROLE}/roles/${OS_ROLE}/vars"
output="$(playbook "$OS_ROLE" --check --tags precheck --extra-vars "@${REPO}/config/settings.yml.original")"
check_contains "the example settings fail without the enrollment" \
  "missing or invalid in config/settings.yml: MCLOUD_NODE_TOKEN, STF_PROVIDER_HOST, PUBLIC_IP" "$output"
check_contains "the enrollment sets them" "Enroll this host with ./zebrunner.sh join" "$output"

section "file tasks of ${OS_ROLE} (check mode)"
# the folder of the bash completions of the test: the system one is of root (Linux), the one of Homebrew of the user
mkdir -p "${WORK}/bash_completion.d"
output="$(playbook "$OS_ROLE" --check --tags files --extra-vars "common_farm_completion_dir=${WORK}/bash_completion.d")"
check_contains "file tasks pass" "failed=0" "$output"
check_contains "zebrunner-farm is deployed" "Copy 'zebrunner-farm' script file" "$output"
check_contains "the scripts zebrunner-farm sources are copied, owned by root" "TASK [common : Copy the scripts 'zebrunner-farm' sources and runs]" "$output"
if [[ "$OS_ROLE" == "mac-devices" ]]; then
  check_contains "usbmuxd_watch binary is copied, not templated" "Copy 'usbmuxd_watch' binary file" "$output"
  completion_task="Copy the bash completion of 'zebrunner-farm' into the folder of Homebrew"
else
  completion_task="Copy the bash completion of 'zebrunner-farm'"
fi
check_contains "the completion of zebrunner-farm is deployed into the folder of bash-completion" \
  "TASK [common : ${completion_task}] **"$'\n'"changed: [localhost]" "$(sed -E 's/\*+$/**/' <<< "$output")"
output="$(playbook "$OS_ROLE" --check --tags files --start-at-task "Check the folder of the bash completions" \
  --extra-vars "common_farm_completion_dir=${WORK}/no-bash-completion")"
check_contains "without bash-completion the deploy passes" "failed=0" "$output"
check_not_contains "without bash-completion the completion is not deployed" "changed: [localhost]" \
  "$(sed -n "/${completion_task}/,/^\$/p" <<< "$output")"

section "the pin of the TLS key of MCloud for the containers of STF (check mode)"
# the deploy decides it (README.md#tls-of-mcloud): patch/tlstrust.py of a stub agent prints the pinned chain of a
# self-signed certificate (state "pinned") or nothing for a certificate of a public CA
mkdir -p "${WORK}/agent-tls/patch"
for script in "${REPO}"/patch/*; do
  ln -s "$script" "${WORK}/agent-tls/patch/"
done
rm -f "${WORK}/agent-tls/patch/tlstrust.py"
cat > "${WORK}/agent-tls/patch/tlstrust.py" << EOF
import sys
if open("${WORK}/tls-state").read().strip() == "pinned":
    print("-----BEGIN CERTIFICATE-----")
EOF
tls_pin="$(printf '%043d' 0 | tr 0 p)="
tls_deploy() {
  playbook "$OS_ROLE" --check --diff --tags files --start-at-task "Find the certificate of MCloud the containers of STF trust" \
    --extra-vars "agent_dir=${WORK}/agent-tls common_farm_completion_dir=${WORK}/bash_completion.d" \
    --extra-vars "PUBLIC_IP_PROTOCOL=https MCLOUD_TLS_PIN=${tls_pin}" "$@"
}
echo pinned > "${WORK}/tls-state"
output="$(tls_deploy)"
check_contains "a self-signed certificate: the deploy passes" "failed=0" "$output"
check_contains "a self-signed certificate: the containers of STF get the pin" "+STF_TLS_PINNED=true" "$output"
check_contains "a self-signed certificate: doctor and mdm use the pin" "+MCLOUD_TLS_PUBLIC=false" "$output"
check_contains "a self-signed certificate: the deploy tells the pin" "and send the node token to its pinned key only" "$output"
check_not_contains "a self-signed certificate: the pin is used" "TLS pin not used" "$output"
check_contains "STF_TLS_PIN false: no pin for a self-signed certificate" "+STF_TLS_PINNED=false" \
  "$(tls_deploy --extra-vars "STF_TLS_PIN=false")"
echo public > "${WORK}/tls-state"
output="$(tls_deploy)"
check_contains "a certificate of a public CA: the deploy passes" "failed=0" "$output"
check_contains "a certificate of a public CA: the containers of STF get no pin" "+STF_TLS_PINNED=false" "$output"
check_contains "a certificate of a public CA: doctor and mdm verify it with the CAs of the system" "+MCLOUD_TLS_PUBLIC=true" "$output"
check_contains "a certificate of a public CA: the deploy tells the pin is not used" \
  "public certificate, TLS pin not used: a public CA signs the certificate of MCloud for mcloud.example.com" "$output"
output="$(tls_deploy --extra-vars "STF_TLS_INSECURE=true")"
check_contains "STF_TLS_INSECURE: the containers of STF verify the pinned key only, also of a certificate of a public CA" \
  "+STF_TLS_PINNED=true" "$output"
check_contains "STF_TLS_INSECURE: doctor and mdm use the pin" "+MCLOUD_TLS_PUBLIC=false" "$output"
check_not_contains "STF_TLS_INSECURE: no certificate for the containers" "+MCLOUD_CA_PEM='-----BEGIN" "$output"

section "devices watchdog of ${OS_ROLE} (check mode)"
tasks="$(playbook "$OS_ROLE" --list-tasks --tags watchdog)"
if [[ "$OS_ROLE" == "devices" ]]; then
  check_contains "Linux: the timer of the devices watchdog is deployed" "Start the timer of the devices watchdog (mcloud-devices-watchdog.timer)" "$tasks"
  check_contains "Linux: the timer of the devices watchdog is removed without devices" "Remove the units of the devices watchdog" "$tasks"
  check_contains "Linux: the timer of the wireless watchdog of an earlier version is removed" \
    "Remove the units of the wireless watchdog of an earlier version" "$tasks"
  watchdog_task="Copy the units of the devices watchdog"
else
  check_contains "macOS: the launch agent of the devices watchdog is loaded" "Load ZebrunnerDevicesWatchdog agent via launchctl" "$tasks"
  check_contains "macOS: the launch agent of the devices watchdog is removed without devices" \
    "Remove ZebrunnerDevicesWatchdog.plist without devices" "$tasks"
  check_contains "macOS: the launch agent of the wireless watchdog of an earlier version is removed" \
    "Remove ZebrunnerWirelessWatchdog.plist of an earlier version" "$tasks"
  watchdog_task="Copy ZebrunnerDevicesWatchdog.plist into LaunchAgents"
fi
wireless_device='{"devices": [{"id": "a", "name": "WiFi", "os": "android", "appium_port": 1, "adb_port": 2, "min_port": 3, "max_port": 6, "connection": "wireless"}]}'
usb_device='{"devices": [{"id": "a", "name": "A", "os": "ios", "appium_port": 1, "adb_port": 2, "min_port": 3, "max_port": 6}]}'
# task_result <name of the task> <output of the playbook>: the first result line of the task
task_result() {
  grep -A1 -F ": ${1}]" <<< "$2" | grep -v '^TASK' | head -1
}
output="$(playbook "$OS_ROLE" --check --tags files --extra-vars "$wireless_device" --extra-vars "common_farm_completion_dir=${WORK}/bash_completion.d")"
check_contains "a wireless device: the tasks pass" "failed=0" "$output"
check_contains "a wireless device: the devices watchdog is deployed" "changed: [localhost]" "$(task_result "$watchdog_task" "$output")"
output="$(playbook "$OS_ROLE" --check --tags files --extra-vars "$usb_device" --extra-vars "common_farm_completion_dir=${WORK}/bash_completion.d")"
check_contains "a USB device: the devices watchdog is deployed" "changed: [localhost]" "$(task_result "$watchdog_task" "$output")"
output="$(playbook "$OS_ROLE" --check --tags files --extra-vars '{"devices": []}' --extra-vars "common_farm_completion_dir=${WORK}/bash_completion.d")"
check_contains "no device: the devices watchdog is not deployed" "skipping: [localhost]" "$(task_result "$watchdog_task" "$output")"
for interval in DEVICES_WATCHDOG_INTERVAL WIRELESS_WATCHDOG_INTERVAL; do
  output="$(playbook "$OS_ROLE" --check --tags files --extra-vars "$usb_device" --extra-vars "{\"${interval}\": 0}" \
    --extra-vars "common_farm_completion_dir=${WORK}/bash_completion.d")"
  check_contains "${interval} 0: the devices watchdog is not deployed" "skipping: [localhost]" \
    "$(task_result "$watchdog_task" "$output")"
done

section "pair watchdog of ${OS_ROLE} (check mode)"
tasks="$(playbook "$OS_ROLE" --list-tasks --tags watchdog)"
if [[ "$OS_ROLE" == "devices" ]]; then
  check_contains "Linux: the timer of the pair watchdog is deployed" "Start the timer of the pair watchdog (mcloud-pair-watchdog.timer)" "$tasks"
  check_contains "Linux: the timer of the pair watchdog is removed without iOS devices" "Remove the units of the pair watchdog" "$tasks"
  pair_task="Copy the units of the pair watchdog"
else
  check_contains "macOS: the launch agent of the pair watchdog is loaded" "Load ZebrunnerPairWatchdog agent via launchctl" "$tasks"
  check_contains "macOS: the launch agent of the pair watchdog is removed without iOS devices" \
    "Remove ZebrunnerPairWatchdog.plist without iOS devices" "$tasks"
  pair_task="Copy ZebrunnerPairWatchdog.plist into LaunchAgents"
fi
output="$(playbook "$OS_ROLE" --check --tags files --extra-vars "$usb_device" --extra-vars "common_farm_completion_dir=${WORK}/bash_completion.d")"
check_contains "an iOS device: the pair watchdog is deployed" "changed: [localhost]" "$(task_result "$pair_task" "$output")"
output="$(playbook "$OS_ROLE" --check --tags files --extra-vars "$wireless_device" --extra-vars "common_farm_completion_dir=${WORK}/bash_completion.d")"
check_contains "no iOS device: the pair watchdog is not deployed" "skipping: [localhost]" "$(task_result "$pair_task" "$output")"
output="$(playbook "$OS_ROLE" --check --tags files --extra-vars "$usb_device" --extra-vars '{"PAIR_WATCHDOG_INTERVAL": 0}' \
  --extra-vars "common_farm_completion_dir=${WORK}/bash_completion.d")"
check_contains "PAIR_WATCHDOG_INTERVAL 0: the pair watchdog is not deployed" "skipping: [localhost]" "$(task_result "$pair_task" "$output")"

section "metrics of ${OS_ROLE} (check mode)"
tasks="$(playbook "$OS_ROLE" --list-tasks --tags metrics)"
if [[ "$OS_ROLE" == "devices" ]]; then
  check_contains "Linux: the service of the metrics is started" "Start the metrics (mcloud-metrics.service)" "$tasks"
  check_contains "Linux: the service of the metrics is removed without the metrics" "Remove the unit and the token of the metrics" "$tasks"
  metrics_task="Copy the unit of the metrics (mcloud-metrics.service)"
else
  check_contains "macOS: the launch agent of the metrics is loaded" "Load ZebrunnerMetrics agent via launchctl" "$tasks"
  check_contains "macOS: the launch agent of the metrics is removed without the metrics" \
    "Remove ZebrunnerMetrics.plist without the metrics" "$tasks"
  metrics_task="Copy ZebrunnerMetrics.plist into LaunchAgents"
fi
mkdir -p "${WORK}/farm-env"
metrics_on='{"METRICS_ENABLED": true, "METRICS_TOKEN": "0123456789abcdef0123456789abcdef-token"}'
output="$(playbook "$OS_ROLE" --check --tags files --extra-vars "$metrics_on" --extra-vars "common_farm_env_dir=${WORK}/farm-env" \
  --extra-vars "common_farm_completion_dir=${WORK}/bash_completion.d")"
check_contains "the metrics on: the tasks pass" "failed=0" "$output"
check_contains "the metrics on: the exporter is deployed" "changed: [localhost]" "$(task_result "$metrics_task" "$output")"
check_not_contains "the token is not in the output of the deploy" "0123456789abcdef0123456789abcdef-token" "$output"
output="$(playbook "$OS_ROLE" --check --tags files --extra-vars "common_farm_env_dir=${WORK}/farm-env" \
  --extra-vars "common_farm_completion_dir=${WORK}/bash_completion.d")"
check_contains "the metrics off by default: the exporter is not deployed" "skipping: [localhost]" "$(task_result "$metrics_task" "$output")"
for setting in '{"METRICS_ENABLED": true}' '{"METRICS_ENABLED": true, "METRICS_TOKEN": "short"}' \
  '{"METRICS_ENABLED": true, "METRICS_TOKEN": "0123456789abcdef0123456789abcdef \"x"}' \
  "{\"METRICS_ENABLED\": true, \"METRICS_TOKEN\": \"0123456789abcdef0123456789abcdef-token\", \"METRICS_PORT\": 80}" \
  "{\"METRICS_ENABLED\": true, \"METRICS_TOKEN\": \"0123456789abcdef0123456789abcdef-token\", \"METRICS_ADDRESS\": \"host-1\"}" \
  '{"METRICS_ENABLED": "yes"}'; do
  check_contains "the settings of the metrics are checked: ${setting}" "The metrics of config/settings.yml (README.md#metrics)" \
    "$(playbook "$OS_ROLE" --check --tags precheck --extra-vars "$setting")"
done

section "autostart of ${OS_ROLE} (check mode)"
# AUTOSTART of the settings (README.md#autostart): true installs the autostart, false removes it, empty keeps it
if [[ "$OS_ROLE" == "devices" ]]; then
  autostart_install="Copy the unit of the autostart (mcloud-farm.service)"
  autostart_remove="Remove the unit of the autostart"
  check_contains "Linux: the autostart is enabled for the next boot" "Enable the autostart for the next boot (mcloud-farm.service)" \
    "$(playbook "$OS_ROLE" --list-tasks --tags autostart)"
else
  autostart_install="Copy ZebrunnerFarmStart.plist into LaunchAgents"
  autostart_remove="Remove ZebrunnerFarmStart.plist"
fi
output="$(playbook "$OS_ROLE" --check --tags autostart)"
check_contains "AUTOSTART true of the example settings: the tasks pass" "failed=0" "$output"
check_contains "AUTOSTART true of the example settings: the autostart is installed" "changed: [localhost]" "$(task_result "$autostart_install" "$output")"
check_contains "AUTOSTART true: nothing is removed" "skipping: [localhost]" "$(task_result "$autostart_remove" "$output")"
output="$(playbook "$OS_ROLE" --check --tags autostart --extra-vars '{"AUTOSTART": false}')"
check_contains "AUTOSTART false: the tasks pass" "failed=0" "$output"
check_contains "AUTOSTART false: the autostart is not installed" "skipping: [localhost]" "$(task_result "$autostart_install" "$output")"
check_not_contains "AUTOSTART false: the autostart is removed" "skipping: [localhost]" "$(task_result "$autostart_remove" "$output")"
output="$(playbook "$OS_ROLE" --check --tags autostart --extra-vars '{"AUTOSTART": ""}')"
check_contains "AUTOSTART empty (the settings of an earlier version): the tasks pass" "failed=0" "$output"
check_contains "AUTOSTART empty: the autostart is kept as it is" "skipping: [localhost]" "$(task_result "$autostart_install" "$output")"
check_contains "AUTOSTART empty: nothing is removed" "skipping: [localhost]" "$(task_result "$autostart_remove" "$output")"
output="$(playbook "$OS_ROLE" --check --tags autostart --extra-vars '{"AUTOSTART": null}')"
check_contains "AUTOSTART without a value: the autostart is kept as it is" "skipping: [localhost]" "$(task_result "$autostart_install" "$output")"
check_contains "AUTOSTART of another value is refused" "AUTOSTART of config/settings.yml must be true, false or empty" \
  "$(playbook "$OS_ROLE" --check --tags autostart --extra-vars AUTOSTART=maybe)"

section "WireGuard tunnel of ${OS_ROLE} (check mode)"
tasks="$(playbook "$OS_ROLE" --list-tasks --tags registerDevices)"
check_contains "the tunnel is deployed by the role of the OS" "Copy the WireGuard config of the tunnel to MCloud" "$tasks"
check_contains "the tunnel is removed by the role of the OS" \
  "$([[ "$OS_ROLE" == devices ]] && echo "Stop and disable the tunnel to MCloud (wg-quick@mcloud-node)" || echo "Remove the launch daemon and the WireGuard config")" "$tasks"
if [[ "$OS_ROLE" == "devices" ]]; then
  check_contains "Linux: docker starts after the tunnel" "Start docker after the tunnel to MCloud at the boot" "$tasks"
  check_contains "Linux: the unit of the devices once the tunnel is up" "Copy the unit of the devices once the tunnel to MCloud is up (mcloud-wireguard-up)" "$tasks"
  check_contains "Linux: without the tunnel the order of docker goes" "Remove the unit of the devices of the tunnel and the order of docker after it" "$tasks"
fi
output="$(playbook "$OS_ROLE" --check --tags wireguard)"
check_contains "the tunnel off: the tasks pass" "failed=0" "$output"
check_contains "the tunnel off: nothing changes on a host without it" "changed=0" "$output"
if [[ "$OS_ROLE" == "mac-devices" ]]; then
  # the config of the tunnel is not written in check mode, the brew of the host is not run (a command)
  output="$(playbook "$OS_ROLE" --check --tags wireguard --extra-vars "$wireguard")"
  check_contains "the tunnel on: the tasks pass" "failed=0" "$output"
  check_contains "the tunnel on: the config is deployed" "TASK [common : Copy the WireGuard config of the tunnel to MCloud]" "$output"
  check_not_contains "the tunnel on: the private key is not shown" "$(printf '%042d' 0 | tr 0 P)A=" \
    "$(playbook "$OS_ROLE" --check --diff --tags wireguard --extra-vars "$wireguard")"
else
  skip_check "the tunnel on in check mode" "apt of the runner"
fi

finish
