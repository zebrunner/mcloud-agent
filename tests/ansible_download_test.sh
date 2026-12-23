#!/bin/bash
# Ansible roles: the images download with a stubbed docker and the clone of the Developer Disk Images.
source "$(dirname "$0")/lib.sh"
# shellcheck source=ansible_lib.sh
source "${REPO}/tests/ansible_lib.sh"

section "images download"
# docker: pulls fail for images matching $FAIL_PULL, only images matching $LOCAL_IMAGE exist locally
cat > "${WORK}/bin/docker" << 'EOF'
#!/bin/bash
(IFS='|'; echo "docker|$*") >> "${STUB_DIR}/calls.log"
case "$1 $2" in
  "pull "*)
    if [[ -n "$FAIL_PULL" && "$*" == *"$FAIL_PULL"* ]]; then echo "simulated pull failure" >&2; exit 1; fi ;;
  "image inspect")
    if [[ -n "$LOCAL_IMAGE" && "$3" == *"$LOCAL_IMAGE"* ]]; then echo "[{}]"; exit 0; fi
    echo "Error: No such image: $3" >&2; exit 1 ;;
esac
exit 0
EOF
chmod +x "${WORK}/bin/docker"
export STUB_DIR="$WORK"
# the Developer Disk Images: a local repository instead of GitHub, cloned into the work folder
ddi_commit() {
  mkdir -p "${WORK}/ddi-origin/$1"
  echo "$1" > "${WORK}/ddi-origin/$1/DeveloperDiskImage.dmg"
  git -C "${WORK}/ddi-origin" add -A
  git -C "${WORK}/ddi-origin" -c user.name=test -c user.email=test@example.com commit -q -m "$1"
}
git init -q -b main "${WORK}/ddi-origin"
git -C "${WORK}/ddi-origin" config uploadpack.allowFilter true
ddi_commit DeveloperDiskImages/15.0
ddi_commit PersonalizedImages/Xcode_iOS_DDI_Personalized
ddi_commit PersonalizedImages/Xcode_iOS_DDI_Cryptex
git -C "${WORK}/ddi-origin" tag v1
ddi_commit DeveloperDiskImages/16.7
printf 'DDI_REPO: "file://%s"\nDDI_DIR: "%s"\n' "${WORK}/ddi-origin" "${WORK}/ddi" > "${WORK}/play-download/config/settings.yml"
reset_calls
output="$(playbook download)"
check_contains "all images pulled" "failed=0" "$output"
check "no shared network with a network per device (the default)" "0" "$(calls docker | grep -c '^network|')"
printf 'DEVICE_NETWORK_ISOLATION: false\n' >> "${WORK}/play-download/config/settings.yml"
reset_calls
playbook download > /dev/null
check "DEVICE_NETWORK_ISOLATION=false: the shared network is created after pulling" "network|inspect|infra" \
  "$(calls docker | grep '^network|')"
check "the images are pulled for the platform of the host" "4" "$(calls docker | grep -c '^pull|public.ecr.aws/')"
check "appium is pulled for linux/amd64" "pull|--platform|linux/amd64|public.ecr.aws/zebrunner/appium:" \
  "$(calls docker | grep '^pull|.*appium:' | sed 's/:[^:]*$/:/')"
check "both connectors are pulled without a list of devices" "2" "$(calls docker | grep -c '^pull|.*-connector:')"
reset_calls
output="$(playbook download --extra-vars '{"devices": [{"id": "a", "os": "android"}, {"id": "b", "os": "android"}]}')"
check_contains "the pulls for the Android devices" "failed=0" "$output"
check "the Android devices: the android connector only" "pull|public.ecr.aws/zebrunner/mcloud-android-connector:" \
  "$(calls docker | grep '^pull|.*-connector:' | sed 's/:[^:]*$/:/')"
check "the Android devices: the other images" "3" "$(calls docker | grep -c '^pull|public.ecr.aws/')"
reset_calls
output="$(playbook download --extra-vars '{"devices": [{"id": "a", "os": "ios"}]}')"
check "the iOS devices: the ios connector only" "pull|public.ecr.aws/zebrunner/mcloud-ios-connector:" \
  "$(calls docker | grep '^pull|.*-connector:' | sed 's/:[^:]*$/:/')"
