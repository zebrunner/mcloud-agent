#!/bin/bash
# zebrunner.sh commands on a copy of the repo with a temporary HOME. sudo, launchctl, docker,
# ansible-playbook, zebrunner-farm and uname (to test both Linux and macOS branches) are stubs,
# sudo only records its calls.
source "$(dirname "$0")/lib.sh"

AGENT="${WORK}/repo"
# a python with PyYAML for patch/settings.py: zbr runs zebrunner.sh without the PATH of the tests
YAML_PYTHON="$(command -v "$(source "${REPO}/patch/utility.sh" && yaml_python)")"
[[ -n "$YAML_PYTHON" ]] || {
  echo "no python3 with PyYAML (make test installs it into .venv)"
  exit 1
}
mkdir -p "$AGENT" "${WORK}/home"
(cd "$REPO" && tar --exclude=.git -cf - .) | (cd "$AGENT" && tar -xf -)
rm -rf "${AGENT}/backup/"bak_* "${AGENT}/config/"*.yml "${AGENT}/config/"*.yml.* "${AGENT}/roles/devices/vars" "${AGENT}/roles/mac-devices/vars"
mkdir -p "${AGENT}/config"
cp "${REPO}/config/"*.original "${AGENT}/config/"

# the stub body is expanded when the stub runs
# shellcheck disable=SC2016
stub uname 'echo "$FAKE_UNAME"'
# the stub body is expanded when the stub runs
# shellcheck disable=SC2016
stub ansible-playbook '(IFS="|"; echo "ansible-playbook|$*") >> "${STUB_DIR}/calls.log"
[[ "$1" == "--version" ]] && echo "ansible-playbook [core 2.21.5]"
exit "${ANSIBLE_EXIT:-0}"'
# the stub body is expanded when the stub runs
# shellcheck disable=SC2016
stub sudo '(IFS="|"; echo "sudo|$*") >> "${STUB_DIR}/calls.log"'
# the stub body is expanded when the stub runs
# shellcheck disable=SC2016
stub launchctl '(IFS="|"; echo "launchctl|$*") >> "${STUB_DIR}/calls.log"'
# the stub body is expanded when the stub runs
# shellcheck disable=SC2016
stub docker '(IFS="|"; echo "docker|$*") >> "${STUB_DIR}/calls.log"
# volume ls: the volumes of the agent and of other projects, FAKE_VOLUMES overrides them
[[ "$1 $2" == "volume ls" ]] && printf "%s\n" ${FAKE_VOLUMES-appium-storage-volume device-iPhone-0001-lockdown device-Old-0002 devimages_cache mcloud-key-volume mcloud_rethinkdb other-volume}
exit 0'
record_stub zebrunner-farm

# zbr <stdin text> <zebrunner.sh arguments...>: runs zebrunner.sh of the repo copy (unwrap: the messages on one line)
# without the user's
# environment; $OS sets uname, $AGENT_DIR the ZEBRUNNER_MCLOUD_AGENT_DIR variable of the shell when not empty (it is
# not used: zebrunner.sh knows its folder)
zbr() {
  local input="$1"
  shift
  printf '%b' "$input" | env -i HOME="${WORK}/home" PATH="${WORK}/bin:/usr/bin:/bin:/usr/sbin:/sbin" TERM=dumb \
    STUB_DIR="$WORK" ${FAKE_VOLUMES+FAKE_VOLUMES="$FAKE_VOLUMES"} FAKE_UNAME="${OS:-Linux}" ANSIBLE_EXIT="${ANSIBLE_EXIT:-0}" ZEBRUNNER_PYTHON="$YAML_PYTHON" \
    ${AGENT_DIR:+ZEBRUNNER_MCLOUD_AGENT_DIR=$AGENT_DIR} ZEBRUNNER_SIM_FIREWALL="${WORK}/sim-firewall" \
    /bin/bash "${AGENT}/zebrunner.sh" "$@" 2>&1 | unwrap
  return "${PIPESTATUS[1]}"
}

# unwrapped <text>: the text as one line, without the bars of the callouts and the indents of the wrapped lines
unwrapped() {
  tr '\n' ' ' <<< "$1" | sed -E 's/ +\| / /g; s/ +/ /g'
}

# exports <profile>: the number of the lines of the variable of the earlier versions in the shell profile
exports() {
  grep -c "^export ZEBRUNNER_MCLOUD_AGENT_DIR=" "${WORK}/home/$1" 2> /dev/null || true
}

section "help"
output="$(zbr "")"
check_contains "help shows the banner" "[ ZEBRUNNER ] MCloud Agent" "$output"
check_contains "help shows the usage" "> ./zebrunner.sh <command> [options]" "$output"
for group in "SET UP" OPERATE MAINTAIN; do
  check_contains "help groups the commands: ${group}" "[ ${group} ]" "$output"
done
for command in setup ansible status backup restore shutdown version doctor join migrate autostart mdm; do
  check_contains "help lists ${command}" $'\n'"   ${command} " "$output"
done
check_contains "help tells where to get help" "For more help join telegram channel: https://t.me/zebrunner" "$output"
check "help is plain text without a terminal" "" "$(grep -c $'\033' <<< "$output" | grep -v '^0$')"
check "help --help is the help" "$output" "$(zbr "" --help)"
check "help -h is the help" "$output" "$(zbr "" -h)"
check "help help is the help" "$output" "$(zbr "" help)"
check "help with an empty command is the help" "$output" "$(zbr "" "")"
zbr "" help > /dev/null
check "the help exits with 0" "0" "$?"
check_contains "help groups the help commands" "[ HELP ]" "$output"
for command in help completion; do
  check_contains "help lists ${command}" $'\n'"   ${command} " "$output"
done

section "unknown commands"
reset_calls
output="$(zbr "" stauts)"
check "an unknown command exits with 2" "2" "$?"
check_contains "an unknown command is an error" $'  | ERROR\n  | Unknown command \'stauts\'.' "$output"
check_contains "the closest command is suggested" "Did you mean: status?" "$output"
check_contains "the usage follows" "> ./zebrunner.sh <command> [options]" "$output"
check_not_contains "an unknown command shows no help" "[ SET UP ]" "$output"
check "an unknown command runs nothing" "" "$(cat "${WORK}/calls.log")"
check "the error goes to stderr" "" "$(env -i HOME="${WORK}/home" PATH="${WORK}/bin:/usr/bin:/bin" TERM=dumb /bin/bash "${AGENT}/zebrunner.sh" stauts 2> /dev/null)"
check_contains "a prefix suggests its command" "Did you mean: autostart?" "$(zbr "" auto)"
check_contains "a command in upper case suggests it" "Did you mean: doctor?" "$(zbr "" DOCTOR)"
check_contains "a typo suggests its command" "Did you mean: restore?" "$(zbr "" bestore)"
check_not_contains "a word 3 edits away suggests nothing" "Did you mean" "$(zbr "" backore)"
output="$(zbr "" xyzzy)"
check "a word like no command exits with 2 too" "2" "$?"
check_not_contains "a word like no command suggests nothing" "Did you mean" "$output"
check_not_contains "a short word suggests nothing" "Did you mean" "$(zbr "" x)"
zbr "" --version > /dev/null
check "an unknown option is an unknown command" "2" "$?"
output="$(zbr "" help stauts)"
check "the help of an unknown command exits with 2" "2" "$?"
check_contains "the help of an unknown command suggests one" "Did you mean: status?" "$output"

section "the help of a command"
reset_calls
cp -R "${AGENT}/config" "${WORK}/config.before-help"
for command in setup join migrate ansible status doctor autostart mdm version backup restore shutdown help completion; do
  output="$(zbr "" help "$command")"
  check "help ${command} exits with 0" "0" "$?"
  check_contains "help ${command} shows its usage" "> ./zebrunner.sh ${command}" "$output"
  check_contains "help ${command} tells its section of README.md" "README.md#" "$output"
  check "${command} --help is its help" "$output" "$(zbr "" "$command" --help)"
  check "${command} -h is its help" "$output" "$(zbr "" "$command" -h)"
done
check "the help of a command runs nothing" "" "$(cat "${WORK}/calls.log")"
check "the help of a command changes no setting" "" "$(diff -r "${WORK}/config.before-help" "${AGENT}/config")"
rm -rf "${WORK}/config.before-help"
check_contains "the help of mdm tells its actions" "   supervise " "$(zbr "" help mdm)"
check_contains "the help of mdm tells its options" "   --uninstall " "$(zbr "" help mdm)"
check_contains "the help of autostart tells its actions" "   enable " "$(zbr "" help autostart)"
check_contains "the help of migrate tells its arguments" "   files... " "$(zbr "" help migrate)"
check_contains "the help of ansible tells where the options of ansible-playbook are" "ansible-playbook --help" "$(unwrapped "$(zbr "" help ansible)")"
reset_calls
output="$(zbr "" ansible devices -vvv --help)"
check "ansible with --help among its arguments shows the help" "$(zbr "" help ansible)" "$output"
check "ansible with --help deploys nothing" "" "$(calls ansible-playbook)$(calls zebrunner-farm)"
check "mdm with --help among its arguments shows the help" "$(zbr "" help mdm)" "$(zbr "" mdm enroll Galaxy --help)"
check "join with --help reads no join string" "$(zbr "" help join)" "$(zbr "mcloud-join://x\n" join --help)"
check "shutdown with --help asks nothing" "$(zbr "" help shutdown)" "$(zbr "y\n" shutdown -h)"

section "setup"
printf 'alias ll="ls -l"\nexport ZEBRUNNER_MCLOUD_AGENT_DIR=/old/path\n' > "${WORK}/home/.bashrc"
output="$(OS=Linux zbr "" setup)"
check "the variable of an earlier version is removed from .bashrc" "0" "$(exports .bashrc)"
check "the other lines of .bashrc are kept" 'alias ll="ls -l"' "$(cat "${WORK}/home/.bashrc")"
check_contains "the removal is reported" "Removing the variable ZEBRUNNER_MCLOUD_AGENT_DIR of an earlier version from ${WORK}/home/.bashrc" "$output"
check "no profile is created" "no" "$([[ -f "${WORK}/home/.bash_profile" ]] && echo yes || echo no)"
check "the settings are created from the example" "same" \
  "$(cmp -s "${AGENT}/config/settings.yml" "${AGENT}/config/settings.yml.original" && echo same)"
check "the settings are private" "600" "$(stat -c '%a' "${AGENT}/config/settings.yml" 2> /dev/null || stat -f '%Lp' "${AGENT}/config/settings.yml")"
check "Linux devices are created from the example" "same" \
  "$(cmp -s "${AGENT}/config/devices.yml" "${AGENT}/config/devices.yml.original" && echo same)"
check_not_contains "no settings of an earlier version" "overrides 'config/'" "$output"
check_not_contains "no reload of the shell" "To apply the changes" "$output"
check_contains "the invite is the next step" "1. The administrator of MCloud invites this host on its server: ./zebrunner.sh node-invite" "$(unwrapped "$output")"
check_contains "the join is the next step" "2. Enroll this host: ./zebrunner.sh join and paste the join string" "$output"
check_contains "the devices are a step" "3. Declare the devices in 'devices:' of 'config/devices.yml'" "$output"
check_contains "the doctor is a step" "4. Check the settings, the enrollment and the network to MCloud: ./zebrunner.sh doctor" "$(unwrapped "$output")"
check_contains "the tunnel is checked after the deploy" \
  "(with the WireGuard tunnel of MCloud the deploy of step 5 sets the tunnel up: doctor checks it and the network through it after the deploy)" \
  "$(unwrapped "$output")"
check_contains "the deploy is a step" "5. Deploy the agent: ./zebrunner.sh ansible" "$output"
check_not_contains "no manual settings" "variables.env" "$output"
output="$(OS=Linux zbr "" setup)"
check_contains "a second setup backs up existing settings" "making a backup" "$output"
check "the backup of the settings exists" "yes" "$([[ -f "${AGENT}/config/settings.yml.bak" ]] && echo yes)"
check "the backup of the devices exists" "yes" "$([[ -f "${AGENT}/config/devices.yml.bak" ]] && echo yes)"
# the autostart (README.md#autostart): offered, yes by default, written to AUTOSTART of the settings
# read shows the question at a terminal only
check_contains "setup offers the autostart" "[ AUTOSTART ]" "$output"
check_contains "setup tells what the autostart is" "The autostart runs zebrunner-farm start once after docker at the boot" "$(unwrapped "$output")"
check_contains "without an answer (no terminal) the default is taken" "AUTOSTART: true in 'config/settings.yml': the deploy installs the autostart" "$output"
check "the default is the one of the example" "AUTOSTART: true" "$(grep '^AUTOSTART:' "${AGENT}/config/settings.yml")"
check_contains "the deploy step tells the autostart" "./zebrunner.sh ansible (with AUTOSTART: true it installs the autostart of the devices" "$(unwrapped "$output")"
output="$(OS=Linux zbr "n\n" setup)"
check "no autostart: AUTOSTART false" "AUTOSTART: false" "$(grep '^AUTOSTART:' "${AGENT}/config/settings.yml")"
check_contains "no autostart: the deploy step tells it" "./zebrunner.sh ansible (AUTOSTART: false, no autostart" "$(unwrapped "$output")"
check "the settings stay private" "600" "$(stat -c '%a' "${AGENT}/config/settings.yml" 2> /dev/null || stat -f '%Lp' "${AGENT}/config/settings.yml")"
OS=Linux zbr "" setup > /dev/null
check "Enter keeps the earlier no" "AUTOSTART: false" "$(grep '^AUTOSTART:' "${AGENT}/config/settings.yml")"
# the settings of an earlier version without the line: the answer is added at the end
sed -i.bak '/AUTOSTART/d' "${AGENT}/config/settings.yml" && rm -f "${AGENT}/config/settings.yml.bak"
OS=Linux zbr "y\n" setup > /dev/null
check "settings without AUTOSTART: the answer is added" "AUTOSTART: true" "$(tail -n 1 "${AGENT}/config/settings.yml")"
check "settings without AUTOSTART: the other settings are kept" "MCLOUD_NODE_TOKEN:" "$(grep '^MCLOUD_NODE_TOKEN:' "${AGENT}/config/settings.yml")"
check "settings without AUTOSTART: the file is valid YAML with the boolean" "True" \
  "$("$YAML_PYTHON" -c 'import sys, yaml; print(yaml.safe_load(open(sys.argv[1]))["AUTOSTART"])' "${AGENT}/config/settings.yml")"
cp "${AGENT}/config/settings.yml.original" "${AGENT}/config/settings.yml"
chmod 600 "${AGENT}/config/settings.yml"
mv "${AGENT}/config/devices.yml" "${WORK}/devices.yml"
mkdir -p "${AGENT}/roles/mac-devices/vars"
touch "${AGENT}/roles/mac-devices/vars/main.yml"
output="$(OS=Darwin zbr "" setup)"
check "macOS devices are created from the example" "same" \
  "$(cmp -s "${AGENT}/config/devices.yml" "${AGENT}/config/mac-devices.yml.original" && echo same)"
