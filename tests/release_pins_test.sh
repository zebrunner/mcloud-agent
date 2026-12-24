#!/bin/bash
# Tests of tests/release_pins.sh, the hook of make release, with gh and docker stubs on a copy of versions.yml: the
# images of the devices are pinned to the latest releases of their repositories (the GitHub release marked Latest),
# the STF of the pinned mcloud-device must be TAG_STF of the latest release of mcloud; a missing release or image or
# another STF fails it and changes nothing.
source "$(dirname "$0")/lib.sh"
cd "$REPO" || exit 1

require_cmd jq

DIGEST="sha256:$(printf '1%.0s' {1..64})"
STF_DIGEST="sha256:$(printf 'a%.0s' {1..64})"
TREE="${WORK}/tree"
FILES="${WORK}/files"

# gh: the latest release of ${STUB_DIR}/latest-<repository> through the filter of --jq (none with an empty file) and
# the files of ${STUB_DIR}/files/<repository>/<ref>, fails without them; docker: a digest for the images of
# ${STUB_DIR}/images, fails for another one
cat > "${WORK}/bin/gh" << 'EOF'
#!/bin/bash
(IFS='|'; echo "gh|$*") >> "${STUB_DIR}/calls.log"
case "$*" in
  "api graphql "*)
    for arg; do [[ "$arg" != name=* ]] || repo="${arg#name=}"; done
    [[ -f "${STUB_DIR}/latest-${repo}" ]] || exit 1
    while [[ $# -gt 0 && "$1" != --jq ]]; do shift; done
    jq -n --arg tag "$(cat "${STUB_DIR}/latest-${repo}")" \
      '{data: {repository: {latestRelease: (if $tag == "" then null else {tagName: $tag} end)}}}' | jq -r "$2"
    ;;
  *"/contents/"*)
    path="${4#repos/zebrunner/}"
    cat "${STUB_DIR}/files/${path%%/*}/${path##*ref=}" 2> /dev/null
    ;;
  *) exit 1 ;;
esac
EOF
cat > "${WORK}/bin/docker" << EOF
#!/bin/bash
(IFS='|'; echo "docker|\$*") >> "\${STUB_DIR}/calls.log"
grep -qxF "\${@: -1}" "\${STUB_DIR}/images" 2> /dev/null || exit 1
echo "${DIGEST}"
EOF
chmod +x "${WORK}/bin/gh" "${WORK}/bin/docker"

# tree: the worktree of a release, versions.yml of this repository
tree() {
  rm -rf "$TREE"
  mkdir -p "$TREE"
  cp versions.yml "$TREE"
  reset_calls
}

# pins <version>: the output of the hook in the worktree, its status in ${WORK}/status
pins() {
  (cd "$TREE" && PATH="${WORK}/bin:${PATH}" STUB_DIR="$WORK" "${REPO}/tests/release_pins.sh" "$@" 2>&1)
  echo "$?" > "${WORK}/status"
}

# value <variable>: the value of versions.yml of the worktree
value() {
  sed -n "s/^$1: //p" "${TREE}/versions.yml"
}

# unchanged <description>: versions.yml of the worktree is the one of develop
unchanged() {
  check "${1}: versions.yml is not changed" "" "$(diff versions.yml "${TREE}/versions.yml")"
}

# releases <TAG_STF of mcloud> <FROM of mcloud-device>: the latest releases of the repositories, their published
# images, TAG_STF of the latest release of mcloud (3.3) and the Dockerfile of the latest release of mcloud-device (3.2)
releases() {
  echo 3.2 > "${WORK}/latest-mcloud-device"
  echo 3.1.7 > "${WORK}/latest-appium"
  echo 2.1.1 > "${WORK}/latest-mcloud-ios-connector"
  echo 2.0.10 > "${WORK}/latest-mcloud-android-connector"
  echo 3.3 > "${WORK}/latest-mcloud"
  printf '%s\n' public.ecr.aws/zebrunner/mcloud-device:3.2 public.ecr.aws/zebrunner/appium:3.1.7 \
    public.ecr.aws/zebrunner/mcloud-ios-connector:2.1.1 public.ecr.aws/zebrunner/mcloud-android-connector:2.0.10 > "${WORK}/images"
  rm -rf "$FILES"
  mkdir -p "${FILES}/mcloud" "${FILES}/mcloud-device"
  printf '%s\n' "# MCloud" "TAG_SELENIUM_HUB=3.2" "TAG_STF=$1" "TAG_MDM=1.0.3" > "${FILES}/mcloud/3.3"
  printf '%s\n' "FROM --platform=\${BUILDPLATFORM} golang:1.26.5-alpine@${DIGEST} AS tools" "" "$2" "" \
    'ENTRYPOINT ["/opt/zebrunner/entrypoint.sh"]' > "${FILES}/mcloud-device/3.2"
}