reset_calls
output="$(FAIL_PULL=appium LOCAL_IMAGE=appium playbook download)"
check_contains "failed pull of a local image is reported" "ignoring" "$output"
check_contains "failed pull of a local image does not stop the deploy" "failed=0" "$output"
check "deploy continues with the network" "1" "$(calls docker | grep -c '^network|')"
reset_calls
output="$(FAIL_PULL=appium playbook download)"
check_contains "missing image stops the deploy" "No such image: public.ecr.aws/zebrunner/appium" "$output"
check "deploy stops before the network" "0" "$(calls docker | grep -c '^network|')"
check_contains "check mode skips the pulls" "failed=0" "$(FAIL_PULL=appium playbook download --check)"
# the plays of agent.yml become root: docker runs as the user all the same, become of a task would call the stub and fail
stub become "(IFS='|'; echo \"become|\$*\") >> '${WORK}/calls.log'; exit 1"
reset_calls
output="$(playbook download --become --extra-vars "ansible_become_exe=${WORK}/bin/become")"
check_contains "the pulls of a play that becomes root pass" "failed=0" "$output"
check "docker runs as the user, not as root" "" "$(calls become)"
check "docker runs as the user: the pulls" "4" "$(calls docker | grep -c '^pull|public.ecr.aws/')"

section "Developer Disk Images"
ddi="${WORK}/ddi/DeveloperDiskImages"
# ddi_versions <folder>: the versions of the images of a clone
ddi_versions() {
  find "$1" -mindepth 1 -maxdepth 1 -type d -exec basename {} \; 2> /dev/null | sort | paste -s -d ' ' -
}
check "the images are cloned without a list of devices" "15.0 16.7" "$(ddi_versions "$ddi")"
check "the clone is shallow" "true" "$(git -C "${WORK}/ddi" rev-parse --is-shallow-repository 2> /dev/null)"
check "the personalized images are checked out, the Cryptex ones are not" "Xcode_iOS_DDI_Personalized" \
  "$(ddi_versions "${WORK}/ddi/PersonalizedImages")"
output="$(playbook download)"
check_contains "an update without a new commit is not a change" "changed=0" "$output"
ddi_commit DeveloperDiskImages/17.0
output="$(playbook download --extra-vars '{"devices": [{"id": "a", "os": "ios"}]}')"
check_contains "the update for the iOS devices" "failed=0" "$output"
check "the iOS devices: the clone is updated" "15.0 16.7 17.0" "$(ddi_versions "$ddi")"
check_contains "a new commit is a change" "changed=1" "$output"
echo "local" > "${ddi}/16.7/DeveloperDiskImage.dmg"
playbook download > /dev/null
check "a local change is dropped" "DeveloperDiskImages/16.7" "$(cat "${ddi}/16.7/DeveloperDiskImage.dmg")"
output="$(playbook download --extra-vars '{"devices": [{"id": "a", "os": "ios"}], "DDI_VERSION": "v1"}')"
check "DDI_VERSION: a tag" "15.0" "$(ddi_versions "$ddi")"
rm -rf "${WORK}/ddi"
git clone -q "file://${WORK}/ddi-origin" "${WORK}/ddi"
output="$(playbook download)"
check "an earlier full clone: the Cryptex images are removed" "Xcode_iOS_DDI_Personalized" \
  "$(ddi_versions "${WORK}/ddi/PersonalizedImages")"
check "an earlier full clone: the images are kept" "15.0 16.7 17.0" "$(ddi_versions "$ddi")"
rm -rf "${WORK}/ddi"
output="$(playbook download --extra-vars '{"devices": [{"id": "a", "os": "android"}]}')"
check "the Android devices: no clone" "no" "$([[ -e "${WORK}/ddi" ]] && echo yes || echo no)"
output="$(playbook download --extra-vars '{"devices": [{"id": "a", "os": "ios"}], "DDI_ENABLED": false}')"
check "DDI_ENABLED false: no clone" "no" "$([[ -e "${WORK}/ddi" ]] && echo yes || echo no)"
mkdir -p "${WORK}/agent"
output="$(playbook download --extra-vars "{\"devices\": [{\"id\": \"a\", \"os\": \"ios\"}], \"DDI_DIR\": \"\", \"agent_dir\": \"${WORK}/agent\"}")"
check "DDI_DIR empty: DeveloperDiskImages of the agent folder" "15.0 16.7 17.0" \
  "$(ddi_versions "${WORK}/agent/DeveloperDiskImages/DeveloperDiskImages")"
output="$(playbook download --extra-vars "{\"devices\": [{\"id\": \"a\", \"os\": \"ios\"}], \"DDI_REPO\": \"file://${WORK}/missing\"}")"
check_contains "a failed clone is reported" "The Developer Disk Images of file://${WORK}/missing (main) are not updated" "$output"
check_contains "a failed clone does not stop the deploy" "failed=0" "$output"

finish
