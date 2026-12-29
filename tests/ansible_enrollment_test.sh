#!/bin/bash
# Ansible roles: the checks of the settings of the node enrollment of both roles: the token, the CURVE keys, the cleanup,
# the unavailable devices, the WireGuard tunnel and the private network to MCloud.
source "$(dirname "$0")/lib.sh"
# shellcheck source=ansible_lib.sh
source "${REPO}/tests/ansible_lib.sh"

section "settings of the node enrollment"
for role in devices mac-devices; do
  for setting in MCLOUD_NODE_TOKEN STF_PROVIDER_HOST PUBLIC_IP STF_PROVIDER_CONNECT_SUB SELENIUM_HUB_HOST STF_ZMQ_CURVE_SERVER_PUBLIC_KEY STF_ZMQ_CURVE_SECRET_KEY; do
    extra="{\"${setting}\": \" \"}"
    check_contains "${role}: a blank ${setting} fails" "are missing or invalid in config/settings.yml: ${setting}." \
      "$(playbook "$role" --tags validate --extra-vars "$extra")"
  done
  check_contains "${role}: the settings of join pass" "The settings of the node enrollment are set." "$(playbook "$role" --tags validate)"
  # the JSON in variables: bash 3.2 misparses the escaped quotes of a command substitution in double quotes
  extra='{"MCLOUD_NODE_TOKEN": "mcn1.Bad_Label.x"}'
  check_contains "${role}: an invalid token fails" "are missing or invalid in config/settings.yml: MCLOUD_NODE_TOKEN." \
    "$(playbook "$role" --tags validate --extra-vars "$extra")"
  extra='{"STF_PROVIDER_CLEANUP": "yes"}'
  check_contains "${role}: an invalid setting of the cleanup fails" \
    "STF_PROVIDER_CLEANUP of config/settings.yml is empty (the default of mcloud-device), true or false, not 'yes'" \
    "$(playbook "$role" --tags validate --extra-vars "$extra")"
  check_contains "${role}: the settings of the cleanup pass" "The setting of the cleanup is valid." \
    "$(playbook "$role" --tags validate)"
  check_contains "${role}: the settings of the unavailable devices and of the devices watchdog pass" \
    "The settings of the unavailable devices and of the devices watchdog are valid." \
    "$(playbook "$role" --tags validate --extra-vars '{"DEVICE_UNAVAILABLE_TIMEOUT": 0, "DEVICES_WATCHDOG_INTERVAL": 0}')"
  # WIRELESS_WATCHDOG_INTERVAL: the setting of an earlier version
  for extra in '{"DEVICE_UNAVAILABLE_TIMEOUT": "10m"}' '{"DEVICE_UNAVAILABLE_TIMEOUT": -1}' '{"DEVICES_WATCHDOG_INTERVAL": ""}' \
    '{"DEVICES_WATCHDOG_INTERVAL": "5m"}' '{"WIRELESS_WATCHDOG_INTERVAL": "5m"}'; do
    check_contains "${role}: ${extra} fails" "DEVICE_UNAVAILABLE_TIMEOUT of config/settings.yml is empty (the default of the connector) or the seconds" \
      "$(playbook "$role" --tags validate --extra-vars "$extra")"
  done
  check_contains "${role}: the settings of the pair watchdog pass" "The settings of the pair watchdog are valid." \
    "$(playbook "$role" --tags validate --extra-vars '{"PAIR_WATCHDOG_INTERVAL": 0, "PAIR_REPAIR_INTERVAL": 0}')"
  for extra in '{"PAIR_WATCHDOG_INTERVAL": "5m"}' '{"PAIR_REPAIR_INTERVAL": -1}'; do
    check_contains "${role}: ${extra} fails" "PAIR_WATCHDOG_INTERVAL of config/settings.yml is the seconds (0: off)" \
      "$(playbook "$role" --tags validate --extra-vars "$extra")"
  done
  check_contains "${role}: the tunnel is off by default" "The WireGuard tunnel to MCloud is off." "$(playbook "$role" --tags validate)"
  check_contains "${role}: the tunnel without its settings fails" \
    "WG_ENABLED is true, the settings of the WireGuard tunnel are missing or invalid in config/settings.yml: WG_PRIVATE_KEY, WG_SERVER_PUBLIC_KEY, WG_ADDRESS, WG_SERVER_ADDRESS, WG_ENDPOINT, STF_PROVIDER_HOST" \
    "$(playbook "$role" --tags validate --extra-vars '{"WG_ENABLED": true}')"
  check_contains "${role}: the settings of the tunnel pass" "The settings of the WireGuard tunnel are valid." \
    "$(playbook "$role" --tags validate --extra-vars "$wireguard")"
  check_contains "${role}: without the tunnel the private addresses pass" \
    "The traffic to MCloud without the WireGuard tunnel stays in a private network." "$(playbook "$role" --tags validate)"
  check_contains "${role}: the tunnel needs no private network" "The traffic to MCloud goes through the WireGuard tunnel." \
    "$(playbook "$role" --tags validate --extra-vars "$(sed 's/"STF_PROVIDER_HOST": "[^"]*"/"STF_PROVIDER_HOST": "10.234.0.2", "SELENIUM_HUB_HOST": "1.2.3.4"/' <<< "$wireguard")")"
  output="$(playbook "$role" --tags validate --extra-vars '{"SELENIUM_HUB_HOST": "1.2.3.4"}')"
  check_contains "${role}: without the tunnel a public MCloud fails" \
    "WG_ENABLED is false and the traffic to MCloud is not in a private network (1.2.3.4 public 1.2.3.4)" "$output"
  check_contains "${role}: without the tunnel a public MCloud: the deploy stops" "failed=1" "$output"
  check_contains "${role}: without the tunnel a public address of the host fails" "(1.2.3.5 public 1.2.3.5)" \
    "$(playbook "$role" --tags validate --extra-vars '{"STF_PROVIDER_HOST": "1.2.3.5"}')"
  check_contains "${role}: without the tunnel a name that is not resolved fails" "(mcloud.invalid unresolved)" \
    "$(playbook "$role" --tags validate --extra-vars '{"SELENIUM_HUB_HOST": "mcloud.invalid"}')"
  output="$(playbook "$role" --tags validate --extra-vars '{"SELENIUM_HUB_HOST": "1.2.3.4", "MCLOUD_ALLOW_PLAINTEXT_NODE": true}')"
  check_contains "${role}: MCLOUD_ALLOW_PLAINTEXT_NODE deploys it" "failed=0" "$output"
  check_contains "${role}: MCLOUD_ALLOW_PLAINTEXT_NODE warns" "WARNING: MCLOUD_ALLOW_PLAINTEXT_NODE is true and the traffic to MCloud is not in a private network (1.2.3.4 public 1.2.3.4)" "$output"
  extra="$(sed 's/"WG_ENDPOINT": "[^"]*"/"WG_ENDPOINT": "mcloud.example.com:70000"/' <<< "$wireguard")"
  check_contains "${role}: an invalid endpoint of the tunnel fails" "invalid in config/settings.yml: WG_ENDPOINT (" \
    "$(playbook "$role" --tags validate --extra-vars "$extra")"
  extra="$(sed 's/"WG_ADDRESS": "[^"]*"/"WG_ADDRESS": "10.234.0.2\\n[Peer]"/' <<< "$wireguard")"
  check_contains "${role}: a line of the config in a setting of the tunnel fails" "invalid in config/settings.yml: WG_ADDRESS, STF_PROVIDER_HOST (" \
    "$(playbook "$role" --tags validate --extra-vars "$extra")"
  check_contains "${role}: an invalid key of the server fails" "must be the 64 hex characters" \
    "$(playbook "$role" --tags validate --extra-vars "STF_ZMQ_CURVE_SERVER_PUBLIC_KEY=abc")"
  check_contains "${role}: an invalid key of the host fails" "must be the 64 hex characters" \
    "$(playbook "$role" --tags validate --extra-vars "STF_ZMQ_CURVE_SECRET_KEY=${server_key}0")"
done

finish
