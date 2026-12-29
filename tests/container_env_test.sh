#!/bin/bash
# The variables of the containers (README.md#container-variables): roles/common/files/container_env.py (the variables
# the agent owns, the checks, the env files and their sources) and the deploy of the env files by the role of this OS.
source "$(dirname "$0")/lib.sh"
require_cmd python3
cd "$REPO" || exit 1

ENV=roles/common/files/container_env.py

# checked <JSON of settings and devices>: the output of the checks of the deploy
checked() {
  python3 "$ENV" check <<< "$1" 2>&1
}

# rendered <JSON of settings and devices> <file>: the variables of an env file of the deploy with their sources,
# `<source> NAME=value` lines
rendered() {
  python3 "$ENV" render <<< "$1" | python3 -c 'import json, sys
text = json.load(sys.stdin).get(sys.argv[1], "")
source = ""
for line in text.splitlines():
    if line.startswith("# source: "):
        source = line[10:]
    elif line and not line.startswith("#"):
        print(source, line)' "$2"
}

# with_defaults <JSON of settings>: the settings with the defaults of the agent of roles/common/defaults/main.yml, as the
# playbooks load them
with_defaults() {
  python3 -c 'import json, sys, yaml
settings = yaml.safe_load(open("roles/common/defaults/main.yml"))
data = json.loads(sys.argv[1])
print(json.dumps({"settings": {**{k: v for k, v in settings.items() if k.endswith("_ENV_DEFAULTS")}, **data.get("settings", {})},
                  "devices": data.get("devices", [])}))' "$1"
}

section "the variables the agent owns"
owned="$(python3 "$ENV" owned | cut -d ' ' -f 1)"
# every variable zebrunner-farm sets itself (-e NAME or -e NAME=value, not of a comment): a map can not override it
farm_names="$(grep -v '^ *#' roles/common/files/zebrunner-farm | grep -oE -- '-e [A-Z][A-Z0-9_]*' | cut -d ' ' -f 2 | sort -u)"
check "zebrunner-farm sets variables" "true" "$([[ "$(wc -l <<< "$farm_names")" -gt 50 ]] && echo true)"
missing=""
for name in $farm_names; do
  grep -qx -- "$name" <<< "$owned" || missing+=" ${name}"
done
check "the agent owns every variable zebrunner-farm sets" "" "$missing"
for name in PATH JAVA_HOME ANDROID_HOME APPIUM_HOME NODE_PATH APPIUM_CONFIG_DIR LOG_DIR LOG_FILE IMAGE_VERSION MJPEG_PORT \
  BROADCAST_HOST BROADCAST_PORT CHROMEDRIVER_PORT ANDROID_DEVTOOLS_PORT USBMUXD_PORT STF_PROVIDER_VNC_PORT HOST_SSH_HOST \
  HOST_SSH_PORT HOST_SSH_KEY STF_AUTH_TOKEN; do
  grep -qx -- "$name" <<< "$owned" || missing+=" ${name}"
done
check "the agent owns the paths and the ports of the images" "" "$missing"
check "WDA_WAIT_TIMEOUT of stf is the one of zebrunner-farm" "WDA_WAIT_TIMEOUT" "$(python3 "$ENV" owned STF_ENV | grep -o '^WDA_WAIT_TIMEOUT')"
check "WDA_WAIT_TIMEOUT is a setting of the iOS connector" "" "$(python3 "$ENV" owned IOS_CONNECTOR_ENV | grep '^WDA_WAIT_TIMEOUT')"
for name in RECORDING_CARD RECORDING_TIMESTAMP LOG_LEVEL LOGGER_LEVEL FINISH_TIMEOUT REBOOT_INTERVAL STF_PROVIDER_CLEANUP_RESET \
  STF_PROVIDER_GROUP_TIMEOUT ADB_POLLING_SEC; do
  grep -qx -- "$name" <<< "$owned" && missing+=" ${name}"
done
check "the variables of the operators are not owned" "" "$missing"