# latest <repository>: the call of gh of the latest release of the repository
latest() {
  # shellcheck disable=SC2016 # the variables of GraphQL
  echo "api|graphql|-f|owner=zebrunner|-f|name=$1|-f|query=query(\$owner: String!, \$name: String!) { repository(owner: \$owner, name: \$name) { latestRelease { tagName } } }|--jq|.data.repository.latestRelease.tagName // \"\""
}

section "the pins of develop"
releases 3.2 "FROM public.ecr.aws/zebrunner/stf:3.2@${STF_DIGEST}"
tree
out="$(pins 3.5)"
check "the hook passes" "0" "$(cat "${WORK}/status")"
check "the latest releases and the files of the repositories" \
  "$(latest mcloud-device)
$(latest appium)
$(latest mcloud-ios-connector)
$(latest mcloud-android-connector)
$(latest mcloud)
api|-H|Accept: application/vnd.github.raw|repos/zebrunner/mcloud/contents/.env.original?ref=3.3
api|-H|Accept: application/vnd.github.raw|repos/zebrunner/mcloud-device/contents/Dockerfile?ref=3.2" "$(calls gh)"
check "the images of the latest releases" \
  "buildx|imagetools|inspect|--format|{{.Manifest.Digest}}|public.ecr.aws/zebrunner/mcloud-device:3.2
buildx|imagetools|inspect|--format|{{.Manifest.Digest}}|public.ecr.aws/zebrunner/appium:3.1.7
buildx|imagetools|inspect|--format|{{.Manifest.Digest}}|public.ecr.aws/zebrunner/mcloud-ios-connector:2.1.1
buildx|imagetools|inspect|--format|{{.Manifest.Digest}}|public.ecr.aws/zebrunner/mcloud-android-connector:2.0.10" "$(calls docker)"
check "the versions are the releases" "3.2 3.1.7 2.1.1 2.0.10" \
  "$(value DEVICE_VERSION) $(value APPIUM_VERSION) $(value IOS_CONNECTOR_VERSION) $(value ANDROID_CONNECTOR_VERSION)"
check "nothing else changes in versions.yml" "" \
  "$(diff <(grep -vE '^(DEVICE|APPIUM|IOS_CONNECTOR|ANDROID_CONNECTOR)_VERSION:' versions.yml) \
    <(grep -vE '^(DEVICE|APPIUM|IOS_CONNECTOR|ANDROID_CONNECTOR)_VERSION:' "${TREE}/versions.yml"))"
check_contains "the pinned releases are printed" "release_pins: DEVICE_VERSION of 3.5 is the release 3.2 of zebrunner/mcloud-device" "$out"
check_contains "the STF is printed" "release_pins: mcloud-device 3.2 is on STF 3.2, TAG_STF of the release 3.3 of mcloud" "$out"
check "no other file is left" "versions.yml" "$(ls -A "$TREE")"
pins 3.5 > /dev/null
check "a second run: the same pins" "0 3.2" "$(cat "${WORK}/status") $(value DEVICE_VERSION)"

section "the pins of main"
tree
sed -i.bak -E 's/^(DEVICE|APPIUM|IOS_CONNECTOR|ANDROID_CONNECTOR)_VERSION: .*/\1_VERSION: 3.0/' "${TREE}/versions.yml"
rm -f "${TREE}/versions.yml.bak"
pins 3.5.1 > /dev/null
check "the pins of the release before (main merged into develop): pinned again" "0 3.2 3.1.7 2.1.1 2.0.10" \
  "$(cat "${WORK}/status") $(value DEVICE_VERSION) $(value APPIUM_VERSION) $(value IOS_CONNECTOR_VERSION) $(value ANDROID_CONNECTOR_VERSION)"
releases 3.2 "FROM public.ecr.aws/zebrunner/stf:3.2@${STF_DIGEST} AS stf"
tree
pins 3.5 > /dev/null
check "a FROM with a stage name: passes" "0" "$(cat "${WORK}/status")"

section "the STF of mcloud-device and mcloud"
releases 3.3 "FROM public.ecr.aws/zebrunner/stf:3.2@${STF_DIGEST}"
tree
out="$(pins 3.5)"
check "mcloud-device on an earlier STF than mcloud: fails" "1" "$(cat "${WORK}/status")"
check_contains "an earlier STF of mcloud-device: release mcloud-device" \
  "release_pins: the release 3.2 of mcloud-device is on STF 3.2, the release 3.3 of mcloud on STF 3.3 (TAG_STF): release mcloud-device on STF 3.3 first" "$out"
unchanged "an earlier STF of mcloud-device"

releases 3.2 "FROM public.ecr.aws/zebrunner/stf:3.10@${STF_DIGEST}"
out="$(pins 3.5)"
check "mcloud on an earlier STF than mcloud-device: fails" "1" "$(cat "${WORK}/status")"
check_contains "an earlier STF of mcloud: release mcloud" \
  "release_pins: the release 3.2 of mcloud-device is on STF 3.10, the release 3.3 of mcloud on STF 3.2 (TAG_STF): release mcloud with TAG_STF=3.10 first" "$out"