check_contains "the settings of an earlier version are reported" \
  "'roles/mac-devices/vars/main.yml' of an earlier version overrides 'config/': ./zebrunner.sh migrate moves its settings to 'config/settings.yml'" "$(unwrapped "$output")"
rm -rf "${AGENT}/roles/mac-devices/vars" "${AGENT}/config/"*.bak
mv "${WORK}/devices.yml" "${AGENT}/config/devices.yml"
check_contains "unknown OS is rejected" "Unknown OS" "$(OS=FreeBSD zbr "" setup)"

section "completion"
# candidates <index> <words...>: the candidates of zebrunner.sh __complete separated by spaces, stdout only; $FARM_ENV
# is ZEBRUNNER_FARM_ENV, the settings of the deployed zebrunner-farm
candidates() {
  env -i HOME="${WORK}/home" PATH="${WORK}/bin:/usr/bin:/bin:/usr/sbin:/sbin" TERM=dumb STUB_DIR="$WORK" \
    ZEBRUNNER_FARM_ENV="${FARM_ENV:-${WORK}/no-farm.env}" /bin/bash "${AGENT}/zebrunner.sh" __complete "$@" 2> /dev/null |
    paste -s -d ' ' -
}
# the tools of the commands fail when the completion runs them
mkdir -p "${WORK}/tools"
for tool in docker ansible-playbook sudo curl launchctl systemctl zebrunner-farm python3; do
  [[ -f "${WORK}/bin/${tool}" ]] && mv "${WORK}/bin/${tool}" "${WORK}/tools/${tool}"
  stub "$tool" "(IFS='|'; echo \"${tool}|\$*\") >> '${WORK}/calls.log'; exit 1"
done
reset_calls
touch "${WORK}/before-completion"
SECONDS=0
check "the commands" "setup join migrate ansible status doctor autostart mdm version backup restore shutdown help completion --help -h" "$(candidates 1 "")"
check "the commands of a typed prefix too, the shell keeps the ones of the prefix" "$(candidates 1 "")" "$(candidates 1 st)"
check "the actions of mdm" "status enroll release supervise" "$(candidates 2 mdm "")"
check "the devices of mdm: the groups and the devices of config/devices.yml" \
  "ios android usb wireless android-sim ios-sim proxy R28M1384YQY Samsung_Galaxy_S10 d6afc6b3a65584ca0813eb8957c6479b9b6ebb11 iPhone_8_Plus" \
  "$(candidates 3 mdm status "")"
check "the devices after -x" "$(candidates 3 mdm status "")" "$(candidates 5 mdm enroll Galaxy -x "")"
check "the options of mdm release" "--help -x --exclude -y --yes -q --quiet --uninstall" "$(candidates 3 mdm release --)"
check "the options of mdm supervise" "--help -x --exclude -y --yes -q --quiet --force" "$(candidates 4 mdm supervise iPhone -)"
printf '%s\n' "# The devices of zebrunner-farm: a comment with id=comment|name=comment" \
  "id=192.168.1.50:5555|os=android|name=WiFi_Phone|location=|connection=wireless" \
  "id=00008020-000A1B2C3D4E002E|os=ios|name=iPhone_XR|location=loc|connection=usb" > "${WORK}/devices.txt"
printf "FARM_OS=linux\nMCLOUD_DEVICES='%s'\nMCLOUD_NODE_TOKEN=secret\n" "${WORK}/devices.txt" > "${WORK}/farm.env"
check "the devices of mdm: the deployed ones, the ones mdm selects from" \
  "ios android usb wireless android-sim ios-sim proxy 00008020-000A1B2C3D4E002E 192.168.1.50:5555 WiFi_Phone iPhone_XR" \
  "$(FARM_ENV="${WORK}/farm.env" candidates 3 mdm status "")"
rm -f "${WORK}/devices.txt" "${WORK}/farm.env"
cp "${AGENT}/config/devices.yml" "${WORK}/devices.yml"
printf '%s\n' '  - {id: "emulator-5554", os: android, name: My Emulator, appium_port: 7501}  # the emulator' >> "${AGENT}/config/devices.yml"
output="$(candidates 3 mdm status "")"
check_contains "the udid of the flow style of YAML" " emulator-5554 " "$output"
check_contains "the name of the flow style of YAML, its spaces are _ as in the deployed list" " My_Emulator " "$output"
mv "${WORK}/devices.yml" "${AGENT}/config/devices.yml"
touch "${WORK}/before-completion"
check "ansible: devices" "devices" "$(candidates 2 ansible "")"
check_contains "ansible: the options of ansible-playbook" "--help --check --diff --tags" "$(candidates 2 ansible --)"
check "autostart: its actions" "status enable disable" "$(candidates 2 autostart "")"
check "backup: its options" "--help -y --yes" "$(candidates 2 backup -)"
check "help: the commands" "setup join migrate ansible status doctor autostart mdm version backup restore shutdown help completion" "$(candidates 2 help "")"
check "completion: the shells" "bash zsh" "$(candidates 2 completion "")"
check "migrate: nothing, the shell offers the files" "" "$(candidates 2 migrate "")"
check "a command without arguments: its help" "--help" "$(candidates 2 status -)"
check "a command without arguments: nothing else" "" "$(candidates 2 doctor "")"
check "an invalid index: nothing" "" "$(candidates x mdm)"
check "no index: nothing" "" "$(candidates)"
env -i PATH="${WORK}/bin:/usr/bin:/bin" /bin/bash "${AGENT}/zebrunner.sh" __complete 2 mdm "" > /dev/null 2>&1
check "the completion exits with 0" "0" "$?"
check "the completion answers at once" "yes" "$([[ "$SECONDS" -le 5 ]] && echo yes)"
check "the completion runs no tool: no docker, no ansible, no network" "" "$(cat "${WORK}/calls.log")"
check "the completion writes no file" "" "$(find "$AGENT" "${WORK}/home" -newer "${WORK}/before-completion" -type f)"
check "the completion prints nothing on stderr" "" \
  "$(env -i PATH="${WORK}/bin:/usr/bin:/bin" /bin/bash "${AGENT}/zebrunner.sh" __complete 3 mdm status "" 2>&1 > /dev/null)"
rm -f "${WORK}/before-completion"
for tool in docker ansible-playbook sudo curl launchctl systemctl zebrunner-farm python3; do
  rm -f "${WORK}/bin/${tool}"
  [[ -f "${WORK}/tools/${tool}" ]] && mv "${WORK}/tools/${tool}" "${WORK}/bin/${tool}"
done

check "completion bash prints patch/completion.sh" "same" \
  "$(zbr "" completion bash > "${WORK}/completion.sh" && cmp -s "${WORK}/completion.sh" "${AGENT}/patch/completion.sh" && echo same)"
check "completion zsh prints it too" "same" \
  "$(zbr "" completion zsh > "${WORK}/completion.sh" && cmp -s "${WORK}/completion.sh" "${AGENT}/patch/completion.sh" && echo same)"