section "checks"
output="$(checked '{"settings": {"APPIUM_ENV": {"RELAXED_SECURITY": "true"}}}')"
check "a variable of the agent is refused" "1" "$?"
check "the setting that owns it is named" "APPIUM_ENV of config/settings.yml: RELAXED_SECURITY is owned by the agent, it comes from APPIUM_RELAXED_SECURITY of config/settings.yml (README.md#appium-security)" "$output"
check_contains "a token is refused" "STF_NODE_TOKEN is owned by the agent, it comes from ./zebrunner.sh join" \
  "$(checked '{"settings": {"STF_ENV": {"STF_NODE_TOKEN": "x"}}}')"
check_contains "WDA_WAIT_TIMEOUT of stf is refused" "STF_ENV of config/settings.yml: WDA_WAIT_TIMEOUT is owned by the agent" \
  "$(checked '{"settings": {"STF_ENV": {"WDA_WAIT_TIMEOUT": 60}}}')"
check "WDA_WAIT_TIMEOUT of the iOS connector is taken" "The variables of the containers are valid." \
  "$(checked '{"settings": {"IOS_CONNECTOR_ENV": {"WDA_WAIT_TIMEOUT": 60}}}')"
check_contains "a name of lower case is refused" "UPLOADER_ENV of config/settings.yml: 'finish_timeout' is not the name of a variable" \
  "$(checked '{"settings": {"UPLOADER_ENV": {"finish_timeout": 1}}}')"
check_contains "a name with '=' is refused" "'A=B' is not the name of a variable" "$(checked '{"settings": {"UPLOADER_ENV": {"A=B": 1}}}')"
check_contains "a value of two lines is refused" "the value of FFMPEG_OPTS is not one line of text" \
  "$(checked '{"settings": {"APPIUM_ENV": {"FFMPEG_OPTS": "-crf 30\nX=1"}}}')"
check_contains "a list is refused" "the value of FFMPEG_OPTS is not one line of text" "$(checked '{"settings": {"APPIUM_ENV": {"FFMPEG_OPTS": [1]}}}')"
check_contains "a map is a map of variables" "APPIUM_ENV of config/settings.yml is not a map of variables" \
  "$(checked '{"settings": {"APPIUM_ENV": "LOG_LEVEL=debug"}}')"
check_contains "the defaults of the agent are checked too" "APPIUM_ENV_DEFAULTS: DEVICE_NAME is owned by the agent" \
  "$(checked '{"settings": {"APPIUM_ENV_DEFAULTS": {"DEVICE_NAME": "x"}}}')"
check_contains "env of a device has the containers only" "env of device 'A' in config/devices.yml is not a map of its containers: appium, uploader, stf, connector" \
  "$(checked '{"devices": [{"id": "a", "name": "A", "os": "ios", "env": {"wda": {}}}]}')"
check_contains "a variable of the agent in env of a device is refused" "env.appium of device 'A': DEVICE_UDID is owned by the agent, it comes from id of the device in config/devices.yml" \
  "$(checked '{"devices": [{"id": "a", "name": "A", "os": "ios", "env": {"appium": {"DEVICE_UDID": "b"}}}]}')"
check "the connector of an iOS device takes the variables of the iOS connector" "The variables of the containers are valid." \
  "$(checked '{"devices": [{"id": "a", "name": "A", "os": "ios", "env": {"connector": {"WDA_WAIT_TIMEOUT": 60}, "appium": null}}]}')"
check "strings, numbers, true/false and empty values are valid" "The variables of the containers are valid." \
  "$(checked '{"settings": {"APPIUM_ENV": {"A": "x", "B": 1, "C": true, "D": null, "E": ""}}}')"

section "the documented variables"
# the maps of config/settings.yml.original uncommented: every variable it documents is one an operator may set
documented="$(python3 -c 'import json, re, sys, yaml
text = "\n".join(re.sub(r"^# (?=[A-Z_]+_ENV:$|  +[A-Z])", "", line) for line in open(sys.argv[1]).read().splitlines())
settings = {k: v for k, v in yaml.safe_load(text).items() if k.endswith("_ENV")}
print(json.dumps({"settings": settings}))' config/settings.yml.original)"
check "the example documents a map of every container" "ANDROID_CONNECTOR_ENV APPIUM_ENV IOS_CONNECTOR_ENV STF_ENV UPLOADER_ENV" \
  "$(python3 -c 'import json, sys; print(" ".join(sorted(json.load(sys.stdin)["settings"])))' <<< "$documented")"