unchanged "an earlier STF of mcloud"

releases develop-latest "FROM public.ecr.aws/zebrunner/stf:3.2@${STF_DIGEST}"
out="$(pins 3.5)"
check "TAG_STF of mcloud is not a release: fails" "1" "$(cat "${WORK}/status")"
check_contains "TAG_STF is not a release: the error" \
  "release_pins: TAG_STF of the release 3.3 of mcloud is 'develop-latest', not a release of STF: release mcloud first" "$out"
unchanged "TAG_STF is not a release"

for from in "FROM public.ecr.aws/zebrunner/stf:develop-latest" "FROM public.ecr.aws/zebrunner/stf:3.2" \
  "FROM public.ecr.aws/zebrunner/stf:3.3-develop-latest@${STF_DIGEST}" "FROM ubuntu:26.04"; do
  releases 3.2 "$from"
  out="$(pins 3.5)"
  check "${from%@*}: fails" "1" "$(cat "${WORK}/status")"
  check_contains "${from%@*}: the error" \
    "release_pins: the release 3.2 of mcloud-device is not on a release of STF (FROM public.ecr.aws/zebrunner/stf:<release>@sha256:<digest>): release mcloud-device on the STF 3.2 of mcloud first" "$out"
  unchanged "${from%@*}"
done

releases 3.2 "FROM public.ecr.aws/zebrunner/stf:3.2@${STF_DIGEST}"
rm -f "${FILES}/mcloud/3.3"
out="$(pins 3.5)"
check "the .env.original of mcloud is not read: fails" "1" "$(cat "${WORK}/status")"
check_contains "not read: the error" "release_pins: .env.original of zebrunner/mcloud at 3.3 is not read: gh auth status" "$out"
unchanged "not read"

section "refused"
releases 3.2 "FROM public.ecr.aws/zebrunner/stf:3.2@${STF_DIGEST}"
tree
for args in "" "3" "3.5-rc1" "v3.5" "3.5 3.6"; do
  # the arguments are split on purpose: one or two of them
  # shellcheck disable=SC2086
  out="$(pins $args)"
  check "arguments '${args}': refused" "1" "$(cat "${WORK}/status")"
  check_contains "arguments '${args}': the usage" "release_pins: usage: tests/release_pins.sh <X.Y or X.Y.Z>" "$out"
done
check "a refused version reads no release" "" "$(calls gh)"
unchanged "a refused version"

echo v2.0.0 > "${WORK}/latest-mcloud-android-connector"
out="$(pins 3.5)"
check "a latest release of mcloud-android-connector that is not a version: fails" "1" "$(cat "${WORK}/status")"
check_contains "a latest release that is not a version: the error" \
  "release_pins: zebrunner/mcloud-android-connector has no release (its latest GitHub release is not a tag X.Y or X.Y.Z: 'v2.0.0'): release it first" "$out"
unchanged "a latest release that is not a version"

releases 3.2 "FROM public.ecr.aws/zebrunner/stf:3.2@${STF_DIGEST}"
: > "${WORK}/latest-mcloud"
out="$(pins 3.5)"
check "no release of mcloud: fails" "1" "$(cat "${WORK}/status")"
check_contains "no release of mcloud: the error" "release_pins: zebrunner/mcloud has no release" "$out"
unchanged "no release of mcloud"

releases 3.2 "FROM public.ecr.aws/zebrunner/stf:3.2@${STF_DIGEST}"
rm -f "${WORK}/latest-appium"
out="$(pins 3.5)"
check "the latest release is not read: fails" "1" "$(cat "${WORK}/status")"
check_contains "the latest release is not read: the error" \
  "release_pins: the latest release of zebrunner/appium is not read: gh auth status" "$out"
unchanged "the latest release is not read"

releases 3.2 "FROM public.ecr.aws/zebrunner/stf:3.2@${STF_DIGEST}"
grep -v mcloud-ios-connector "${WORK}/images" > "${WORK}/images.new" && mv "${WORK}/images.new" "${WORK}/images"
out="$(pins 3.5)"
check "the image of a release is not published: fails" "1" "$(cat "${WORK}/status")"
check_contains "not published: the error" \
  "release_pins: the image public.ecr.aws/zebrunner/mcloud-ios-connector:2.1.1 of the release 2.1.1 of zebrunner/mcloud-ios-connector is not published (docker buildx imagetools inspect)" "$out"
unchanged "not published: the images before it are not pinned either"

releases 3.2 "FROM public.ecr.aws/zebrunner/stf:3.2@${STF_DIGEST}"
sed -i.bak '/^APPIUM_VERSION:/d' "${TREE}/versions.yml"
out="$(pins 3.5)"
check "a versions.yml without APPIUM_VERSION: fails" "1" "$(cat "${WORK}/status")"
check_contains "without APPIUM_VERSION: the error" "release_pins: versions.yml has no line APPIUM_VERSION: <tag>" "$out"

finish