output="$(zbr "" completion fish)"
check "completion of another shell exits with 2" "2" "$?"
check_contains "completion of another shell shows its usage" "> ./zebrunner.sh completion bash|zsh" "$output"
zbr "" completion > /dev/null
check "completion without a shell exits with 2" "2" "$?"
# complete_line <command line>: the completion of bash end to end, the function of complete for the command line of a
# person
complete_line() {
  # the code runs in a child bash
  # shellcheck disable=SC2016
  env -i HOME="${WORK}/home" PATH="${WORK}/bin:/usr/bin:/bin" TERM=dumb /bin/bash -c '
    source "$1"
    COMP_LINE="$2"
    COMP_POINT=${#COMP_LINE}
    read -r -a COMP_WORDS <<< "$COMP_LINE"
    [[ "$COMP_LINE" == *" " ]] && COMP_WORDS+=("")
    COMP_CWORD=$((${#COMP_WORDS[@]} - 1))
    _zebrunner_complete
    printf "%s\n" "${COMPREPLY[@]}"' _ "${WORK}/completion.sh" "$1" | paste -s -d ' ' -
}
check "bash completes a command" "autostart" "$(complete_line "${AGENT}/zebrunner.sh au")"
check "bash completes an action of mdm" "release" "$(complete_line "${AGENT}/zebrunner.sh mdm rel")"
check "bash completes a device" "iPhone_8_Plus" "$(complete_line "${AGENT}/zebrunner.sh mdm status iP")"
chmod g+w "${AGENT}/zebrunner.sh"
check "bash runs no zebrunner.sh that others can write" "" "$(complete_line "${AGENT}/zebrunner.sh au")"
chmod g-w "${AGENT}/zebrunner.sh"
rm -f "${WORK}/completion.sh"

section "version"
check_contains "versions of the folder of zebrunner.sh" "DEVICE_VERSION:" "$(zbr "" version)"
check "stdout has the NAME: value lines of versions.yml only" "$(grep -i version "${AGENT}/versions.yml" | grep -v '^ *#')" \
  "$(env -i HOME="${WORK}/home" PATH="${WORK}/bin:/usr/bin:/bin" TERM=dumb /bin/bash "${AGENT}/zebrunner.sh" version 2> /dev/null)"
check_contains "the header goes to stderr" "[ VERSIONS ]" \
  "$(env -i HOME="${WORK}/home" PATH="${WORK}/bin:/usr/bin:/bin" TERM=dumb /bin/bash "${AGENT}/zebrunner.sh" version 2>&1 > /dev/null)"
output="$(cd / && AGENT_DIR=/old/path zbr "" version)"
check_contains "versions of the folder of zebrunner.sh from any folder, whatever the variable" "APPIUM_VERSION:" "$output"
check_not_contains "no variable is needed" "is not set" "$output"

section "ansible"
reset_calls
zbr "" ansible > /dev/null
check_contains "ansible runs the playbook of the folder of zebrunner.sh without the variable" "|${AGENT}/agent.yml" "$(calls ansible-playbook)"
reset_calls
OS=Linux zbr "" ansible > /dev/null
check "Linux playbook" "--ask-become-pass|--inventory|hosts|${AGENT}/agent.yml" "$(calls ansible-playbook)"
reset_calls
OS=Darwin zbr "" ansible > /dev/null
check "macOS playbook" "--ask-become-pass|--inventory|hosts|${AGENT}/agent.yml" "$(calls ansible-playbook)"
reset_calls
OS=Darwin zbr "" ansible devices > /dev/null
check "devices registration only" "--ask-become-pass|--inventory|hosts|${AGENT}/agent.yml|--tag|registerDevices" "$(calls ansible-playbook)"
reset_calls
OS=Linux zbr "" ansible --user=bob --extra-vars "app_name=a b" > /dev/null
check "custom arguments keep their words" "--ask-become-pass|--inventory|hosts|--user=bob|--extra-vars|app_name=a b|${AGENT}/agent.yml" "$(calls ansible-playbook)"
reset_calls
OS=Linux zbr "" ansible devices -vvv --extra-vars "app_name=a b" > /dev/null
check "the registration of the devices keeps the custom arguments" "--ask-become-pass|--inventory|hosts|-vvv|--extra-vars|app_name=a b|${AGENT}/agent.yml|--tag|registerDevices" "$(calls ansible-playbook)"
output="$(OS=Linux zbr "" ansible)"
check_contains "the deploy suggests zebrunner-farm start" "Run 'zebrunner-farm start'" "$output"
check_not_contains "the registration of the devices does not" "zebrunner-farm start" "$(OS=Linux zbr "" ansible devices)"
# sudo-rs of Ubuntu 25.10+: ansible does not recognize its password prompt, sudo.ws is the original sudo
cp "${WORK}/bin/sudo" "${WORK}/sudo"
# the stub body is expanded when the stub runs
# shellcheck disable=SC2016
stub sudo '(IFS="|"; echo "sudo|$*") >> "${STUB_DIR}/calls.log"
[[ "$1" == "--version" ]] && echo "sudo-rs 0.2.13"
exit 0'
record_stub sudo.ws
reset_calls
output="$(OS=Linux zbr "" ansible)"
check "sudo-rs: ansible becomes root with sudo.ws" "--ask-become-pass|--inventory|hosts|--extra-vars|ansible_become_exe=sudo.ws|${AGENT}/agent.yml" "$(calls ansible-playbook)"
check_contains "sudo-rs: sudo.ws is reported" "sudo is sudo-rs: ansible becomes root with sudo.ws" "$output"
reset_calls
OS=Linux zbr "" ansible --extra-vars ansible_become_exe=/usr/local/bin/sudo > /dev/null
check "sudo-rs: the become_exe of the arguments is kept" "--ask-become-pass|--inventory|hosts|--extra-vars|ansible_become_exe=/usr/local/bin/sudo|${AGENT}/agent.yml" "$(calls ansible-playbook)"
reset_calls
OS=Darwin zbr "" ansible > /dev/null
check "sudo-rs: macOS is not changed" "--ask-become-pass|--inventory|hosts|${AGENT}/agent.yml" "$(calls ansible-playbook)"
rm -f "${WORK}/bin/sudo.ws"
if ! command -v sudo.ws > /dev/null 2>&1; then
  reset_calls
  output="$(OS=Linux zbr "" ansible)"
  check "sudo-rs without sudo.ws: the playbook is run as is" "--ask-become-pass|--inventory|hosts|${AGENT}/agent.yml" "$(calls ansible-playbook)"
  check_contains "sudo-rs without sudo.ws: the original sudo is asked" "install the original sudo (sudo apt install sudo)" "$output"
else
  skip_check "sudo-rs without sudo.ws" "sudo.ws of the system"
fi
mv "${WORK}/sudo" "${WORK}/bin/sudo"
# the running containers of the devices keep the old settings: the deploy offers to remove them first
cp "${WORK}/bin/docker" "${WORK}/docker"
# the stub body is expanded when the stub runs
# shellcheck disable=SC2016
stub docker '(IFS="|"; echo "docker|$*") >> "${STUB_DIR}/calls.log"
[[ "$1" == "ps" ]] && printf "%s\n" device-Galaxy-R28-connector device-Galaxy-R28-stf device-Pixel-45-appium node_exporter
exit 0'
reset_calls
output="$(OS=Linux zbr "\n" ansible)"
check_contains "running containers are reported" "3 containers of the devices are running" "$output"
check_contains "the devices of the running containers are listed" "device-Galaxy-R28" "$output"
check "the default answer removes them with zebrunner-farm" "down" "$(calls zebrunner-farm)"
check_contains "then the playbook runs" "${AGENT}/agent.yml" "$(calls ansible-playbook)"
reset_calls
output="$(OS=Linux zbr "n\n" ansible)"
check "a declined removal keeps them" "" "$(calls zebrunner-farm)"
check_contains "a declined removal suggests the restart" "run 'zebrunner-farm restart' after the deploy" "$output"
check_contains "a declined removal deploys anyway" "${AGENT}/agent.yml" "$(calls ansible-playbook)"
reset_calls
OS=Linux zbr "" ansible devices > /dev/null
check "the registration of the devices keeps the containers" "" "$(calls zebrunner-farm)"
for dry in --check -C --syntax-check --list-tasks; do
  reset_calls
  output="$(OS=Linux zbr "" ansible -v "$dry")"
  check "a run with ${dry} keeps the containers" "" "$(calls zebrunner-farm)"
  check_not_contains "a run with ${dry} asks nothing" "containers of the devices are running" "$output"
  check_not_contains "a run with ${dry} suggests no zebrunner-farm start" "zebrunner-farm start" "$output"
done
reset_calls
output="$(OS=Linux zbr "\n" ansible --tags files)"
check "a deploy with arguments offers the removal" "down" "$(calls zebrunner-farm)"
mv "${WORK}/docker" "${WORK}/bin/docker"
output="$(ANSIBLE_EXIT=2 zbr "" ansible)"
check "failed playbook fails" "1" "$?"
check_contains "failed playbook is reported" "Ansible playbook execution failed!" "$output"

section "rosetta"
# the stub bodies are expanded when the stubs run: FAKE_ARM64=1 an Apple Silicon Mac, FAKE_ROSETTA=1 Rosetta 2 installed
# shellcheck disable=SC2016
stub sysctl '[[ "$*" == "-n hw.optional.arm64" ]] && echo "${FAKE_ARM64:-0}"'
# shellcheck disable=SC2016
stub arch '[[ "$1" == "-x86_64" && "$FAKE_ROSETTA" == "1" ]]'
# rosetta <arm64> <rosetta> <zebrunner.sh args...>: the output of zebrunner.sh on a Mac with these
rosetta() {
  local arm64="$1" installed="$2"
  shift 2
  printf '' | env -i HOME="${WORK}/home" PATH="${WORK}/bin:/usr/bin:/bin:/usr/sbin:/sbin" TERM=dumb STUB_DIR="$WORK" \
    FAKE_UNAME=Darwin FAKE_ARM64="$arm64" FAKE_ROSETTA="$installed" /bin/bash "${AGENT}/zebrunner.sh" "$@" 2>&1 | unwrap
  return "${PIPESTATUS[1]}"
}
settings_dir="${WORK}/home/Library/Group Containers/group.com.docker"
mkdir -p "$settings_dir"
output="$(rosetta 1 0 setup)"
check_contains "setup: missing Rosetta 2 is reported" "Rosetta 2 is not installed" "$output"
check_contains "setup: the install command is advised" "softwareupdate --install-rosetta --agree-to-license" "$output"
check_contains "status: missing Rosetta 2" "not installed: softwareupdate --install-rosetta --agree-to-license" "$(rosetta 1 0 status)"
output="$(rosetta 1 1 setup)"
check_contains "setup: Rosetta 2 used by Docker Desktop is reported" "Rosetta 2 is installed: Docker Desktop runs" "$output"
check_contains "status: Rosetta 2 used by Docker Desktop" "installed, used by Docker Desktop" "$(rosetta 1 1 status)"
echo '{"UseVirtualizationFrameworkRosetta": false}' > "${settings_dir}/settings-store.json"
check_contains "setup: Rosetta 2 not used by Docker Desktop is reported" "Docker Desktop runs the linux/amd64 image of appium under" "$(rosetta 1 1 setup)"
check_contains "status: Rosetta 2 not used by Docker Desktop" "installed, not used by Docker Desktop" "$(rosetta 1 1 status)"
rm -f "${settings_dir}/settings-store.json"
echo '{"useVirtualizationFrameworkRosetta": false}' > "${settings_dir}/settings.json"
check_contains "the settings of an earlier Docker Desktop" "installed, not used by Docker Desktop" "$(rosetta 1 1 status)"
rm -rf "${WORK}/home/Library"
check_not_contains "setup of an Intel Mac says nothing about Rosetta 2" "Rosetta" "$(rosetta 0 0 setup)"
check_contains "status of an Intel Mac" "not needed (Intel Mac)" "$(rosetta 0 0 status)"
check_not_contains "setup of Linux says nothing about Rosetta 2" "Rosetta" "$(OS=Linux zbr "" setup)"
check_not_contains "status of Linux says nothing about Rosetta 2" "Rosetta" "$(OS=Linux zbr "" status)"
rm -f "${WORK}/bin/sysctl" "${WORK}/bin/arch"

section "status"
output="$(OS=Linux zbr "" status)"
check_contains "ansible version" "ansible-playbook [core 2.21.5]" "$output"
check_contains "zebrunner-farm location" "${WORK}/bin/zebrunner-farm" "$output"
check_contains "settings file" "${AGENT}/config/settings.yml" "$output"
check_contains "devices file" "${AGENT}/config/devices.yml" "$output"
# a stub that behaves as a missing command, removing the stub would expose an ansible-playbook of the system
cp "${WORK}/bin/ansible-playbook" "${WORK}/ansible-playbook"
stub ansible-playbook 'echo "ansible-playbook: command not found" >&2; exit 127'
check_contains "missing ansible-playbook is reported" "'ansible-playbook' not found" "$(zbr "" status)"
mv "${WORK}/ansible-playbook" "${WORK}/bin/ansible-playbook"
mkdir -p "${WORK}/home/Library/LaunchAgents"
touch "${WORK}/home/Library/LaunchAgents/ZebrunnerDevicesListener.plist" "${WORK}/home/Library/LaunchAgents/ZebrunnerUsbmuxd.plist"
output="$(OS=Darwin zbr "" status)"
check_contains "macOS deployed launch agents" "${WORK}/home/Library/LaunchAgents/ZebrunnerUsbmuxd.plist" "$output"
check_contains "macOS settings file" "${AGENT}/config/settings.yml" "$output"

section "join"
# a fake MCloud: curl records its arguments, its stdin (the body or the headers) goes to ${WORK}/mcloud/<call>_input, it
# answers ${WORK}/mcloud/<call>_answer with the code of <call>_code or exits with <call>_exit; <call> is enroll or self
mkdir -p "${WORK}/mcloud"
# the stub body is expanded when the stub runs
# shellcheck disable=SC2016
stub curl '(IFS="|"; echo "curl|$*") >> "${STUB_DIR}/calls.log"
case "$*" in
*/api/v1/nodes/enroll*) call=enroll ;;
*/api/v1/nodes/self*) call=self ;;
*) exit 0 ;;
esac
cat > "${STUB_DIR}/mcloud/${call}_input"
exit_code="$(cat "${STUB_DIR}/mcloud/${call}_exit" 2> /dev/null)"
if [[ "${exit_code:-0}" != "0" ]]; then
  echo "curl: (${exit_code}) SSL: public key does not match pinned public key" >&2
  exit "$exit_code"
fi
printf "%s\n%s" "$(cat "${STUB_DIR}/mcloud/${call}_answer")" "$(cat "${STUB_DIR}/mcloud/${call}_code")"'
vars="${AGENT}/config/settings.yml"
cp "$vars" "${WORK}/vars.before-join"
cp "${AGENT}/config/settings.yml.original" "$vars"
pin="$(printf '%043d' 0 | tr 0 Q)="
invite="mci1.$(printf '%043d' 0 | tr 0 i)"
node_token="mcn1.host-2.$(printf '%043d' 0 | tr 0 n)"
join_string="mcloud-join://192.168.88.2:443?label=host-2&grid=192.168.88.2:4446&pin=${pin//=/%3D}&token=${invite}"
server_key="$(printf '%064d' 0 | tr 0 c)"
# enroll_answer <token> <address>: the answer of the enrollment
enroll_answer() {
  printf '{"nodeToken":"%s","label":"host-2","address":"%s","serverPublicKey":"%s","stfUrl":"https://farm.example.com",' "$1" "$2" "$server_key"
  printf '"endpoints":{"sub":"tcp://192.168.88.2:7250","push":"tcp://192.168.88.2:7270","appDealer":"tcp://192.168.88.2:7160","devDealer":"tcp://192.168.88.2:7260"}}'
}
enroll_answer "$node_token" 192.168.77.2 > "${WORK}/mcloud/enroll_answer"
echo 200 > "${WORK}/mcloud/enroll_code"
reset_calls
# the pythons of zebrunner.sh record their arguments: the secret key of the host is in none of them
real_python3="$(command -v python3)"
stub python3 "printf '%s\\n' \"\$*\" >> '${WORK}/python-args.log'; exec '${real_python3}' \"\$@\""
stub yaml-python "printf '%s\\n' \"\$*\" >> '${WORK}/python-args.log'; exec '${YAML_PYTHON}' \"\$@\""
: > "${WORK}/python-args.log"
output="$(OS=Linux YAML_PYTHON="${WORK}/bin/yaml-python" zbr "${join_string}\n" join)"
check "join enrolls the host" "0" "$?"
rm -f "${WORK}/bin/python3" "${WORK}/bin/yaml-python"
check_contains "join reports the label and the address" "enrolled in MCloud 192.168.88.2 as host-2, its address is 192.168.77.2" "$output"
check_not_contains "without the tunnel: no note of the tunnel" "The WireGuard tunnel is set up by" "$output"
check_contains "the enrollment goes to MCloud over HTTPS with the pinned key only" "--pinnedpubkey|sha256//${pin}|" "$(calls curl)"
check_contains "the enrollment URL" "https://192.168.88.2:443/api/v1/nodes/enroll" "$(calls curl)"
check_not_contains "the invite is not in the arguments of curl" "$invite" "$(calls curl)"
body="$(cat "${WORK}/mcloud/enroll_input")"
check_contains "the body has the invite" "\"invite\": \"${invite}\"" "$body"
check_contains "the body has the label" "\"label\": \"host-2\"" "$body"
secret="$(sed -n 's/^STF_ZMQ_CURVE_SECRET_KEY: "\(.*\)"$/\1/p' "$vars")"
check "join makes the CURVE key of the host" "64" "${#secret}"
check_contains "the body has the public key of the host" \
  "\"publicKey\": \"$(printf '%s\n' "$secret" | python3 "${REPO}/patch/curve_keygen.py" - | sed -n 's/^public=//p')\"" "$body"
check_not_contains "the secret key is not sent" "$secret" "$body"
wg_public_key="$(sed -n 's/.*"wgPublicKey": "\([^"]*\)".*/\1/p' <<< "$body")"
check "the body has the public WireGuard key of a new pair of the host" "yes" \
  "$([[ "$wg_public_key" =~ ^[A-Za-z0-9+/]{42}[AEIMQUYcgkosw048]=$ ]] && echo yes)"
check "MCloud without the WireGuard tunnel: no WG_ setting is written" "0" "$(grep -c '^WG_' "$vars")"
check "the script makes the public key of RFC 7748" "public=8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a" \
  "$(echo 77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a | python3 "${REPO}/patch/curve_keygen.py" - | head -1)"
check_contains "the script takes no secret key as an argument, every user sees them" "usage:" \
  "$(python3 "${REPO}/patch/curve_keygen.py" 77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a 2>&1)"
check_contains "the script refuses an invalid secret key" "must be 64 hex characters" "$(echo abc | python3 "${REPO}/patch/curve_keygen.py" - 2>&1)"
check "the secret key of the host is in no argument of python" "" "$(grep -F -- "$secret" "${WORK}/python-args.log")"
check_contains "the arguments of python are recorded" "patch/settings.py set config/settings.yml -" "$(cat "${WORK}/python-args.log")"
for line in 'MCLOUD_URL: "https://192.168.88.2:443"' "MCLOUD_TLS_PIN: \"${pin}\"" "MCLOUD_NODE_TOKEN: \"${node_token}\"" \
  "STF_ZMQ_CURVE_SERVER_PUBLIC_KEY: \"${server_key}\"" 'PUBLIC_IP: "farm.example.com"' 'PUBLIC_IP_PORT: "443"' \
  'PUBLIC_IP_PROTOCOL: "https"' 'STF_PROVIDER_CONNECT_SUB: "tcp://192.168.88.2:7250"' \
  'STF_PROVIDER_CONNECT_DEV_DEALER: "tcp://192.168.88.2:7260"' 'SELENIUM_HUB_HOST: "192.168.88.2"' \
  'SELENIUM_HUB_PORT: "4446"' 'STF_PROVIDER_HOST: "192.168.77.2"'; do
  check "join writes ${line%%:*}" "1" "$(grep -cxF -- "$line" "$vars")"
done
check "the settings are private" "600" "$(stat -c '%a' "$vars" 2> /dev/null || stat -f '%Lp' "$vars")"
backup="$(find "$(dirname "$vars")" -name 'settings.yml.bak-join-*' | head -1)"
check "the previous settings are kept, private too" "600" "$(stat -c '%a' "$backup" 2> /dev/null || stat -f '%Lp' "$backup")"
check_not_contains "the token is not printed" "$node_token" "$output"
check_not_contains "the invite is not printed" "$invite" "$output"
check_contains "the next steps are printed" "./zebrunner.sh ansible deploys them" "$output"
rm -f "${vars}".bak-join-*

cp "$vars" "${WORK}/vars.joined"
check_contains "a wrong join string fails" "not a join string of ./zebrunner.sh node-invite" "$(OS=Linux zbr "https://example.com\n" join)"
check_contains "a join string without the pin fails" "the pin of the join string is not a sha256 in base64" \
  "$(OS=Linux zbr "${join_string/pin=/pinx=}\n" join)"
echo 90 > "${WORK}/mcloud/enroll_exit"
check_contains "another TLS key of the server stops the enrollment" "the TLS key of the server is not the pinned one" \
  "$(OS=Linux zbr "${join_string}\n" join)"
rm -f "${WORK}/mcloud/enroll_exit"
echo 403 > "${WORK}/mcloud/enroll_code"
check_contains "a refused invite is explained" "MCloud refused the enrollment (HTTP 403)" "$(OS=Linux zbr "${join_string}\n" join)"
echo 200 > "${WORK}/mcloud/enroll_code"
enroll_answer "mcn1.other-host.$(printf '%043d' 0 | tr 0 n)" 192.168.77.2 > "${WORK}/mcloud/enroll_answer"
check_contains "a token of another label is refused" "MCloud answered no valid token of this label" "$(OS=Linux zbr "${join_string}\n" join)"
enroll_answer "$node_token" '192.168.77.2\nMCLOUD_NODE_TOKEN: x' > "${WORK}/mcloud/enroll_answer"
output="$(OS=Linux zbr "${join_string}\n" join)"
check_contains "an answer cannot inject settings" "the address of this host is not a host name or address" "$output"
check "a failed enrollment changes no setting" "same" "$(cmp -s "$vars" "${WORK}/vars.joined" && echo same)"
rm -f "${vars}".bak-join-*

# the WireGuard tunnel of MCloud on (README.md#wireguard-tunnel): the address of the invite is the one of the host in
# the tunnel, the grid and ZeroMQ go to MCloud at its address there
wg_server_key="$(printf '%042d' 0 | tr 0 S)A="
# enroll_answer_wg <address> <server address> <network>: the answer of the enrollment of MCloud with the tunnel on
enroll_answer_wg() {
  enroll_answer "$node_token" "$1" | sed 's/}$//'
  printf ',"wireguard":{"endpoint":"farm.example.com:51820","publicKey":"%s","serverAddress":"%s","address":"%s",' "$wg_server_key" "$2" "$1"
  printf '"network":"%s","persistentKeepalive":25}}' "$3"
}
enroll_answer_wg 10.234.0.2 10.234.0.1 10.234.0.0/24 > "${WORK}/mcloud/enroll_answer"
stub python3 "printf '%s\\n' \"\$*\" >> '${WORK}/python-args.log'; exec '${real_python3}' \"\$@\""
stub yaml-python "printf '%s\\n' \"\$*\" >> '${WORK}/python-args.log'; exec '${YAML_PYTHON}' \"\$@\""
: > "${WORK}/python-args.log"
output="$(OS=Linux YAML_PYTHON="${WORK}/bin/yaml-python" zbr "${join_string}\n" join)"
check "join with the WireGuard tunnel of MCloud" "0" "$?"
rm -f "${WORK}/bin/python3" "${WORK}/bin/yaml-python"
check_contains "join reports the tunnel" "The WireGuard tunnel of MCloud is on: MCloud is 10.234.0.1 in it" "$output"
check_contains "join tells that doctor checks the tunnel after the deploy" \
  "The WireGuard tunnel is set up by ./zebrunner.sh ansible: before it doctor checks the settings and the enrollment, after it the tunnel and the network to MCloud through it." \
  "$(unwrapped "$output")"
wg_public_key="$(sed -n 's/.*"wgPublicKey": "\([^"]*\)".*/\1/p' "${WORK}/mcloud/enroll_input")"
wg_private_key="$(sed -n 's/^WG_PRIVATE_KEY: "\(.*\)"$/\1/p' "$vars")"
check "the private WireGuard key is written" "44" "${#wg_private_key}"
check "the private WireGuard key is the one of the public key sent" "$wg_public_key" \
  "$(python3 -c 'import base64, sys; sys.path.insert(0, sys.argv[1]); from curve_keygen import x25519_base
print(base64.b64encode(x25519_base(base64.b64decode(sys.stdin.read()))).decode())' "${REPO}/patch" <<< "$wg_private_key")"
check_not_contains "the private WireGuard key is not sent" "$wg_private_key" "$(cat "${WORK}/mcloud/enroll_input")"
check_not_contains "the private WireGuard key is not printed" "$wg_private_key" "$output"
check "the private WireGuard key is in no argument of python" "" "$(grep -F -- "$wg_private_key" "${WORK}/python-args.log")"
for line in 'WG_ENABLED: true' 'WG_ADDRESS: "10.234.0.2"' 'WG_SERVER_ADDRESS: "10.234.0.1"' "WG_SERVER_PUBLIC_KEY: \"${wg_server_key}\"" \
  'WG_ENDPOINT: "farm.example.com:51820"' 'WG_NETWORK: "10.234.0.0/24"' 'WG_PERSISTENT_KEEPALIVE: 25' \
  'STF_PROVIDER_HOST: "10.234.0.2"' 'SELENIUM_HUB_HOST: "10.234.0.1"' 'SELENIUM_HUB_PORT: "4446"' \
  'STF_PROVIDER_CONNECT_SUB: "tcp://10.234.0.1:7250"' 'STF_PROVIDER_CONNECT_PUSH: "tcp://10.234.0.1:7270"' \
  'MCLOUD_URL: "https://192.168.88.2:443"' 'PUBLIC_IP: "farm.example.com"'; do
  check "the tunnel: join writes ${line%%:*}" "1" "$(grep -cxF -- "$line" "$vars")"
done
check "the settings with the private WireGuard key are private" "600" "$(stat -c '%a' "$vars" 2> /dev/null || stat -f '%Lp' "$vars")"
cp "$vars" "${WORK}/vars.wireguard"
rm -f "${vars}".bak-join-*
enroll_answer_wg 10.234.1.2 10.234.0.1 10.234.0.0/24 > "${WORK}/mcloud/enroll_answer"
check_contains "an address of the tunnel out of its network is refused" "are not in the network 10.234.0.0/24" \
  "$(OS=Linux zbr "${join_string}\n" join)"
enroll_answer_wg 10.234.0.2 10.234.0.1 10.234.0.0/24 | sed 's/"publicKey":"[^"]*"/"publicKey":"x\\nWG_ENABLED: false"/' > "${WORK}/mcloud/enroll_answer"
check_contains "an answer cannot inject settings with the key of the tunnel" "MCloud answered no valid WireGuard key" \
  "$(OS=Linux zbr "${join_string}\n" join)"
check "a failed enrollment with the tunnel changes no setting" "same" "$(cmp -s "$vars" "${WORK}/vars.wireguard" && echo same)"
# MCloud turned the tunnel off: a new join clears the settings of the tunnel, the private key too
enroll_answer "$node_token" 192.168.77.2 > "${WORK}/mcloud/enroll_answer"
OS=Linux zbr "${join_string}\n" join > /dev/null
check "the tunnel off: join turns it off" "1" "$(grep -cxF 'WG_ENABLED: false' "$vars")"
check "the tunnel off: the private WireGuard key is removed" "1" "$(grep -cx 'WG_PRIVATE_KEY:' "$vars")"
check "the tunnel off: the endpoints of the join string again" "1" "$(grep -cxF 'STF_PROVIDER_CONNECT_SUB: "tcp://192.168.88.2:7250"' "$vars")"
cp "${WORK}/vars.joined" "$vars"
chmod 600 "$vars"
rm -f "${vars}".bak-join-*

section "doctor"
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

# the remote debug through the adb relay of mcloud
printf '%s\n' "id=emu1|os=android|name=Emu|location=loc|appium_port=7471|adb_port=7472|min_port=7475|max_port=7480|connection=android-sim|wda_file=/dev/null|wda_bundleid=x|address=host:5557|wda_port=|mjpeg_port=|connect_port=" > "${WORK}/devices.txt"
check_contains "the deployed devices are checked" "Emu: no running container" "$(doctor_run)"
# the log of Appium: a refused registration with the grid, then (after STF bound the device) a registration
echo "device-Emu-emu1-appium running" > "${WORK}/docker-ps"
mkdir -p "${WORK}/docker-logs"
appium_log="${WORK}/docker-logs/device-Emu-emu1-appium"
refused="[Appium] An attempt to register with the grid https://farm.example.com:443 was unsuccessful: Device with udid emu1 is not bound to a node in STF yet."
echo "$refused" > "$appium_log"
output="$(doctor_run)"
check_contains "the running containers of a device" "ok   Emu: 1 containers run" "$output"
check_contains "a refused registration of Appium is reported" \
  "Emu: the hub refuses the Appium node: An attempt to register with the grid https://farm.example.com:443 was unsuccessful" "$output"
echo "[Appium] Appium is registered with the grid https://farm.example.com:443 after 1 failed attempt" >> "$appium_log"
check_not_contains "a registration after the refused one is not a problem" "the hub refuses the Appium node" "$(doctor_run)"
echo "[Appium] Appium successfully registered with the Selenium Grid 3 hub at https://farm.example.com:443" >> "$appium_log"
check_not_contains "nor the next registrations (the debug level)" "the hub refuses the Appium node" "$(doctor_run)"
echo "[Appium] An attempt to register with the grid https://farm.example.com:443 was unsuccessful again: Request failed with code 503" >> "$appium_log"
check_contains "a refused registration after a registration is reported" \
  "Emu: the hub refuses the Appium node: An attempt to register with the grid https://farm.example.com:443 was unsuccessful again" "$(doctor_run)"
rm -rf "${WORK}/docker-ps" "${WORK}/docker-logs"
check_contains "the remote debug of a private address is explained" \
  "adb connect of STF (the remote debug) reaches 192.168.77.2 from its network only" "$(doctor_run)"
sed -i.bak 's/^REMOTE_CONNECT_HOST:.*/REMOTE_CONNECT_HOST: farm.example.com/' "$vars" && rm -f "${vars}.bak"
check_contains "the adb relay is checked on the remote debug port of the devices" \
  "adb relay of mcloud (REMOTE_CONNECT_HOST): farm.example.com:7476 (192.168.88.2) accepts connections" "$(doctor_run)"
printf '%s\n' "id=emu1|os=android|name=Emu|location=loc|appium_port=7471|adb_port=7472|min_port=7475|max_port=7480|connection=android-sim|wda_file=/dev/null|wda_bundleid=x|address=host:5557|wda_port=|mjpeg_port=|connect_port=7499" > "${WORK}/devices.txt"
check_contains "connect_port is the remote debug port" "the remote debug ports of this host (ADB_RELAY_PORTS of mcloud must have them): 192.168.77.2:7499" "$(doctor_run)"
echo "farm.example.com:7499" > "${WORK}/net/closed"
check_contains "a missing relay tells the setting of mcloud" "ADB_RELAY=true of .env of mcloud" "$(doctor_run)"
: > "${WORK}/net/closed"
check_contains "the relay needs the address of the server for the allowlist" \
  "the adb relay of mcloud sends the address of the user in a PROXY protocol header, taken from STF_CONNECT_PROXY_FROM only" "$(doctor_run)"
echo "STF_CONNECT_PROXY_FROM: 192.168.88.2" >> "$vars"
check_not_contains "with STF_CONNECT_PROXY_FROM" "STF_CONNECT_PROXY_FROM only" "$(doctor_run)"
sed -i.bak '/^STF_CONNECT_PROXY_FROM:/d' "$vars" && rm -f "${vars}.bak"
echo "STF_CONNECT_ALLOWLIST: false" >> "$vars"
check_not_contains "nor with the allowlist off" "STF_CONNECT_PROXY_FROM only" "$(doctor_run)"
sed -i.bak '/^STF_CONNECT_ALLOWLIST:/d' "$vars" && rm -f "${vars}.bak"
check_not_contains "Linux: no warning of Docker Desktop" "Docker Desktop shows its own address" "$(doctor_run)"
cp "${WORK}/vars.joined" "$vars"
chmod 600 "$vars"

# MCloud on this machine: the devices must not use its ports
echo "192.168.88.2" >> "${WORK}/net/local"
printf '%s\n' "id=emu1|os=android|name=Emu|location=loc|appium_port=4446|adb_port=7472|min_port=7475|max_port=7480|connection=android-sim|wda_file=/dev/null|wda_bundleid=x|address=host:5557|wda_port=|mjpeg_port=|connect_port=" > "${WORK}/devices.txt"
output="$(doctor_run)"
check_contains "MCloud on this machine is reported" "MCloud runs on this machine (192.168.88.2)" "$output"
check_contains "a port of MCloud used by a device is a problem" "the devices use the ports 4446 of MCloud on this machine" "$output"
printf '%s\n' "id=emu1|os=android|name=Emu|location=loc|appium_port=7471|adb_port=7472|min_port=7475|max_port=7480|connection=android-sim|wda_file=/dev/null|wda_bundleid=x|address=host:5557|wda_port=|mjpeg_port=|connect_port=" > "${WORK}/devices.txt"
check_contains "no port of MCloud used by the devices" "the devices use no port of MCloud on this machine" "$(doctor_run)"
echo "192.168.77.2" > "${WORK}/net/local"
rm -f "${WORK}/devices.txt"

# the iOS simulators of macOS (README.md#ios-simulators): ssh answers the simulators of the user of the simulators from
# ${WORK}/simulators.json, id knows the users of ${WORK}/users
# the stub bodies are expanded when the stubs run
# shellcheck disable=SC2016
# the check of the firewall of the simulators (nc -z) prints ${WORK}/sim_reach, what the user of the simulators reaches
stub ssh '(IFS="|"; echo "ssh|$*") >> "${STUB_DIR}/calls.log"
[[ -f "${STUB_DIR}/simulators.json" ]] || { echo "Permission denied (publickey)." >&2; exit 255; }
if [[ "$*" == *"nc -z"* ]]; then
  [[ -f "${STUB_DIR}/sim_noexec" ]] && exit 255
  cat "${STUB_DIR}/sim_reach" 2> /dev/null
  echo done
  exit 0
fi
cat "${STUB_DIR}/simulators.json"'
# shellcheck disable=SC2016
stub id '[[ "$1" == "-u" && -n "$2" ]] && { grep -qx "$2" "${STUB_DIR}/users" 2> /dev/null && echo 502 && exit 0; exit 1; }
exec /usr/bin/id "$@"'
# doctor_run_macos: doctor of a macOS host
doctor_run_macos() {
  printf '' | env -i HOME="${WORK}/home" PATH="${WORK}/bin:/usr/bin:/bin:/usr/sbin:/sbin" TERM=dumb STUB_DIR="$WORK" \
    FAKE_UNAME=Darwin DOCTOR_FARM="${WORK}/farm" DOCTOR_FARM_ENV="${WORK}/farm.env" DOCTOR_DEVICES="${WORK}/devices.txt" \
    DOCTOR_SIM_FIREWALL="${WORK}/sim-firewall" DOCTOR_WG_SERVICE="${WORK}/wg-service" ZEBRUNNER_PYTHON="$YAML_PYTHON" \
    /bin/bash "${AGENT}/zebrunner.sh" doctor 2>&1 | unwrap
}
sim_udid="B1B07E76-0000-0000-0000-000000000001"
printf '%s\n' "id=${sim_udid}|os=ios|name=Sim|location=loc|appium_port=7481|adb_port=7482|min_port=7485|max_port=7490|connection=ios-sim|wda_file=|wda_bundleid=|address=|wda_port=8110|mjpeg_port=|connect_port=" > "${WORK}/devices.txt"
: > "${WORK}/users"
check_contains "the missing user of the simulators is a problem" "the user mcloud-sim of the simulators does not exist" "$(doctor_run_macos)"
echo mcloud-sim > "${WORK}/users"
reset_calls
output="$(doctor_run_macos)"
check_contains "the simulators run as the user of the simulators" "the simulators run as mcloud-sim, not as the user of the deploy" "$output"
check_contains "a refused key of the simulators is a problem" "xcrun simctl of mcloud-sim over the ssh key of the simulators failed: Permission denied (publickey)." "$output"
check_contains "doctor runs xcrun simctl as the user of the simulators with the key of the agent" \
  "-i|ssh/id_ed25519|" "$(calls ssh)"
check_contains "on the loopback" "|mcloud-sim@127.0.0.1|xcrun|simctl|list|devices|--json" "$(calls ssh)"
echo '{"devices": {"com.apple.CoreSimulator.SimRuntime.iOS-18-2": [{"udid": "OTHER"}]}}' > "${WORK}/simulators.json"
check_contains "a simulator of another user is a problem" "the simulators ${sim_udid} of the devices are not simulators of mcloud-sim" \
  "$(doctor_run_macos)"
echo "{\"devices\": {\"com.apple.CoreSimulator.SimRuntime.iOS-18-2\": [{\"udid\": \"${sim_udid}\"}]}}" > "${WORK}/simulators.json"
check_contains "the simulators of the user of the simulators" "xcrun simctl of mcloud-sim knows the simulators of the devices" \
  "$(doctor_run_macos)"
# the firewall of the simulators (README.md#ios-simulators)
check_contains "the firewall of the simulators not deployed is a warning" \
  "the firewall of the simulators is not deployed: their apps under test reach the adb server, usbmuxd and the ports of the devices of this host" \
  "$(doctor_run_macos)"
touch "${WORK}/sim-firewall"
reset_calls
check_contains "the user of the simulators reaches neither adb nor usbmuxd" \
  "ok   the firewall of the simulators is on: mcloud-sim reaches neither the adb server nor usbmuxd of this host" "$(doctor_run_macos)"
check_contains "doctor tries the relay of usbmuxd and the adb server as the user of the simulators" \
  "for p in 2222 5037; do nc -z -G 3 127.0.0.1" "$(cat "${WORK}/calls.log")"
printf '5037\nusbmuxd\n' > "${WORK}/sim_reach"
check_contains "the user of the simulators reaching adb and usbmuxd is a warning" \
  "warn the firewall of the simulators is off: mcloud-sim reaches the adb server (port 5037), the socket of usbmuxd of this host" \
  "$(doctor_run_macos)"
echo "127.0.0.1:5037" >> "${WORK}/net/closed"
reset_calls
doctor_run_macos > /dev/null
check_contains "a port the user of the deploy does not reach is not tried" "for p in 2222; do nc -z" "$(cat "${WORK}/calls.log")"
sed -i.bak '/^127.0.0.1:5037$/d' "${WORK}/net/closed" && rm -f "${WORK}/net/closed.bak"
touch "${WORK}/sim_noexec"
check_contains "a key that runs no command is reported" "the firewall of the simulators is not checked: the ssh key of the simulators runs no command" \
  "$(doctor_run_macos)"
rm -f "${WORK}/sim_noexec" "${WORK}/sim_reach"
echo "SIMULATOR_USER: $(whoami)" >> "$vars"
check_contains "the simulators as the user of the deploy are a warning" \
  "the simulators run as the user of the deploy $(whoami): their apps under test read the secrets of this host" "$(doctor_run_macos)"
sed -i.bak '/^SIMULATOR_USER:/d' "$vars" && rm -f "${vars}.bak"
check_not_contains "Linux: no check of the simulators" "iOS simulators" "$(doctor_run)"
printf '%s\n' "id=emu1|os=android|name=Emu|location=loc|appium_port=7471|adb_port=7472|min_port=7475|max_port=7480|connection=android-sim|wda_file=/dev/null|wda_bundleid=x|address=host:5557|wda_port=|mjpeg_port=|connect_port=" > "${WORK}/devices.txt"
check_contains "macOS: Docker Desktop hides the address of the users from the allowlist" \
  "Docker Desktop shows its own address to the device containers instead of the users" "$(doctor_run_macos)"
echo "STF_CONNECT_ALLOW: 192.168.65.1" >> "$vars"
check_not_contains "macOS: with STF_CONNECT_ALLOW" "Docker Desktop shows its own address" "$(doctor_run_macos)"
sed -i.bak '/^STF_CONNECT_ALLOW:/d' "$vars" && rm -f "${vars}.bak"
rm -f "${WORK}/devices.txt" "${WORK}/simulators.json" "${WORK}/users" "${WORK}/bin/ssh" "${WORK}/bin/id" "${WORK}/sim-firewall"

# the WireGuard tunnel to MCloud (README.md#wireguard-tunnel): wg shows the time of the last handshake of
# ${WORK}/wg_handshake, fails without it (no root)
# the stub body is expanded when the stub runs
# shellcheck disable=SC2016
stub wg '(IFS="|"; echo "wg|$*") >> "${STUB_DIR}/calls.log"
[[ -f "${STUB_DIR}/wg_handshake" ]] || exit 1
printf "%s\t%s\n" "server-key" "$(cat "${STUB_DIR}/wg_handshake")"'
check_not_contains "the tunnel off: no check of the tunnel" "WireGuard" "$(doctor_run)"
cp "${WORK}/vars.wireguard" "$vars"
chmod 600 "$vars"
self_answer 10.234.0.2 > "${WORK}/mcloud/self_answer"
# right after the join, before the first deploy: no service of the tunnel (${WORK}/wg-service), no interface
printf '%s\n' 10.234.0.1:4446 10.234.0.1:7250 10.234.0.1:7270 > "${WORK}/net/closed"
date +%s > "${WORK}/wg_handshake"
reset_calls
output="$(doctor_run)"
check "the tunnel before the deploy: no problem" "0" "$?"
check_contains "the tunnel before the deploy: one warning" \
  "warn the WireGuard tunnel to MCloud is not deployed yet: the interface mcloud-node, the handshake and mcloud-grid and the ZeroMQ of STF at WG_SERVER_ADDRESS 10.234.0.1 are checked after the deploy" "$output"
check_contains "the tunnel before the deploy: the deploy is the fix" "./zebrunner.sh ansible sets it up, then ./zebrunner.sh doctor again" "$output"
check_not_contains "the tunnel before the deploy: the interface is not checked" "the interface mcloud-node is down" "$output"
check "the tunnel before the deploy: the handshake is not checked" "" "$(calls wg)"
check_not_contains "the tunnel before the deploy: nothing is checked through it" "10.234.0.1:" "$output"
check_not_contains "the tunnel before the deploy: WG_ADDRESS is not checked as an address of this host" \
  "STF_PROVIDER_HOST 10.234.0.2 (10.234.0.2) is not an address of this host" "$output"
check_contains "the tunnel before the deploy: the public name of MCloud is checked" \
  "MCloud (PUBLIC_IP): farm.example.com:443 (192.168.88.2) accepts connections" "$output"
check_contains "the tunnel before the deploy: STF_PROVIDER_HOST is still WG_ADDRESS" "STF_PROVIDER_HOST 192.168.77.2 is not WG_ADDRESS 10.234.0.2" \
  "$(sed 's/^STF_PROVIDER_HOST:.*/STF_PROVIDER_HOST: "192.168.77.2"/' "${WORK}/vars.wireguard" > "$vars" && doctor_run)"
cp "${WORK}/vars.wireguard" "$vars"
chmod 600 "$vars"
: > "${WORK}/net/closed"
echo "10.234.0.2" > "${WORK}/net/local"
echo "10.234.0.2" > "${WORK}/net/source"
date +%s > "${WORK}/wg_handshake"
reset_calls
output="$(doctor_run)"
check "the tunnel up passes" "0" "$?"
check_contains "the tunnel has a section" "[ WIREGUARD TUNNEL ]" "$output"
check_contains "the interface of the tunnel is up" "the interface mcloud-node is up with WG_ADDRESS 10.234.0.2" "$output"
check_contains "a recent handshake" "the last handshake with MCloud 10.234.0.1 was" "$output"
check_contains "the handshakes of the interface mcloud-node" "show|mcloud-node|latest-handshakes" "$(calls wg)"
check_contains "mcloud-grid answers through the tunnel" \
  "mcloud-grid through the tunnel (WG_SERVER_ADDRESS): 10.234.0.1:4446 (10.234.0.1) accepts connections" "$output"
check_not_contains "the private WireGuard key is not printed" "$(sed -n 's/^WG_PRIVATE_KEY: "\(.*\)"$/\1/p' "$vars")" "$output"
echo $(($(date +%s) - 600)) > "${WORK}/wg_handshake"
check_contains "an old handshake is a problem" "seconds ago (more than 3 minutes)" "$(doctor_run)"
echo 0 > "${WORK}/wg_handshake"
check_contains "no handshake is a problem" "no handshake with MCloud 10.234.0.1 yet" "$(doctor_run)"
rm -f "${WORK}/wg_handshake"
check_contains "wg without root: the handshake is not checked" "the handshake is not checked: wg show needs root" "$(doctor_run)"
echo "10.234.0.1:4446" > "${WORK}/net/closed"
check_contains "mcloud-grid not answering through the tunnel is a problem" \
  "mcloud-grid through the tunnel (WG_SERVER_ADDRESS): 10.234.0.1:4446 (10.234.0.1) does not accept connections" "$(doctor_run)"
: > "${WORK}/net/closed"
echo "192.168.77.2" > "${WORK}/net/local"
# deployed: the service of the tunnel exists
: > "${WORK}/wg-service"
output="$(doctor_run)"
check "the tunnel down fails" "1" "$?"
check_contains "the interface of the tunnel is down" "the interface mcloud-node is down: WG_ADDRESS 10.234.0.2 is not an address of this host" "$output"
check_contains "the fix of the tunnel down" "sudo systemctl restart wg-quick@mcloud-node" "$output"
sed -i.bak 's/^WG_SERVER_PUBLIC_KEY:.*/WG_SERVER_PUBLIC_KEY: "abc"/' "$vars" && rm -f "${vars}.bak"
check_contains "an invalid WireGuard key is a problem" "WG_SERVER_PUBLIC_KEY is not a WireGuard key of ./zebrunner.sh join" "$(doctor_run)"
rm -f "${WORK}/bin/wg" "${WORK}/wg-service"
echo "192.168.77.2" > "${WORK}/net/source"
self_answer 192.168.77.2 > "${WORK}/mcloud/self_answer"
cp "${WORK}/vars.joined" "$vars"
chmod 600 "$vars"

# the settings of zebrunner-farm rendered with another STF_PROVIDER_HOST, then with the settings
if command -v ansible > /dev/null 2>&1; then
  # render_farm_env [ansible arguments...]: the settings of zebrunner-farm of the deploy of the current settings
  render_farm_env() {
    render "${AGENT}/roles/common/templates/zebrunner-farm.env" "${WORK}/farm.env" --extra-vars common_farm_os=linux \
      --extra-vars "@${AGENT}/roles/common/defaults/main.yml" --extra-vars "@${AGENT}/roles/devices/defaults/main.yml" \
      --extra-vars "@${AGENT}/versions.yml" --extra-vars "@${vars}" "$@"
  }
  cp "$FARM_SCRIPT" "${WORK}/farm"
  render_farm_env --extra-vars "STF_PROVIDER_HOST=1.2.3.4" || exit 1
  check_contains "a deployment with other settings is reported" "zebrunner-farm is deployed with other values of STF_PROVIDER_HOST" "$(doctor_run)"
  render_farm_env --extra-vars "DEVICE_VERSION=0.1" || exit 1
  check_contains "a deployment with another version is reported" "zebrunner-farm is deployed with other values of DEVICE_VERSION" "$(doctor_run)"
  mkdir -p "${WORK}/farm-lib"
  render_farm_env --extra-vars "common_farm_lib_dir=${WORK}/farm-lib" || exit 1
  check_contains "the scripts zebrunner-farm sources, missing in the folder of the deploy, are reported" \
    "the scripts zebrunner-farm sources (${WORK}/farm-lib) are missing or not the ones of this folder: utility.sh ui.sh usb_stats.py usb_map.py" \
    "$(doctor_run)"
  cp "${AGENT}/patch/utility.sh" "${AGENT}/patch/ui.sh" "${AGENT}/patch/usb_stats.py" "${AGENT}/patch/usb_map.py" "${WORK}/farm-lib/"
  check_not_contains "the scripts zebrunner-farm sources are the ones of this folder" "are missing or not the ones" "$(doctor_run)"
  echo "# changed" >> "${WORK}/farm-lib/ui.sh"
  check_contains "another script zebrunner-farm sources is reported" "are missing or not the ones of this folder: ui.sh" "$(doctor_run)"
  render_farm_env || exit 1
  chmod 644 "${WORK}/farm.env"
  output="$(doctor_run)"
  check_contains "a deployment with the settings" "zebrunner-farm is deployed with the current settings" "$output"
  check_contains "readable settings of zebrunner-farm are reported" \
    "the settings of zebrunner-farm have the secrets of the host and are readable by every user (mode 644)" "$output"
  chmod 600 "${WORK}/farm.env"
  check_not_contains "private settings of zebrunner-farm" "readable by every user" "$(doctor_run)"
  rm -f "${WORK}/farm.env"
  check_contains "the settings of a deployment are missing" "the settings of zebrunner-farm (${WORK}/farm.env) are not readable" "$(doctor_run)"
  rm -f "${WORK}/farm"
else
  skip_check "the settings of the deployed zebrunner-farm" "no ansible"
fi

output="$(doctor_run)"
check_contains "a certificate of a public CA" "a public CA signs the certificate of MCloud" "$output"
check_contains "a certificate of a public CA: the pin is not used (STF_TLS_PIN)" \
  "info public certificate, TLS pin not used" "$output"
check_not_contains "a certificate of a public CA: the containers get no pin" "send the node token only to the pinned TLS key" "$output"
check "a certificate of a public CA: no option of tlstrust.py" "farm.example.com 443 ${pin}" "$(tail -n 1 "${WORK}/tls-args")"
echo "STF_TLS_PINNED=true" > "${WORK}/farm.env"
check_contains "a deploy with the pin for a certificate of a public CA now is reported" \
  "zebrunner-farm is deployed with the TLS pin for the containers of STF, the certificate of MCloud does not use it now" "$(doctor_run)"
printf 'MCLOUD_TLS_PUBLIC=false\nSTF_TLS_PINNED=true\n' > "${WORK}/farm.env"
check_contains "a deploy for a self-signed certificate, a public one now, is reported" \
  "zebrunner-farm is deployed for a self-signed or private-CA certificate of MCloud, a public CA signs it now" "$(doctor_run)"
printf 'MCLOUD_TLS_PUBLIC=true\nSTF_TLS_PINNED=false\n' > "${WORK}/farm.env"
check_not_contains "a deploy for the certificate of a public CA is the current one" "zebrunner-farm is deployed" "$(doctor_run)"
printf 'MCLOUD_TLS_PUBLIC=false\nSTF_TLS_PINNED=true\n' > "${WORK}/farm.env"
echo pinned > "${WORK}/net/tls"
output="$(doctor_run)"
check_contains "the pinned self-signed certificate" "the containers of STF trust the pinned certificate of MCloud" "$output"
check_contains "a self-signed certificate: the containers send the node token to the pinned key only (STF_TLS_PIN)" \
  "ok   the containers of STF send the node token only to the pinned TLS key of MCloud (MCLOUD_TLS_PIN)" "$output"
check_not_contains "a self-signed certificate: the pin is used" "TLS pin not used" "$output"
check_not_contains "a deploy with the pin for a self-signed certificate is the current one" "zebrunner-farm is deployed" "$output"
printf 'MCLOUD_TLS_PUBLIC=true\nSTF_TLS_PINNED=false\n' > "${WORK}/farm.env"
check_contains "a deploy for a certificate of a public CA, a self-signed one now, is reported" \
  "zebrunner-farm is deployed for a certificate of a public CA of MCloud, it is not one now" "$(doctor_run)"
echo "STF_TLS_PINNED=false" > "${WORK}/farm.env"
check_contains "a deploy without the pin for a self-signed certificate now is reported" \
  "zebrunner-farm is deployed without the TLS pin for the containers of STF, the certificate of MCloud needs it now" "$(doctor_run)"
rm -f "${WORK}/farm.env"
echo "fail the TLS key is not the pinned one" > "${WORK}/net/tls"
check_contains "a certificate the containers do not trust is a problem" \
  "the containers of STF do not trust the certificate of MCloud: the TLS key is not the pinned one" "$(doctor_run)"
echo pinned > "${WORK}/net/tls"
echo 'STF_TLS_PIN: false' >> "$vars"
output="$(doctor_run)"
check_contains "STF_TLS_PIN false with a self-signed certificate is a warning" \
  "warn STF_TLS_PIN: false: the containers of STF send the node token to any certificate for PUBLIC_IP a public CA or the CA of MCloud issues" \
  "$output"
rm -f "${WORK}/net/tls"
output="$(doctor_run)"
check_not_contains "STF_TLS_PIN false with a certificate of a public CA: nothing to tell" "STF_TLS_PIN" "$output"
check_not_contains "STF_TLS_PIN false: no pin at all" "TLS pin not used" "$output"
sed -i.bak '/^STF_TLS_PIN:/d' "$vars" && rm -f "${vars}.bak"
echo 'STF_TLS_INSECURE: true' >> "$vars"
output="$(doctor_run)"
check_contains "STF_TLS_INSECURE is a problem" "FAIL STF_TLS_INSECURE: the containers of STF do not verify the certificate of MCloud" "$output"
check_contains "STF_TLS_INSECURE: the pin is still checked" \
  "ok   the containers of STF send the node token only to the pinned TLS key of MCloud (MCLOUD_TLS_PIN)" "$output"
check_contains "STF_TLS_INSECURE: the key only, not the chain and the name" "--pin-only" "$(tail -n 1 "${WORK}/tls-args")"
echo "fail the TLS key is not the pinned one" > "${WORK}/net/tls"
check_contains "STF_TLS_INSECURE: another key of MCloud is a problem" \
  "the containers of STF send the node token only to the pinned TLS key of MCloud, MCloud has another one: the TLS key is not the pinned one" \
  "$(doctor_run)"
rm -f "${WORK}/net/tls"
echo 'STF_TLS_INSECURE_ACKNOWLEDGED: true' >> "$vars"
output="$(doctor_run)"
check_contains "an acknowledged STF_TLS_INSECURE is a warning" \
  "warn STF_TLS_INSECURE: the containers of STF do not verify the certificate of MCloud (acknowledged)" "$output"
check_not_contains "an acknowledged STF_TLS_INSECURE is no problem" "FAIL STF_TLS_INSECURE" "$output"
sed -i.bak -e '/^STF_TLS_INSECURE:/d' -e '/^STF_TLS_INSECURE_ACKNOWLEDGED:/d' "$vars" && rm -f "${vars}.bak"
echo "192.168.88.2:4446" > "${WORK}/net/closed"
check_contains "a closed port is a problem" "192.168.88.2:4446 (192.168.88.2) does not accept connections: Connection refused" "$(doctor_run)"
: > "${WORK}/net/closed"
echo "mcloud.other.com 10.0.0.1" > "${WORK}/net/hosts"
check_contains "an unresolved server is a problem" "MCloud (PUBLIC_IP): farm.example.com is not resolved" "$(doctor_run)"
echo "farm.example.com 192.168.88.2" > "${WORK}/net/hosts"

sed -i.bak 's/^MCLOUD_NODE_TOKEN:.*/MCLOUD_NODE_TOKEN: "mcn1.x"/' "$vars" && rm -f "${vars}.bak"
check_contains "an invalid token is a problem" "MCLOUD_NODE_TOKEN is not a token of ./zebrunner.sh join" "$(doctor_run)"
check_not_contains "no access token of an admin of STF" "STF_AUTH_TOKEN" "$(doctor_run)"
echo 'STF_AUTH_TOKEN: "admin-token"' >> "$vars"
output="$(doctor_run)"
check_contains "an access token of an admin of STF is reported" \
  "STF_AUTH_TOKEN is not used: appium marks its device Unhealthy with the node token of this host" "$output"
check_contains "removing it is the fix" "delete its access token in STF (Settings, Keys)" "$output"
check_not_contains "the token is not shown" "admin-token" "$output"
chmod 644 "$vars"
check_contains "readable settings are reported" "have secrets and are readable by other users (mode 644)" "$(doctor_run)"
cp "${AGENT}/config/settings.yml.original" "$vars"
output="$(doctor_run)"
check_contains "a host without the enrollment is reported" "this host is not enrolled, empty: MCLOUD_URL MCLOUD_TLS_PIN MCLOUD_NODE_TOKEN" "$output"
check_contains "join is the fix" "./zebrunner.sh join with the join string of ./zebrunner.sh node-invite of mcloud" "$output"
mkdir -p "${AGENT}/roles/devices/vars"
touch "${AGENT}/roles/devices/vars/main.yml"
check_contains "the settings of an earlier version are a problem" \
  "roles/devices/vars/main.yml of an earlier version overrides config/settings.yml" "$(doctor_run)"
rm -rf "${AGENT}/roles/devices/vars"
mv "${AGENT}/config/devices.yml" "${WORK}/devices.yml"
check_contains "no devices file" "config/devices.yml does not exist" "$(doctor_run)"
mv "${WORK}/devices.yml" "${AGENT}/config/devices.yml"
check_contains "the devices are checked as by the deploy" "2 devices are declared, their settings are valid" "$(doctor_run)"
cp "${AGENT}/config/devices.yml" "${WORK}/devices.yml"
printf '  - {id: R28M1384YQY, os: android, name: Other, appium_port: 7501, min_port: 7505, max_port: 7510}\n' >> "${AGENT}/config/devices.yml"
check_contains "a duplicate device is a problem" "Duplicate devices found! Duplicate IDs: ['R28M1384YQY']" "$(doctor_run)"
cp "${WORK}/devices.yml" "${AGENT}/config/devices.yml"
printf '  - {id: sim1, os: ios, name: Sim, appium_port: 7501, min_port: 7505, max_port: 7510, connection: ios-sim}\n' >> "${AGENT}/config/devices.yml"
check_contains "a connection of another OS is a problem" "Invalid connection 'ios-sim' of device 'Sim'" "$(doctor_run)"
cp "${WORK}/devices.yml" "${AGENT}/config/devices.yml"
printf '  - {id: pooled, os: android, name: Pooled}\n' >> "${AGENT}/config/devices.yml"
check_contains "a device without its ports is a problem without DEVICE_PORTS" "Invalid settings of device 'Pooled'" "$(doctor_run)"
cp "$vars" "${WORK}/settings-ports.yml"
echo 'DEVICE_PORTS: 7600-7699' >> "$vars"
check_contains "the ports of DEVICE_PORTS are assigned as by the deploy" "3 devices are declared, their settings are valid" "$(doctor_run)"
echo 'DEVICE_PORTS: 7600' >> "$vars"
check_contains "an invalid DEVICE_PORTS is a problem" "DEVICE_PORTS '7600' of config/settings.yml is not a range of ports" "$(doctor_run)"
cp "${WORK}/settings-ports.yml" "$vars"
cp "${WORK}/devices.yml" "${AGENT}/config/devices.yml"
cp "$vars" "${WORK}/settings.yml"
echo "PUBLIC_IP: [demo" >> "$vars"
check_contains "settings of invalid YAML are a problem" "config/settings.yml is not valid YAML" "$(doctor_run)"
cp "${WORK}/settings.yml" "$vars"
rm -f "$vars"
check_contains "no settings" "config/settings.yml does not exist" "$(doctor_run)"
mv "${WORK}/docker" "${WORK}/bin/docker"
mv "${WORK}/netcheck.py" "${AGENT}/patch/netcheck.py"
mv "${WORK}/tlstrust.py" "${AGENT}/patch/tlstrust.py"
rm -f "${WORK}/bin/curl"
mv "${WORK}/vars.before-join" "$vars"

section "backup and restore"
zbr "n\n" backup > /dev/null
check "declined backup creates nothing" "0" "$(find "${AGENT}/backup" -name 'bak_*' | wc -l | tr -d ' ')"
OS=Linux zbr "y\n" backup > /dev/null
backup="$(cd "${AGENT}/backup" && ls -d bak_* 2> /dev/null)"
check "backup dir is created" "1" "$(echo "$backup" | grep -c '^bak_')"
for file in config/settings.yml config/devices.yml; do
  check "backup has ${file}" "yes" "$([[ -f "${AGENT}/backup/${backup}/${file}" ]] && echo yes)"
done
check "backup has the settings only" "2" "$(find "${AGENT}/backup/${backup}" -type f | wc -l | tr -d ' ')"
check "the backup is private" "700" "$(stat -c '%a' "${AGENT}/backup/${backup}" 2> /dev/null || stat -f '%Lp' "${AGENT}/backup/${backup}")"
cp "${AGENT}/config/settings.yml" "${WORK}/settings.yml"
cp "${AGENT}/config/devices.yml" "${WORK}/devices.yml"
echo "CHANGED: true" >> "${AGENT}/config/settings.yml"
rm "${AGENT}/config/devices.yml"
output="$(OS=Linux zbr "y\n${backup}\n" restore)"
check_contains "restore prints its header" "Restore MCloud Agent" "$output"
check "restore brings the settings back" "same" "$(cmp -s "${AGENT}/config/settings.yml" "${WORK}/settings.yml" && echo same)"
check "restore brings the devices back" "same" "$(cmp -s "${AGENT}/config/devices.yml" "${WORK}/devices.yml" && echo same)"
check_contains "restore asks again for an unknown backup" "does not exist" "$(OS=Linux zbr "y\nbak_none\n${backup}\n" restore)"
OS=Linux zbr "y\n" restore > /dev/null
check "restore stops at the end of the input" "1" "$?"
mkdir -p "${AGENT}/backup/bak_old/vars"
touch "${AGENT}/backup/bak_old/vars/main.yml"
check_contains "a backup of an earlier version is explained" "is a backup of an earlier version: ./zebrunner.sh migrate backup/bak_old/vars/main.yml backup/bak_old/defaults/main.yml" \
  "$(unwrapped "$(OS=Linux zbr "y\nbak_old\n" restore)")"
rm -rf "${AGENT}/backup/bak_old"

section "encrypted backup"
cp "${AGENT}/config/settings.yml" "${WORK}/settings.before-encrypted"
cp "${WORK}/bin/docker" "${WORK}/docker.before-encrypted"
encrypted="${AGENT}/backup/encrypted"
# the docker of the section: volume ls as before (the file docker-ls.fails fails it); run of a volume prints the tar of
# a folder with a record of the volume (docker-run.fails fails it); the age of the image (apk add) is the stub of age
# the stub body is expanded when the stub runs
# shellcheck disable=SC2016
stub docker '(IFS="|"; echo "docker|$*") >> "${STUB_DIR}/calls.log"
if [[ "$1 $2" == "volume ls" ]]; then
  printf "%s\n" appium-storage-volume device-iPhone-0001-lockdown device-Old-0002 devimages_cache mcloud-key-volume mcloud_rethinkdb other-volume
  [[ ! -f "${STUB_DIR}/docker-ls.fails" ]]
  exit
fi
[[ "$1" == "run" ]] || exit 0
volume=""
for arg in "$@"; do
  [[ "$arg" == *:/data:ro ]] && volume="${arg%%:*}"
done
if [[ -n "$volume" ]]; then
  [[ ! -f "${STUB_DIR}/docker-run.fails" ]] || { echo "no such volume" >&2; exit 1; }
  mkdir -p "${STUB_DIR}/volumes/${volume}"
  echo "record of ${volume}" > "${STUB_DIR}/volumes/${volume}/record"
  tar -c -C "${STUB_DIR}/volumes/${volume}" .
elif [[ "$*" == *"apk add --no-cache --quiet age"* ]]; then
  printf "age-encryption.org/v1\n"
  base64
fi'
stub hostname 'echo farm-node1'
# age and age-keygen of the host when it has them (a real encryption), otherwise a stub of age that records its arguments
# and writes the header of age and the base64 of its input; a classic X25519 key (-pq=false of age 1.3+, the key of the
# earlier versions), the ssh key is classic too
pq_recipient="age1pq1$(printf 'q%.0s' $(seq 1952))"
if command -v age > /dev/null 2>&1 && command -v age-keygen > /dev/null 2>&1; then
  real_age=true
  age-keygen -pq=false -o "${WORK}/age-key.txt" 2> /dev/null || age-keygen -o "${WORK}/age-key.txt" 2> /dev/null
  recipient="$(age-keygen -y "${WORK}/age-key.txt")"
  # post-quantum: -pq of age 1.3, the default of age 1.4+ (an age before 1.3 makes a classic key: the checks are skipped)
  age-keygen -pq -o "${WORK}/age-pq-key.txt" 2> /dev/null || age-keygen -o "${WORK}/age-pq-key.txt" 2> /dev/null
  pq_recipient="$(age-keygen -y "${WORK}/age-pq-key.txt")"
  ln -s "$(command -v age)" "${WORK}/bin/age"
else
  real_age=""
  recipient="age1ql3z7hjy54pw3hyww5ayyfg7zqgvc7w3j2elw8zmrj2kg5sfn9aqmcac8p"
  # the stub body is expanded when the stub runs
  # shellcheck disable=SC2016
  stub age '(IFS="|"; echo "age|$*") >> "${STUB_DIR}/calls.log"
printf "age-encryption.org/v1\n"
base64'
fi
ssh_recipient="ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPiAYO4fWdpyfldQF5VZTu68vT1SdwudUZ4ydApP8okc"
# decrypted <archive>: the tar of the archive on stdout
decrypted() {
  if [[ -n "$real_age" ]]; then
    age -d -i "${WORK}/age-key.txt" "$1" 2> /dev/null
  else
    tail -n +2 "$1" | base64 -d
  fi
}
# with_settings <lines...>: the settings of the section with the lines added
with_settings() {
  cp "${WORK}/settings.before-encrypted" "${AGENT}/config/settings.yml"
  printf '%s\n' "$@" >> "${AGENT}/config/settings.yml"
}
# archives: the names of the files of the folder of the encrypted archives, the hidden ones too, sorted on one line
archives() {
  local path
  for path in "$encrypted"/* "$encrypted"/.[!.]*; do
    [[ -e "$path" ]] && echo "${path##*/}"
  done | LC_ALL=C sort | paste -s -d ' ' -
}
# plain_backups: the number of the folders of the backup of config/
plain_backups() {
  find "${AGENT}/backup" -maxdepth 1 -name 'bak_*' | wc -l | tr -d ' '
}
# sha256_of <file>: the SHA-256 of the file in hex
sha256_of() {
  if command -v sha256sum > /dev/null 2>&1; then
    sha256sum < "$1" | cut -d ' ' -f 1
  else
    shasum -a 256 < "$1" | cut -d ' ' -f 1
  fi
}

reset_calls
before="$(plain_backups)"
output="$(OS=Linux zbr "y\n" backup)"
check "without BACKUP_AGE_RECIPIENTS: the backup of before" "0" "$?"
check "without BACKUP_AGE_RECIPIENTS: the backup of config/ is made" "$((before + 1))" "$(plain_backups)"
check "without BACKUP_AGE_RECIPIENTS: no encrypted archive" "no" "$([[ -e "$encrypted" ]] && echo yes || echo no)"
check "without BACKUP_AGE_RECIPIENTS: no age, no docker" "" "$(calls age)$(calls docker)"
check_not_contains "without BACKUP_AGE_RECIPIENTS: no encrypted backup in the output" "ENCRYPTED" "$output"
with_settings "BACKUP_AGE_RECIPIENTS:"
reset_calls
OS=Linux zbr "" backup --yes > /dev/null
check "an empty BACKUP_AGE_RECIPIENTS: the backup of before" "0" "$?"
check "an empty BACKUP_AGE_RECIPIENTS: no encrypted archive, no age, no docker" "no" \
  "$([[ -e "$encrypted" || -n "$(calls age)$(calls docker)" ]] && echo yes || echo no)"

printf 'the identity\n' > "${WORK}/supervision.p12"
with_settings "MDM_SUPERVISION_P12: ${WORK}/supervision.p12" "BACKUP_AGE_RECIPIENTS:" "  - ${recipient}" \
  "  - ${ssh_recipient} admin@example.com"
reset_calls
before="$(plain_backups)"
touch "${WORK}/before-encrypted"
output="$(OS=Linux zbr "" backup -y)"
check "a backup with the recipients exits with 0" "0" "$?"
check "the backup of config/ is made too" "$((before + 1))" "$(plain_backups)"
name="$(cd "$encrypted" && ls mcloud-agent-*.tar.age 2> /dev/null)"
check "one encrypted archive: mcloud-agent-<host>-<UTC time>.tar.age" "1" "$(grep -cE '^mcloud-agent-farm-node1-[0-9]{8}T[0-9]{6}Z\.tar\.age$' <<< "$name")"
check "the archive and its .sha256 only, no partial file" "${name} ${name}.sha256" "$(archives)"
check_contains "the output tells the archive" "Encrypted archive: backup/encrypted/${name}" "$output"
check "the folder is private" "700" "$(stat -c '%a' "$encrypted" 2> /dev/null || stat -f '%Lp' "$encrypted")"
check "the archive is private" "600" "$(stat -c '%a' "${encrypted}/${name}" 2> /dev/null || stat -f '%Lp' "${encrypted}/${name}")"
check "the .sha256 is private" "600" "$(stat -c '%a' "${encrypted}/${name}.sha256" 2> /dev/null || stat -f '%Lp' "${encrypted}/${name}.sha256")"
check "the .sha256 is the line of sha256sum of the archive" "$(sha256_of "${encrypted}/${name}")  ${name}" "$(cat "${encrypted}/${name}.sha256")"
check "the archive is of age" "age-encryption.org/v1" "$(head -n 1 "${encrypted}/${name}")"
listing="$(decrypted "${encrypted}/${name}" | tar -tf - | paste -s -d ' ' -)"
check "the archive: the settings, the devices, the supervision identity, the volumes of the secrets" \
  "config/settings.yml config/devices.yml host${WORK}/supervision.p12 volumes/device-iPhone-0001-lockdown.tar volumes/mcloud-key-volume.tar" \
  "$listing"
mkdir -p "${WORK}/decrypted"
decrypted "${encrypted}/${name}" | tar -xf - -C "${WORK}/decrypted"
check "the settings in the archive are the ones of config/" "same" "$(cmp -s "${WORK}/decrypted/config/settings.yml" "${AGENT}/config/settings.yml" && echo same)"
check "the supervision identity in the archive" "the identity" "$(cat "${WORK}/decrypted/host${WORK}/supervision.p12")"
check "a volume is a tar of its files" "record of mcloud-key-volume" "$(tar -xOf "${WORK}/decrypted/volumes/mcloud-key-volume.tar" ./record)"
rm -rf "${WORK}/decrypted"
check "the volumes are read by a one-shot container without network, read-only" \
  "run|--rm|--network|none|-v|device-iPhone-0001-lockdown:/data:ro|alpine:3.24.4|tar|-c|-C|/data|.
run|--rm|--network|none|-v|mcloud-key-volume:/data:ro|alpine:3.24.4|tar|-c|-C|/data|." \
  "$(calls docker | grep '^run|')"
if [[ -n "$real_age" ]]; then
  skip_check "age gets the recipients, an ssh key without its comment" "the age of the host runs"
else
  check "age gets the recipients, an ssh key without its comment" "-r|${recipient}|-r|${ssh_recipient}" "$(calls age)"
fi
check "nothing else is written: no plain tar on disk" "${encrypted}/${name} ${encrypted}/${name}.sha256" \
  "$(find "$AGENT" "${WORK}/home" -newer "${WORK}/before-encrypted" -type f ! -path "${AGENT}/backup/bak_*" | sort | paste -s -d ' ' -)"
rm -f "${WORK}/before-encrypted"

# age of the alpine image without the one of the host; a comma-separated list
rm -f "${WORK}/bin/age"
rm -rf "$encrypted"
with_settings "BACKUP_AGE_RECIPIENTS: ${recipient}, ${ssh_recipient}"
if env PATH=/usr/bin:/bin:/usr/sbin:/sbin bash -c 'command -v age' > /dev/null 2>&1; then
  skip_check "without age on the host: age of the alpine image" "this host has age in /usr/bin or /bin"
else
  reset_calls
  output="$(OS=Linux zbr "" backup --yes)"
  check "without age on the host: the backup exits with 0" "0" "$?"
  check_contains "without age on the host: age of the image" "age of the image alpine:3.24.4 (this host has none)" "$output"
  check_contains "without age on the host: age of a one-shot container of the image" \
    "run|--rm|-i|alpine:3.24.4|sh|-c|apk add --no-cache --quiet age < /dev/null > /dev/null || exit 1; exec age \"\$@\"|sh|-r|${recipient}|-r|${ssh_recipient}" \
    "$(calls docker)"
  check "without age on the host: one archive and its .sha256" "2" "$(archives | wc -w | tr -d ' ')"
fi
if [[ -n "$real_age" ]]; then
  ln -s "$(command -v age)" "${WORK}/bin/age"
else
  # the stub body is expanded when the stub runs
  # shellcheck disable=SC2016
  stub age '(IFS="|"; echo "age|$*") >> "${STUB_DIR}/calls.log"
printf "age-encryption.org/v1\n"
base64'
fi

# invalid settings: the backup of config/ is made, the encrypted archive is not
rm -rf "$encrypted"
for value in "age1bad" "${recipient}, ssh-ed25519 AAAAB3NzaC1yc2EAAAADAQAB" "ssh-dss AAAAB3NzaC1kc3M" "' , '"; do
  with_settings "BACKUP_AGE_RECIPIENTS: ${value}"
  reset_calls
  before="$(plain_backups)"
  output="$(OS=Linux zbr "" backup --yes)"
  check "an invalid recipient (${value}): exit 1" "1" "$?"
  check_contains "an invalid recipient (${value}): the error" "the encrypted archive is not made" "$output"
  check "an invalid recipient (${value}): the backup of config/ is made" "$((before + 1))" "$(plain_backups)"
  check "an invalid recipient (${value}): no archive, no age, no docker" "no" \
    "$([[ -e "$encrypted" || -n "$(calls age)$(calls docker)" ]] && echo yes || echo no)"
done
check_contains "the invalid recipient is named" "BACKUP_AGE_RECIPIENTS: 'age1bad' is not an age recipient" \
  "$(unwrapped "$(with_settings "BACKUP_AGE_RECIPIENTS: age1bad" && OS=Linux zbr "" backup --yes)")"
reset_calls
check_contains "a post-quantum recipient is not mixed with a classic one" "cannot be mixed with the classic ones" \
  "$(unwrapped "$(with_settings "BACKUP_AGE_RECIPIENTS: ${pq_recipient}, ${recipient}" && OS=Linux zbr "" backup --yes)")"
check "a post-quantum recipient and a classic one: no archive, no age" "no" \
  "$([[ -e "$encrypted" || -n "$(calls age)$(calls docker)" ]] && echo yes || echo no)"
with_settings "BACKUP_AGE_RECIPIENTS: ${pq_recipient}"
if [[ -n "$real_age" && "$pq_recipient" != age1pq1* ]]; then
  skip_check "a post-quantum recipient (age1pq1...)" "the age of the host is older than 1.3"
else
  output="$(OS=Linux zbr "" backup --yes)"
  check "a post-quantum recipient (age1pq1...): exit 0" "0" "$?"
  check "a post-quantum recipient (age1pq1...): an archive and its .sha256" "2" "$(archives | wc -w | tr -d ' ')"
  [[ -n "$real_age" ]] || check "a post-quantum recipient (age1pq1...): age gets it" "-r|${pq_recipient}" "$(calls age)"
  rm -rf "$encrypted"
fi
for value in 0 -1 x 1.5; do
  with_settings "BACKUP_AGE_RECIPIENTS: ${recipient}" "BACKUP_KEEP: ${value}"
  output="$(OS=Linux zbr "" backup --yes)"
  check "BACKUP_KEEP: ${value} is refused" "1" "$?"
  check_contains "BACKUP_KEEP: ${value} is named" "BACKUP_KEEP is not a positive integer: '${value}'" "$(unwrapped "$output")"
done
check "an invalid BACKUP_KEEP makes no archive" "no" "$([[ -e "$encrypted" ]] && echo yes || echo no)"

# docker does not answer, a volume is not read: no archive, no partial file
with_settings "BACKUP_AGE_RECIPIENTS: ${recipient}"
touch "${WORK}/docker-ls.fails"
output="$(OS=Linux zbr "" backup --yes)"
check "docker does not answer: exit 1" "1" "$?"
check_contains "docker does not answer: the error" "The docker volumes are not listed" "$output"
check "docker does not answer: no archive" "" "$(archives)"
rm -f "${WORK}/docker-ls.fails"
touch "${WORK}/docker-run.fails"
output="$(OS=Linux zbr "" backup --yes)"
check "a volume is not read: exit 1" "1" "$?"
check_contains "a volume is not read: the reason" "the volume device-iPhone-0001-lockdown is not read: no such volume" "$output"
check_contains "a volume is not read: the archive is not made" "The encrypted archive is not made" "$output"
check "a volume is not read: no archive, no partial file" "" "$(archives)"
rm -f "${WORK}/docker-run.fails"

# BACKUP_KEEP: the newest archives of this host are kept, not the ones of another host
with_settings "BACKUP_AGE_RECIPIENTS: ${recipient}" "BACKUP_KEEP: 2"
mkdir -p "$encrypted"
for old in mcloud-agent-farm-node1-20200101T000000Z mcloud-agent-farm-node1-20200102T000000Z mcloud-agent-farm-node1-b-20200101T000000Z; do
  echo old > "${encrypted}/${old}.tar.age"
  echo old > "${encrypted}/${old}.tar.age.sha256"
done
output="$(OS=Linux zbr "" backup --yes)"
check "a backup with BACKUP_KEEP exits with 0" "0" "$?"
# the newest one: the glob is sorted
for name in "$encrypted"/mcloud-agent-farm-node1-2*.tar.age; do
  name="${name##*/}"
done
check "BACKUP_KEEP: 2 keeps the newest 2 archives of this host and their .sha256, the ones of another host stay" \
  "mcloud-agent-farm-node1-20200102T000000Z.tar.age mcloud-agent-farm-node1-20200102T000000Z.tar.age.sha256 ${name} ${name}.sha256 mcloud-agent-farm-node1-b-20200101T000000Z.tar.age mcloud-agent-farm-node1-b-20200101T000000Z.tar.age.sha256" \
  "$(archives)"
check_contains "the removed archives are told" "Removed 1 older encrypted archives" "$output"
chmod 755 "$encrypted"
OS=Linux zbr "" backup --yes > /dev/null
check "the folder of an earlier mode is private again" "700" "$(stat -c '%a' "$encrypted" 2> /dev/null || stat -f '%Lp' "$encrypted")"

output="$(OS=Linux zbr "" backup --bogus)"
check "backup with an unknown option exits with 2" "2" "$?"
check_contains "backup with an unknown option shows its usage" "> ./zebrunner.sh backup [-y|--yes]" "$output"
rm -rf "$encrypted" "${WORK}/bin/age" "${WORK}/bin/hostname" "${WORK}/volumes" "${WORK}/supervision.p12" "${WORK}/age-key.txt"
mv "${WORK}/docker.before-encrypted" "${WORK}/bin/docker"
mv "${WORK}/settings.before-encrypted" "${AGENT}/config/settings.yml"

section "migrate"
cp "${AGENT}/config/settings.yml" "${WORK}/settings.saved"
cp "${AGENT}/config/devices.yml" "${WORK}/devices.saved"
cp "${AGENT}/config/settings.yml.original" "${AGENT}/config/settings.yml"
cp "${AGENT}/config/devices.yml.original" "${AGENT}/config/devices.yml"
check_contains "nothing to migrate without the files of an earlier version" "nothing to migrate" "$(OS=Linux zbr "" migrate)"
mkdir -p "${AGENT}/roles/devices/vars" "${AGENT}/defaults"
cat > "${AGENT}/roles/devices/vars/main.yml" << 'EOF'
---
STF_DOCKER_NETWORK: infra
PUBLIC_IP: old.example.com
PUBLIC_IP_PORT: 80
MCLOUD_NODE_TOKEN: "mcn1.old-host.secret-token-value"
STF_PROVIDER_NAME: mcloud-linux
# the devices of the earlier version
devices:
  # the phone on the desk
  - id: OLD1
    os: android
    name: Old_Phone
    appium_port: 7421
    min_port: 7425
    max_port: 7430
EOF
printf 'DEVICE_IMAGE: public.ecr.aws/zebrunner/mcloud-device\nDEVICE_VERSION: 9.9-local\nAPPIUM_RELAXED_SECURITY: true\n' > "${AGENT}/defaults/main.yml"
output="$(OS=Linux zbr "n\n" migrate)"
check_contains "the files of an earlier version are found" "roles/devices/vars/main.yml defaults/main.yml" "$output"
check_contains "a changed setting is shown" '+PUBLIC_IP: "old.example.com"' "$output"
check_contains "a number keeps its type" "+PUBLIC_IP_PORT: 80" "$output"
check_contains "a secret is hidden" "+MCLOUD_NODE_TOKEN: ******" "$output"
check_not_contains "the value of a secret is not shown" "secret-token-value" "$output"
check_contains "a changed version is shown" '+DEVICE_VERSION: "9.9-local"' "$output"
check_contains "a changed option of Appium is shown" "+APPIUM_RELAXED_SECURITY: true" "$output"
check_not_contains "a value the deploy has already is not shown" "STF_PROVIDER_NAME" "$output"
check_not_contains "an unchanged image is not shown" "DEVICE_IMAGE" "$output"
check_contains "the devices are shown" "+  - id: OLD1" "$output"
check "a declined migration changes nothing" "same" "$(cmp -s "${AGENT}/config/settings.yml" "${AGENT}/config/settings.yml.original" && echo same)"
check "a declined migration keeps the files of an earlier version" "yes" "$([[ -f "${AGENT}/roles/devices/vars/main.yml" ]] && echo yes)"
output="$(OS=Linux zbr "y\n" migrate)"
check_contains "the migration writes the settings" "Written: config/settings.yml" "$output"
check "the setting is migrated" 'PUBLIC_IP: "old.example.com"' "$(grep '^PUBLIC_IP:' "${AGENT}/config/settings.yml")"
check "the version is migrated" 'DEVICE_VERSION: "9.9-local"' "$(grep '^DEVICE_VERSION:' "${AGENT}/config/settings.yml")"
check "the migrated settings are private" "600" "$(stat -c '%a' "${AGENT}/config/settings.yml" 2> /dev/null || stat -f '%Lp' "${AGENT}/config/settings.yml")"
check "the previous settings are kept" "same" "$(cmp -s "${AGENT}/config/settings.yml.bak" "${AGENT}/config/settings.yml.original" && echo same)"
check_contains "the devices are migrated with their comments" "  # the phone on the desk
  - id: OLD1" "$(cat "${AGENT}/config/devices.yml")"
check_not_contains "the example devices are replaced" "R28M1384YQY" "$(cat "${AGENT}/config/devices.yml")"
check "the settings of an earlier version are renamed" "no yes" \
  "$([[ -f "${AGENT}/roles/devices/vars/main.yml" ]] && echo yes || echo no) $([[ -f "${AGENT}/roles/devices/vars/main.yml.migrated" ]] && echo yes)"
check "the defaults of an earlier version are renamed" "yes" "$([[ -f "${AGENT}/defaults/main.yml.migrated" ]] && echo yes)"
check_contains "a second migration has nothing to do" "nothing to migrate" "$(OS=Linux zbr "" migrate)"
mkdir -p "${WORK}/old-backup"
printf 'PUBLIC_IP: backup.example.com\n' > "${WORK}/old-backup/main.yml"
OS=Linux zbr "y\n" migrate "${WORK}/old-backup/main.yml" > /dev/null
check "a file given is migrated" 'PUBLIC_IP: "backup.example.com"' "$(grep '^PUBLIC_IP:' "${AGENT}/config/settings.yml")"
check "a file given is not renamed" "yes" "$([[ -f "${WORK}/old-backup/main.yml" ]] && echo yes)"
rm -rf "${AGENT}/roles/devices/vars" "${AGENT}/defaults" "${AGENT}/config/"*.bak
mv "${WORK}/settings.saved" "${AGENT}/config/settings.yml"
mv "${WORK}/devices.saved" "${AGENT}/config/devices.yml"

section "autostart"
# systemctl: is-enabled answers by ${WORK}/autostart_on, the other calls are recorded
# the stub body is expanded when the stub runs
# shellcheck disable=SC2016
stub systemctl '(IFS="|"; echo "systemctl|$*") >> "${STUB_DIR}/calls.log"
[[ "$1" == "is-enabled" ]] && { [[ -f "${STUB_DIR}/autostart_on" ]]; exit; }
exit 0'
reset_calls
output="$(OS=Linux zbr "" autostart)"
check_contains "Linux: autostart is off" "Autostart is off: ./zebrunner.sh autostart enable" "$output"
check_contains "Linux: AUTOSTART true of the settings: the next deploy installs it" "warn AUTOSTART: true of 'config/settings.yml': the next deploy installs the autostart." "$output"
check "Linux: the status adds nothing" "" "$(calls sudo)"
output="$(OS=Linux zbr "n\n" autostart enable)"
check_contains "Linux: enable tells the unit" "creates /etc/systemd/system/mcloud-farm.service (mode 644)" "$output"
check_contains "Linux: enable shows the content of the unit" "ExecStart=/usr/local/bin/zebrunner-farm start --quiet" "$output"
check_contains "Linux: the unit is the file of the deploy" "$(sed -n 2p "${AGENT}/roles/common/files/mcloud-farm.service")" "$output"
check_contains "Linux: enable tells nothing starts now" "it runs at the next boot, nothing starts now" "$(unwrapped "$output")"
check "Linux: a declined enable changes nothing" "" "$(calls sudo)"
OS=Linux zbr "y\n" autostart enable > /dev/null
check "Linux: enable creates and enables the unit with sudo" "tee|/etc/systemd/system/mcloud-farm.service
chmod|644|/etc/systemd/system/mcloud-farm.service
systemctl|daemon-reload
systemctl|enable|mcloud-farm.service" "$(calls sudo)"
touch "${WORK}/autostart_on"
check_contains "Linux: the status of the enabled autostart" "Autostart is on: /etc/systemd/system/mcloud-farm.service" "$(OS=Linux zbr "" autostart)"
check_contains "Linux: status of the agent shows the autostart" "/etc/systemd/system/mcloud-farm.service" "$(OS=Linux zbr "" status)"
reset_calls
OS=Linux zbr "n\n" autostart disable > /dev/null
check "Linux: a declined disable changes nothing" "" "$(calls sudo)"
OS=Linux zbr "y\n" autostart disable > /dev/null
check "Linux: disable removes the unit with sudo" "systemctl|disable|mcloud-farm.service
rm|-f|/etc/systemd/system/mcloud-farm.service
systemctl|daemon-reload" "$(calls sudo)"
check "Linux: disable writes AUTOSTART false, the next deploy keeps it off" "AUTOSTART: false" "$(grep '^AUTOSTART:' "$vars")"
rm -f "${WORK}/autostart_on"
output="$(OS=Linux zbr "" autostart)"
check_not_contains "Linux: the autostart off with AUTOSTART false: nothing to warn" "warn" "$output"
sed -i.bak '/^AUTOSTART:/d' "$vars" && rm -f "${vars}.bak"
check_contains "Linux: AUTOSTART not set: the deploy keeps the autostart" "AUTOSTART is not set in 'config/settings.yml': the deploy keeps the autostart as it is." "$(OS=Linux zbr "" autostart)"
OS=Linux zbr "y\n" autostart enable > /dev/null
check "Linux: enable writes AUTOSTART true" "AUTOSTART: true" "$(tail -n 1 "$vars")"
check "Linux: the settings stay private" "600" "$(stat -c '%a' "$vars" 2> /dev/null || stat -f '%Lp' "$vars")"
touch "${WORK}/autostart_on"
sed -i.bak 's/^AUTOSTART:.*/AUTOSTART: false/' "$vars" && rm -f "${vars}.bak"
check_contains "Linux: the autostart on with AUTOSTART false: the next deploy removes it" \
  "warn AUTOSTART: false of 'config/settings.yml': the next deploy removes the autostart." "$(OS=Linux zbr "" autostart)"
OS=Linux zbr "" autostart enable > /dev/null
check "Linux: enable of an enabled autostart writes AUTOSTART true" "AUTOSTART: true" "$(grep '^AUTOSTART:' "$vars")"
rm -f "${WORK}/autostart_on"

plist="${WORK}/home/Library/LaunchAgents/ZebrunnerFarmStart.plist"
output="$(OS=Darwin zbr "n\n" autostart enable)"
check_contains "macOS: enable tells the launch agent" "It creates ${plist}: a launch agent" "$(unwrapped "$output")"
check_contains "macOS: enable shows its content" "exec /usr/local/bin/zebrunner-farm start --quiet" "$output"
check "macOS: a declined enable creates nothing" "no" "$([[ -f "$plist" ]] && echo yes || echo no)"
reset_calls
OS=Darwin zbr "y\n" autostart enable > /dev/null
check "macOS: enable creates the launch agent" "yes" "$([[ -f "$plist" ]] && echo yes)"
check "macOS: the launch agent is valid XML" "ok" "$(python3 -c 'import plistlib, sys; plistlib.load(open(sys.argv[1], "rb")); print("ok")' "$plist" 2>&1)"
check_contains "macOS: the launch agent logs into the agent dir" "${AGENT}/logs/autostart.log" "$(cat "$plist")"
check_contains "macOS: the launch agent waits for the WireGuard tunnel when it is on" \
  "/usr/local/bin/zebrunner-farm __tunnel-ready &amp;&amp; exec /usr/local/bin/zebrunner-farm start --quiet" "$(cat "$plist")"
check "macOS: enable needs no sudo and loads nothing now" "" "$(calls sudo)$(calls launchctl)"
check_contains "macOS: the status of the enabled autostart" "Autostart is on: ${plist}" "$(OS=Darwin zbr "" autostart)"
if command -v ansible > /dev/null 2>&1; then
  render "${AGENT}/roles/common/templates/ZebrunnerFarmStart.plist" "${WORK}/ansible.plist" --extra-vars "agent_dir=${AGENT}" || exit 1
  check "macOS: the launch agent is the one the deploy renders" "same" "$(cmp -s "$plist" "${WORK}/ansible.plist" && echo same)"
else
  skip_check "macOS: the launch agent is the one the deploy renders" "no ansible"
fi
OS=Darwin zbr "y\n" autostart disable > /dev/null
check "macOS: disable removes the launch agent" "no" "$([[ -f "$plist" ]] && echo yes || echo no)"
check_contains "macOS: disable unloads it" "bootout|" "$(calls launchctl)"
check_contains "an unknown action shows the usage" "> ./zebrunner.sh autostart [status|enable|disable]" "$(zbr "" autostart on)"
OS=Darwin zbr "y\n" autostart enable > /dev/null

section "shutdown"
for profile in .bashrc .zshrc; do
  echo "export ZEBRUNNER_MCLOUD_AGENT_DIR=${AGENT}" > "${WORK}/home/${profile}"
done
output="$(OS=Darwin zbr "n\n" shutdown)"
check_contains "declined shutdown is cancelled" "Shutdown cancelled" "$output"
check "declined shutdown keeps the variable" "1" "$(exports .zshrc)"
check "declined shutdown keeps the launch agents" "yes" "$([[ -f "${WORK}/home/Library/LaunchAgents/ZebrunnerUsbmuxd.plist" ]] && echo yes)"

reset_calls
mkdir -p "${WORK}/home/.ssh" "${AGENT}/ssh"
printf 'ssh-ed25519 AAAA other@host\nrestrict ssh-ed25519 BBBB zebrunner-mcloud-simulators\n' > "${WORK}/home/.ssh/authorized_keys"
touch "${AGENT}/ssh/id_ed25519" "${AGENT}/ssh/id_ed25519.pub"
touch "${WORK}/home/Library/LaunchAgents/ZebrunnerWirelessWatchdog.plist"
OS=Darwin zbr "y\n" shutdown > /dev/null
check "macOS: the ssh key of the simulators is unauthorized, the other keys are kept" "ssh-ed25519 AAAA other@host" \
  "$(cat "${WORK}/home/.ssh/authorized_keys")"
check "macOS: the ssh key of the simulators is removed" "no" "$([[ -e "${AGENT}/ssh" ]] && echo yes || echo no)"
check "macOS: launch agents are unloaded: the listener, usbmuxd, the wireless watchdog and the autostart" "4" \
  "$(calls launchctl | grep -c '^bootout|')"
check "macOS: launch agents are removed" "0" "$(find "${WORK}/home/Library/LaunchAgents" -name '*.plist' | wc -l | tr -d ' ')"
check "macOS: the variable is removed from the profiles" "0 0" "$(exports .bashrc) $(exports .zshrc)"
check "macOS: containers are removed" "down" "$(calls zebrunner-farm)"
check "macOS: the volumes of the agent are removed, the others are kept" "volume|rm|appium-storage-volume
volume|rm|device-iPhone-0001-lockdown
volume|rm|device-Old-0002
volume|rm|devimages_cache
volume|rm|mcloud-key-volume" "$(calls docker | grep '^volume|rm|')"
check "macOS: deployed files are removed" "rm|-vf|/usr/local/bin/zebrunner-device-listener
rm|-vf|/usr/local/bin/usbmuxd_watch
rm|-vf|/etc/newsyslog.d/zebrunner-mcloud.conf
rm|-vf|/usr/local/bin/zebrunner-farm
rm|-vf|/usr/local/lib/zebrunner-farm/utility.sh|/usr/local/lib/zebrunner-farm/ui.sh|/usr/local/lib/zebrunner-farm/usb_stats.py|/usr/local/lib/zebrunner-farm/usb_map.py
rm|-vf|/usr/local/etc/zebrunner-farm.env
rm|-vf|/usr/local/bin/mcloud-devices.txt" "$(calls sudo | grep '^rm|')"
check "macOS: no udev and systemd" "" "$(calls sudo | grep -E '^(udevadm|systemctl)\|')"
check "macOS: no firewall of the simulators to remove" "" "$(calls sudo | grep 'sim-firewall')"
check "macOS: the autostart is removed" "no" "$([[ -f "${WORK}/home/Library/LaunchAgents/ZebrunnerFarmStart.plist" ]] && echo yes || echo no)"
check "macOS: settings are removed" "no no" \
  "$([[ -f "${AGENT}/config/settings.yml" ]] && echo yes || echo no) $([[ -f "${AGENT}/config/devices.yml" ]] && echo yes || echo no)"
touch "${AGENT}/config/settings.yml" "${AGENT}/config/devices.yml"

# the firewall of the iOS simulators removes itself (README.md#ios-simulators)
touch "${WORK}/sim-firewall"
reset_calls
output="$(OS=Darwin zbr "y\n" shutdown)"
check "macOS: the firewall of the simulators is removed" "${WORK}/sim-firewall|uninstall" "$(calls sudo | grep 'sim-firewall')"
check_contains "macOS: with a message" "Removing the firewall of the iOS simulators" "$output"
touch "${AGENT}/config/settings.yml" "${AGENT}/config/devices.yml"

reset_calls
OS=Linux zbr "y\n" shutdown > /dev/null
check "Linux: no launch agents" "" "$(calls launchctl)"
check "Linux: no firewall of the simulators" "" "$(calls sudo | grep 'sim-firewall')"
check "Linux: the pair records of the iOS devices are removed" "volume|rm|device-iPhone-0001-lockdown" \
  "$(calls docker | grep '^volume|rm|device-iPhone')"
check "Linux: udev rules and deployed files are removed" "rm|-vf|/etc/udev/rules.d/90_mcloud.rules
rm|-vf|/etc/systemd/system/mcloud-wireless-watchdog.timer|/etc/systemd/system/mcloud-wireless-watchdog.service
rm|-vf|/etc/systemd/system/mcloud-device-restart@.service
rm|-vf|/etc/systemd/system/mcloud-device-down@.service
rm|-vf|/etc/bash_completion.d/zebrunner-farm
rm|-vf|/usr/local/bin/zebrunner-farm
rm|-vf|/usr/local/lib/zebrunner-farm/utility.sh|/usr/local/lib/zebrunner-farm/ui.sh|/usr/local/lib/zebrunner-farm/usb_stats.py|/usr/local/lib/zebrunner-farm/usb_map.py
rm|-vf|/usr/local/etc/zebrunner-farm.env
rm|-vf|/usr/local/bin/mcloud-devices.txt" "$(calls sudo | grep '^rm|')"
check "Linux: udev and systemd forget the removed rules and units" "udevadm|control|--reload
systemctl|daemon-reload" "$(calls sudo | grep -E '^(udevadm|systemctl)\|')"
check "Linux: settings are removed" "no no" \
  "$([[ -f "${AGENT}/config/settings.yml" ]] && echo yes || echo no) $([[ -f "${AGENT}/config/devices.yml" ]] && echo yes || echo no)"

touch "${AGENT}/config/settings.yml" "${AGENT}/config/devices.yml"
reset_calls
output="$(FAKE_VOLUMES="other-volume" OS=Linux zbr "y\n" shutdown)"
check_contains "no volume of the agent is reported" "No MCloud Agent volumes found" "$output"
check "no volume of the agent: nothing is removed" "" "$(calls docker | grep '^volume|rm|')"
check_contains "the confirmation tells that the devices trust the host again" "the devices ask to trust it again after a new setup" "$output"

finish
