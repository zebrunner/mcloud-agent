#!/bin/bash
# tests/release_pins.sh <version>: the hook of make release (tests/release.sh, CONVENTIONS.md#versions), run at the top
# of the worktree of the branch release-<version>: DEVICE_VERSION, APPIUM_VERSION, IOS_CONNECTOR_VERSION and
# ANDROID_CONNECTOR_VERSION of versions.yml are pinned to the latest releases of mcloud-device, appium,
# mcloud-ios-connector and mcloud-android-connector (the highest tag of numbers of each one); UPLOADER_VERSION is a
# release already (artifacts-uploader has no develop-latest). develop takes develop-latest and never gets the pins
# (README.md#development). The STF of the pinned mcloud-device (the FROM of its Dockerfile at its release) must be
# TAG_STF of the latest release of mcloud (its .env.original at its highest tag of numbers): the release order is stf,
# mcloud-device, mcloud, then mcloud-agent. It fails, and changes nothing, when a repository has no release, the image
# of a release is not published or the STF of mcloud-device and mcloud differ. The golden files of the tests name the
# images by <NAME_VERSION>: a pin changes none of them. The changes are left to tests/release.sh, which commits them.
# Keep it compatible with the macOS system bash 3.2.

# the pins: <variable of versions.yml> <repository> <image>, one a line
PINS="DEVICE_VERSION zebrunner/mcloud-device public.ecr.aws/zebrunner/mcloud-device
APPIUM_VERSION zebrunner/appium public.ecr.aws/zebrunner/appium
IOS_CONNECTOR_VERSION zebrunner/mcloud-ios-connector public.ecr.aws/zebrunner/mcloud-ios-connector
ANDROID_CONNECTOR_VERSION zebrunner/mcloud-android-connector public.ecr.aws/zebrunner/mcloud-android-connector"
VERSIONS=versions.yml
MCLOUD_REPO=zebrunner/mcloud
DEVICE_REPO=zebrunner/mcloud-device
# the STF base image of a release of mcloud-device: pinned by its tag and digest (the hook of mcloud-device)
STF_FROM='^FROM public\.ecr\.aws/zebrunner/stf:([0-9]+(\.[0-9]+)*)@sha256:[0-9a-f]{64}( |$)'

# die <message>: prints the error and exits with 1
die() {
  echo "release_pins: $1" >&2
  exit 1
}

# say <message>
say() {
  echo "release_pins: $1"
}

# greater <a> <b>: the version a is greater than b, a missing number is 0 (3.2 is 3.2.0), as tests/release.sh
greater() {
  local IFS=. i x y
  local -a a b
  read -r -a a <<< "$1"
  read -r -a b <<< "$2"
  for ((i = 0; i < ${#a[@]} || i < ${#b[@]}; i++)); do
    x=$((10#${a[i]:-0}))
    y=$((10#${b[i]:-0}))
    if ((x != y)); then
      ((x > y))
      return
    fi
  done
  return 1
}

# latest_release <repository>: the highest tag of numbers of the repository of GitHub
latest_release() {
  local tags tag latest=""
  tags="$(gh api --paginate "repos/$1/tags?per_page=100" --jq '.[].name')" || die "the tags of $1 are not read: gh auth status"
  while read -r tag; do
    [[ "$tag" =~ ^[0-9]+(\.[0-9]+)*$ ]] || continue
    if [[ -z "$latest" ]] || greater "$tag" "$latest"; then
      latest="$tag"
    fi
  done <<< "$tags"
  [[ -n "$latest" ]] || die "$1 has no release (a tag X.Y or X.Y.Z): release it first"
  echo "$latest"
}

# file_at <repository> <path> <ref>: the content of a file of the repository at the ref
file_at() {
  gh api -H "Accept: application/vnd.github.raw" "repos/$1/contents/$2?ref=$3" ||
    die "$2 of $1 at $3 is not read: gh auth status"
}

[[ $# -eq 1 && "$1" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]] || die "usage: tests/release_pins.sh <X.Y or X.Y.Z>"
version="$1"
while read -r variable _ _; do
  [[ "$(grep -c "^${variable}: " "$VERSIONS" 2> /dev/null)" -eq 1 ]] || die "${VERSIONS} has no line ${variable}: <tag>"
done <<< "$PINS"

# every release is found and published before a file is changed
pins=""
device=""
while read -r variable repo image; do
  release="$(latest_release "$repo")" || exit 1
  digest="$(docker buildx imagetools inspect --format '{{.Manifest.Digest}}' "${image}:${release}" 2> /dev/null)"
  [[ "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] ||
    die "the image ${image}:${release} of the release ${release} of ${repo} is not published (docker buildx imagetools inspect)"
  pins="${pins}${variable} ${release} ${repo}"$'\n'
  [[ "$repo" != "$DEVICE_REPO" ]] || device="$release"
done <<< "$PINS"

# the STF of mcloud-device is the one of the latest release of mcloud
mcloud="$(latest_release "$MCLOUD_REPO")" || exit 1
env_file="$(file_at "$MCLOUD_REPO" .env.original "$mcloud")" || exit 1
mcloud_stf="$(sed -n 's/^TAG_STF=//p' <<< "$env_file" | tail -n 1)"
[[ "$mcloud_stf" =~ ^[0-9]+(\.[0-9]+)*$ ]] ||
  die "TAG_STF of the release ${mcloud} of mcloud is '${mcloud_stf}', not a release of STF: release mcloud first (make release of mcloud pins the latest release of STF)"
dockerfile="$(file_at "$DEVICE_REPO" Dockerfile "$device")" || exit 1
device_stf="$(grep -E "$STF_FROM" <<< "$dockerfile" | sed -E 's#^FROM public\.ecr\.aws/zebrunner/stf:([^@]+)@.*#\1#')"
[[ "$device_stf" =~ ^[0-9]+(\.[0-9]+)*$ ]] ||
  die "the release ${device} of mcloud-device is not on a release of STF (FROM public.ecr.aws/zebrunner/stf:<release>@sha256:<digest>): release mcloud-device on the STF ${mcloud_stf} of mcloud first (make release of mcloud-device)"
if [[ "$device_stf" != "$mcloud_stf" ]]; then
  if greater "$device_stf" "$mcloud_stf"; then
    die "the release ${device} of mcloud-device is on STF ${device_stf}, the release ${mcloud} of mcloud on STF ${mcloud_stf} (TAG_STF): release mcloud with TAG_STF=${device_stf} first (make release of mcloud pins the latest release of STF)"
  fi
  die "the release ${device} of mcloud-device is on STF ${device_stf}, the release ${mcloud} of mcloud on STF ${mcloud_stf} (TAG_STF): release mcloud-device on STF ${mcloud_stf} first (make release of mcloud-device pins the latest release of STF)"
fi

while read -r variable release repo; do
  [[ -n "$variable" ]] || continue
  pinned="$(sed -E "s#^${variable}: .*#${variable}: ${release}#" "$VERSIONS")" || die "${VERSIONS} is not pinned"
  printf '%s\n' "$pinned" > "$VERSIONS" || die "${VERSIONS} is not written"
  [[ "$(grep -cxF "${variable}: ${release}" "$VERSIONS")" -eq 1 ]] || die "${variable} of ${VERSIONS} is not ${release}"
  say "${variable} of ${version} is the release ${release} of ${repo}"
done <<< "$pins"
say "mcloud-device ${device} is on STF ${device_stf}, TAG_STF of the release ${mcloud} of mcloud"