check "the variables of the example are valid" "The variables of the containers are valid." "$(checked "$documented")"
check "without a map appium records with the card and the time stamps of the agent" "default RECORDING_CARD=true
default RECORDING_TIMESTAMP=true" "$(rendered "$(with_defaults '{}')" appium.env)"

section "env files"
settings="$(with_defaults '{"settings": {"APPIUM_ENV": {"LOG_LEVEL": "debug"}}}')"
check "a map of the settings is merged over the defaults of the agent" "default RECORDING_CARD=true
default RECORDING_TIMESTAMP=true
farm LOG_LEVEL=debug" "$(rendered "$settings" appium.env | sort)"
settings="$(with_defaults '{"settings": {"APPIUM_ENV": {"RECORDING_CARD": "false", "RECORDING_TIMESTAMP": null}}}')"
check "a value turns a default of the agent off, an empty one drops it" "farm RECORDING_CARD=false" "$(rendered "$settings" appium.env)"
check "the maps without variables are empty files" "" "$(rendered "$settings" uploader.env)"
check "the env files of the farm" "android-connector.env appium.env ios-connector.env stf.env uploader.env" \
  "$(python3 "$ENV" render <<< "$settings" | python3 -c 'import json, sys; print(" ".join(sorted(json.load(sys.stdin))))')"
# the quotes, a $ and the spaces of a value stay as they are
# shellcheck disable=SC2016
check "a value is written as it is, the bool and the numbers as text" "farm A=-vf \"scale=1\" \$HOME 'x'  .
farm B=true
farm C=600" "$(rendered '{"settings": {"STF_ENV": {"A": "-vf \"scale=1\" $HOME '"'x'"'  .", "B": true, "C": 600}}}' stf.env)"
devices='[{"id": "00008110-000A1B2C3D4E0001", "name": "iPhone 15", "os": "ios", "env": {"connector": {"REBOOT_INTERVAL": "43200", "LOGGER_LEVEL": null}, "uploader": {}}},
  {"id": "R3CX00000AA", "name": "Pixel", "os": "android"}]'
settings="{\"settings\": {\"IOS_CONNECTOR_ENV\": {\"LOGGER_LEVEL\": \"DEBUG\", \"POLLING_SEC\": 10}}, \"devices\": ${devices}}"
check "a device with variables of its own has an env file of its container, over the farm" "farm POLLING_SEC=10
device REBOOT_INTERVAL=43200" "$(rendered "$settings" device-iPhone_15-00008110-000A1B2C3D4E0001-connector.env)"
check "a device without variables has no env file of its own" "android-connector.env appium.env device-iPhone_15-00008110-000A1B2C3D4E0001-connector.env ios-connector.env stf.env uploader.env" \
  "$(python3 "$ENV" render <<< "$settings" | python3 -c 'import json, sys; print(" ".join(sorted(json.load(sys.stdin))))')"
check_contains "the files tell what they are" "# The variables of the connector container of the device iPhone_15" \
  "$(python3 "$ENV" render <<< "$settings" | python3 -c 'import json, sys; print(json.load(sys.stdin)["device-iPhone_15-00008110-000A1B2C3D4E0001-connector.env"])')"
python3 "$ENV" render <<< '{"settings": {"STF_ENV": {"S3_BUCKET": "b"}}}' > /dev/null
check "the render refuses a variable of the agent" "1" "$?"

section "the files of the containers"
# the cleanup of the deploy (roles/common/tasks/farm.yml) removes the files FILES of container_env.py names, no other
check "the cleanup of the deploy takes the files of the containers only" "appium.env:True:True android-connector.env:True:True device-Pixel-R3CX00000AA-connector.env:True:True metrics.env:False:False notes.txt:False:False device-Pixel-R3CX00000AA-appium.env.bak:False:False" \
  "$(python3 -c 'import importlib.util, re, sys, yaml
spec = importlib.util.spec_from_file_location("container_env", sys.argv[1])
env = importlib.util.module_from_spec(spec)
spec.loader.exec_module(env)
task = next(t for t in yaml.safe_load(open(sys.argv[2])) if t.get("name") == "Find the variables of the containers of an earlier deploy")
patterns = task["ansible.builtin.find"]["patterns"]
names = ["appium.env", "android-connector.env", "device-Pixel-R3CX00000AA-connector.env", "metrics.env", "notes.txt",
         "device-Pixel-R3CX00000AA-appium.env.bak"]
found = []
for name in names:
    deploy = any(re.match(pattern, name) for pattern in patterns)
    found.append(f"{name}:{bool(env.FILES.fullmatch(name))}:{deploy}")
print(" ".join(found))' \
    "$ENV" roles/common/tasks/farm.yml 2>&1)"

section "doctor"
if python3 -c 'import yaml' 2> /dev/null; then
  mkdir -p "${WORK}/doctor/env"
  printf 'APPIUM_ENV:\n  LOG_LEVEL: debug\n' > "${WORK}/doctor/settings.yml"
  printf 'devices:\n  - {id: R3CX00000AA, name: Pixel, os: android, env: {appium: {LOG_LEVEL: }}}\n' > "${WORK}/doctor/devices.yml"
  output="$(python3 "$ENV" file "${WORK}/doctor/devices.yml" "${WORK}/doctor/env" roles/common/defaults/main.yml "${WORK}/doctor/settings.yml")"
  check_contains "the variables of the farm with their sources" \
    "info appium (APPIUM_ENV): LOG_LEVEL=debug (farm), RECORDING_CARD=true (default), RECORDING_TIMESTAMP=true (default)" "$output"
  check_contains "the variables of a device" "info Pixel appium (env of the device in config/devices.yml): LOG_LEVEL dropped" "$output"
  check_contains "env files that are not the deployed ones" \
    "warn zebrunner-farm is deployed with other variables of the containers: android-connector.env, appium.env" "$output"
  python3 "$ENV" render <<< "$(python3 -c 'import json, yaml, sys
settings = yaml.safe_load(open("roles/common/defaults/main.yml"))
settings.update(yaml.safe_load(open(sys.argv[1])))
print(json.dumps({"settings": settings, "devices": yaml.safe_load(open(sys.argv[2]))["devices"]}))' "${WORK}/doctor/settings.yml" "${WORK}/doctor/devices.yml")" |
    python3 -c 'import json, os, sys
for name, text in json.load(sys.stdin).items():
    open(os.path.join(sys.argv[1], name), "w").write(text)' "${WORK}/doctor/env"
  check_contains "the deployed env files of the settings" "ok zebrunner-farm is deployed with the current variables of the containers" \
    "$(python3 "$ENV" file "${WORK}/doctor/devices.yml" "${WORK}/doctor/env" roles/common/defaults/main.yml "${WORK}/doctor/settings.yml")"
  # the token of the metrics: a secret of root (mode 600), not a variable of the containers
  echo "METRICS_TOKEN=x" > "${WORK}/doctor/env/metrics.env"
  chmod 000 "${WORK}/doctor/env/metrics.env"
  check_contains "doctor does not read the other files of the folder" \
    "ok zebrunner-farm is deployed with the current variables of the containers" \
    "$(python3 "$ENV" file "${WORK}/doctor/devices.yml" "${WORK}/doctor/env" roles/common/defaults/main.yml "${WORK}/doctor/settings.yml")"
  chmod 600 "${WORK}/doctor/env/metrics.env"
  printf 'STF_ENV:\n  STF_PROVIDER_MIN_PORT: 1\n' > "${WORK}/doctor/settings.yml"
  output="$(python3 "$ENV" file "${WORK}/doctor/devices.yml" "" roles/common/defaults/main.yml "${WORK}/doctor/settings.yml")"
  check "doctor refuses a variable of the agent" "1" "$?"
  check "doctor names its owner" "STF_ENV of config/settings.yml: STF_PROVIDER_MIN_PORT is owned by the agent, it comes from min_port of the device in config/devices.yml" "$output"
else
  skip_check "doctor" "no PyYAML"
fi

section "deploy"
if command -v ansible-playbook > /dev/null 2>&1; then
  # shellcheck source=ansible_lib.sh
  source "${REPO}/tests/ansible_lib.sh"
  settings_file="${WORK}/play-${OS_ROLE}/config/settings.yml"
  devices_file="${WORK}/play-${OS_ROLE}/config/devices.yml"
  cp "$settings_file" "${WORK}/settings.yml"
  cp "$devices_file" "${WORK}/devices.yml"
  # deploy: the env files of the role of this OS (not check mode) into ${WORK}/env, owned by the user of the test
  deploy() {
    playbook "$OS_ROLE" --tags container_env --extra-vars "common_farm_env_dir=${WORK}/env" \
      --extra-vars "common_farm_owner=$(id -un) common_farm_group=$(id -gn)"
  }
  printf 'APPIUM_ENV:\n  LOG_LEVEL: "debug"\n  RECORDING_CARD: "false"\n' >> "$settings_file"
  first_id="$(sed -n 's/^  - id: *//p' "$devices_file" | head -n 1)"
  first_name="$(sed -n 's/^    name: *//p' "$devices_file" | head -n 1)"
  awk -v name="    name: ${first_name}" '{ print } $0 == name { print "    env: {appium: {LOG_LEVEL: \"warn\"}}" }' \
    "${WORK}/devices.yml" > "$devices_file"
  mkdir -p "${WORK}/env"
  echo "X=1" > "${WORK}/env/device-Old-0001-appium.env"
  echo "keep" > "${WORK}/env/notes.txt"
  echo "METRICS_TOKEN=x" > "${WORK}/env/metrics.env"
  output="$(deploy)"
  check_contains "the deploy of the env files passes" "failed=0" "$output"
  check "APPIUM_ENV of config/settings.yml is merged over the defaults of the agent" "LOG_LEVEL=debug
RECORDING_CARD=false
RECORDING_TIMESTAMP=true" "$(grep -v '^#' "${WORK}/env/appium.env")"
  device_env="${WORK}/env/device-${first_name}-${first_id}-appium.env"
  check "env of a device over the farm" "LOG_LEVEL=warn
RECORDING_CARD=false
RECORDING_TIMESTAMP=true" "$(grep -v '^#' "$device_env" 2> /dev/null)"
  mode="$(stat -c '%a' "${WORK}/env/appium.env" 2> /dev/null || stat -f '%Lp' "${WORK}/env/appium.env")"
  if [[ "$OS_ROLE" == "devices" ]]; then
    check "the env files are readable by root and the group of the user only" "640" "$mode"
  else
    check "the env files are readable by the user only" "600" "$mode"
  fi
  check "the env file of a device of an earlier deploy is removed" "false" "$([[ -e "${WORK}/env/device-Old-0001-appium.env" ]] && echo true || echo false)"
  check "the other files of the folder stay" "true" "$([[ -e "${WORK}/env/notes.txt" ]] && echo true || echo false)"
  check "the token of the metrics stays" "true" "$([[ -e "${WORK}/env/metrics.env" ]] && echo true || echo false)"
  cp "${WORK}/devices.yml" "$devices_file"
  deploy > /dev/null
  check "the env file of a device without env is removed" "false" "$([[ -e "$device_env" ]] && echo true || echo false)"
  printf 'STF_ENV:\n  STF_PROVIDER_HOST: "192.0.2.10"\n' >> "$settings_file"
  output="$(playbook "$OS_ROLE" --tags validate)"
  check_contains "the deploy refuses a variable of the agent" \
    "STF_ENV of config/settings.yml: STF_PROVIDER_HOST is owned by the agent, it comes from ./zebrunner.sh join" "$output"
  check_contains "the deploy stops" "failed=1" "$output"
  cp "${WORK}/settings.yml" "$settings_file"
else
  skip_check "deploy" "no ansible-playbook"
fi

finish
