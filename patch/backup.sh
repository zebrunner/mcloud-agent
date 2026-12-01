#!/bin/bash
# `./zebrunner.sh backup` and `restore` (README.md#settings): the local settings of config/ only, the code of the agent
# comes from git; with BACKUP_AGE_RECIPIENTS also the encrypted archive of the secrets of this host
# (README.md#encrypted-backup). Sourced by zebrunner.sh after patch/utility.sh and patch/ui.sh.

# the folder of the encrypted archives: mcloud-agent-<host>-<UTC time>.tar.age and its <name>.sha256
BACKUP_ENCRYPTED_DIR="backup/encrypted"
# NAME=value of the settings of backup_encrypted (patch/settings.py), the python with PyYAML that read them
BACKUP_SETTINGS=""
BACKUP_PYTHON=""

# backup_files: the files of a backup, relative to the agent folder
backup_files() {
  echo "$SETTINGS_FILE" "$DEVICES_FILE"
}

# backup [-y|--yes]: the settings of config/ into a private folder of backup/ (README.md#settings), then the encrypted
# archive of backup_encrypted; --yes: no question. Exits with 1 when the encrypted archive is not made
backup() {
  local yes=""
  local arg
  for arg in "$@"; do
    case "$arg" in
    -y | --yes) yes=true ;;
    *)
      {
        ui_callout error "Unknown option '${arg}' of backup."
        ui_usage "./zebrunner.sh backup [-y|--yes]"
        echo ""
      } >&2
      exit 2
      ;;
    esac
  done
  ui_section "Backup" "" "Backup MCloud Agent in '${ZEBRUNNER_MCLOUD_AGENT_DIR}'"

  [[ -n "$yes" ]] || confirm "" "Do you want to do a backup now?" "n" || exit 0
  local backup_dir_name
  backup_dir_name="backup/bak_$(date +%d-%m-%Y_%H-%M)_$(random_string 5)"
  # the settings have secrets: the backup is private
  if ! (umask 077 && mkdir -p "${backup_dir_name}/config" 2> /dev/null); then
    ui_fail "mkdir for '${backup_dir_name}/config' failed"
    exit 1
  fi
  ui_ok "Creating backup directory: ${backup_dir_name}"

  local file
  for file in $(backup_files); do
    if cp -p "$file" "${backup_dir_name}/config/" 2> /dev/null; then
      ui_ok "Backing up the settings: '${file}' -> '${backup_dir_name}/config/'"
    else
      ui_fail "cp for '${file}' failed"
    fi
  done

  local status=0
  backup_encrypted || status=1
  echo ""
  ui_rule
  [[ "$status" -eq 0 ]] || exit 1
}

#### The encrypted backup

# backup_setting <name>: the value of a setting of BACKUP_SETTINGS
backup_setting() {
  sed -n "s/^$1=//p" <<< "$BACKUP_SETTINGS" | tail -n 1
}

# backup_trim <text>: the text without the spaces around it
backup_trim() {
  local text="$1"
  text="${text#"${text%%[![:space:]]*}"}"
  echo "${text%"${text##*[![:space:]]}"}"
}

# backup_ssh_key <type> <base64>: 0 when the base64 of the public key starts with its type, as the one of every ssh key
backup_ssh_key() {
  case "$1 $2" in
  "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5"* | "ssh-rsa AAAAB3NzaC1yc2E"*) return 0 ;;
  esac
  return 1
}

# backup_recipients <BACKUP_AGE_RECIPIENTS>: the recipients of age, one per line: the items separated by commas (a YAML
# list is dumped so too), an ssh key without its comment; fails with the invalid item on stderr
backup_recipients() {
  local item
  local count=0
  local pq=0
  while IFS= read -r -d ',' item; do
    item="$(backup_trim "$item")"
    [[ -n "$item" ]] || continue
    # a native X25519 recipient: age1 and 58 characters of bech32; a post-quantum hybrid one (ML-KEM-768 + X25519,
    # age-keygen of age 1.3+): age1pq1 and 1952 characters of bech32
    if [[ "$item" =~ ^age1[023456789acdefghjklmnpqrstuvwxyz]{58}$ ]]; then
      echo "$item"
    elif [[ "$item" =~ ^age1pq1[023456789acdefghjklmnpqrstuvwxyz]+$ && "${#item}" -eq 1959 ]]; then
      echo "$item"
      pq=$((pq + 1))
    elif [[ "$item" =~ ^(ssh-ed25519|ssh-rsa)[[:space:]]+([A-Za-z0-9+/]+={0,2})([[:space:]].*)?$ ]] &&
      backup_ssh_key "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"; then
      echo "${BASH_REMATCH[1]} ${BASH_REMATCH[2]}"
    else
      echo "'${item}' is not an age recipient: age1... or age1pq1... (age-keygen) or an ssh-ed25519/ssh-rsa public key" >&2
      return 1
    fi
    count=$((count + 1))
  done <<< "${1},"
  if [[ "$count" -eq 0 ]]; then
    echo "no age recipient in '${1}'" >&2
    return 1
  fi
  # age refuses them: the file would be open to a quantum computer through the classic ones
  if [[ "$pq" -gt 0 && "$pq" -lt "$count" ]]; then
    echo "the post-quantum recipients (age1pq1...) cannot be mixed with the classic ones (age1..., ssh)" >&2
    return 1
  fi
}

# backup_volumes: the docker volumes of the secrets of this host, one per line: the adb key of STF (mcloud-key-volume)
# and the pair records of the iOS devices (device-<name>-<udid>-lockdown); fails when docker does not answer
backup_volumes() {
  local volumes
  volumes="$(docker volume ls --format '{{.Name}}' 2>&1)" || {
    echo "docker volume ls: ${volumes}" >&2
    return 1
  }
  grep -E '^(mcloud-key-volume|device-.+-lockdown)$' <<< "$volumes" | sort
  return 0
}

# backup_age <image> <age arguments...>: age of stdin to stdout, the one of the host or, without it, the one of the
# alpine image (its package, installed in a one-shot container)
backup_age() {
  local image="$1"
  shift
  if command -v age > /dev/null 2>&1; then
    age "$@"
  else
    # $@ of the script are the arguments of age
    # shellcheck disable=SC2016
    docker run --rm -i "$image" sh -c 'apk add --no-cache --quiet age < /dev/null > /dev/null || exit 1; exec age "$@"' sh "$@"
  fi
}

# backup_sha256 <file>: the SHA-256 of the file in hex (sha256sum of Linux, shasum of macOS)
backup_sha256() {
  if command -v sha256sum > /dev/null 2>&1; then
    sha256sum < "$1" | cut -d ' ' -f 1
  else
    shasum -a 256 < "$1" | cut -d ' ' -f 1
  fi
}

# backup_archives <host>: the names of the encrypted archives of the host, the newest first (the time of the name); not
# the ones of a host whose name starts with this one
backup_archives() {
  local path
  local name
  for path in "${BACKUP_ENCRYPTED_DIR}/mcloud-agent-${1}-"*.tar.age; do
    name="${path##*/}"
    if [[ "$name" =~ ^mcloud-agent-${1}-[0-9]{8}T[0-9]{6}Z\.tar\.age$ ]]; then
      echo "$name"
    fi
  done | sort -r
}

# backup_prune <host> <keep>: the encrypted archives of the host (and their .sha256) but the newest <keep> removed
backup_prune() {
  local name
  local removed=0
  while IFS= read -r name; do
    [[ -n "$name" ]] || continue
    rm -f "${BACKUP_ENCRYPTED_DIR}/${name}" "${BACKUP_ENCRYPTED_DIR}/${name}.sha256"
    removed=$((removed + 1))
  done <<< "$(backup_archives "$1" | tail -n "+$(($2 + 1))")"
  if [[ "$removed" -gt 0 ]]; then
    ui_info "Removed ${removed} older encrypted archives: the newest $2 are kept (BACKUP_KEEP)"
  fi
}

# backup_encrypted: the encrypted archive of the secrets of this host for BACKUP_AGE_RECIPIENTS of the settings
# (README.md#encrypted-backup), nothing without them: the files of the settings (with the keys of the host), the
# supervision identity of MDM_SUPERVISION_P12 and the volumes of backup_volumes as volumes/<volume>.tar. The tar goes
# to age through a pipe, never to disk in plain text: the archive is written to a hidden file of the folder and renamed
# when it is complete; fails when a setting is invalid or the archive is not made
backup_encrypted() {
  # without the setting the backup is the one of before: no python, no docker
  grep -q '^BACKUP_AGE_RECIPIENTS:' "$SETTINGS_FILE" 2> /dev/null || return 0
  if ! BACKUP_PYTHON="$(yaml_python)"; then
    ui_fail "Encrypted backup: no python3 with PyYAML to read '${SETTINGS_FILE}'" "install ansible (README.md#software-prerequisites), its python has PyYAML"
    return 1
  fi
  if ! BACKUP_SETTINGS="$("$BACKUP_PYTHON" patch/settings.py dump roles/common/defaults/main.yml versions.yml "$SETTINGS_FILE" 2>&1)"; then
    ui_fail "Encrypted backup: ${BACKUP_SETTINGS}" "fix the YAML of ${SETTINGS_FILE}"
    return 1
  fi
  local value
  value="$(backup_setting BACKUP_AGE_RECIPIENTS)"
  [[ -n "$value" ]] || return 0

  ui_section "Encrypted backup" "" "The secrets of this host for the age recipients of BACKUP_AGE_RECIPIENTS"
  local recipients=()
  local recipient
  local error
  if ! error="$(backup_recipients "$value" 2>&1 > /dev/null)"; then
    ui_fail "BACKUP_AGE_RECIPIENTS: ${error}, the encrypted archive is not made" "the age recipients separated by commas in ${SETTINGS_FILE} (README.md#encrypted-backup)"
    return 1
  fi
  while IFS= read -r recipient; do
    recipients+=(-r "$recipient")
  done <<< "$(backup_recipients "$value")"
  local keep
  keep="$(backup_setting BACKUP_KEEP)"
  if [[ ! "$keep" =~ ^[1-9][0-9]{0,8}$ ]]; then
    ui_fail "BACKUP_KEEP is not a positive integer: '${keep}', the encrypted archive is not made" "BACKUP_KEEP: 7 in ${SETTINGS_FILE} (README.md#encrypted-backup)"
    return 1
  fi

  local files=()
  local file
  for file in $(backup_files); do
    [[ -f "$file" ]] && files+=("$file")
  done
  file="$(backup_setting MDM_SUPERVISION_P12)"
  if [[ -n "$file" && -f "$file" && -r "$file" ]]; then
    files+=("$file")
  elif [[ -n "$file" ]]; then
    ui_warn "MDM_SUPERVISION_P12 '${file}' is not readable: the supervision identity is not in the archive"
  fi
  local volumes
  if ! volumes="$(backup_volumes 2>&1)"; then
    ui_fail "The docker volumes are not listed, the encrypted archive is not made: ${volumes}" "start docker (Docker Desktop on macOS)"
    return 1
  fi
  local volume_args=()
  local volume
  while IFS= read -r volume; do
    [[ -n "$volume" ]] && volume_args+=(--volume "$volume")
  done <<< "$volumes"

  local host
  host="$(hostname -s 2> /dev/null)"
  # a part of a file name and of a pattern
  host="${host//[^A-Za-z0-9-]/-}"
  host="${host:-host}"
  local name
  name="mcloud-agent-${host}-$(date -u +%Y%m%dT%H%M%SZ).tar.age"
  local archive="${BACKUP_ENCRYPTED_DIR}/${name}"
  # hidden until they are complete: not taken by a copy of the folder or by backup_prune
  local partial="${BACKUP_ENCRYPTED_DIR}/.${name}.partial"
  local sum_partial="${BACKUP_ENCRYPTED_DIR}/.${name}.sha256.partial"
  # the folder and the archives are private: umask for the new ones, chmod for an earlier folder
  if ! (umask 077 && mkdir -p "$BACKUP_ENCRYPTED_DIR") || ! chmod 700 "$BACKUP_ENCRYPTED_DIR"; then
    ui_fail "mkdir for '${BACKUP_ENCRYPTED_DIR}' failed"
    return 1
  fi
  # noclobber: an O_EXCL create, another backup of the same second does not share the file
  if [[ -e "$archive" ]] || ! (umask 077 && set -C && : > "$partial") 2> /dev/null; then
    ui_fail "'${archive}' is being written or exists already: another backup of the same second" "./zebrunner.sh backup again"
    return 1
  fi
  # an interrupted backup leaves no partial file
  # shellcheck disable=SC2064
  trap "rm -f '${partial}' '${sum_partial}'" EXIT

  local image
  image="$(backup_setting ALPINE_IMAGE):$(backup_setting ALPINE_VERSION)"
  if command -v age > /dev/null 2>&1; then
    ui_info "age of this host: $(command -v age)"
  else
    ui_info "age of the image ${image} (this host has none)"
  fi
  ui_info "Files: ${files[*]:-none}"
  ui_info "Volumes: $(paste -s -d ' ' - <<< "${volumes:-none}")"
  local statuses
  "$BACKUP_PYTHON" patch/backup_tar.py --image "$image" "${volume_args[@]+"${volume_args[@]}"}" "${files[@]+"${files[@]}"}" |
    backup_age "$image" "${recipients[@]}" >> "$partial"
  statuses="${PIPESTATUS[*]}"
  if [[ "$statuses" != "0 0" || ! -s "$partial" ]]; then
    rm -f "$partial"
    trap - EXIT
    ui_fail "The encrypted archive is not made (exit statuses of tar and age: ${statuses}), see the errors above"
    return 1
  fi
  local sum
  # the line of sha256sum: `sha256sum -c <name>.sha256` checks the archive in its folder
  if ! sum="$(backup_sha256 "$partial")" || [[ ! "$sum" =~ ^[0-9a-f]{64}$ ]] ||
    ! (umask 077 && printf '%s  %s\n' "$sum" "$name" > "$sum_partial") || ! chmod 600 "$partial" "$sum_partial" ||
    ! mv -f "$partial" "$archive" || ! mv -f "$sum_partial" "${archive}.sha256"; then
    rm -f "$partial" "$sum_partial"
    trap - EXIT
    ui_fail "The encrypted archive '${archive}' is not completed"
    return 1
  fi
  trap - EXIT
  ui_ok "Encrypted archive: ${archive} ($(wc -c < "$archive" | tr -d ' ') bytes), its sha256: ${archive}.sha256"
  backup_prune "$host" "$keep"
}

# restore: the settings of config/ from a folder of backup/, asks which one
restore() {
  ui_section "Restore" "" "Restore MCloud Agent in '${ZEBRUNNER_MCLOUD_AGENT_DIR}'"

  ui_warn "Before restoring do the following:" "zebrunner-farm down"

  confirm "" "Current data might be lost. Do you want to do a restore now?" "n" || exit 0

  echo ""
  ui_info "Backups found in 'backup' directory:"
  for bup in backup/bak_*; do
    if [[ -d "$bup" ]]; then
      ui_muted "  $(basename "$bup")"
    fi
  done

  echo ""
  while true; do
    read -r -p "$(ui_prompt "Please enter the backup directory name you want to restore:")" backup_dir_name || exit 1
    if [[ -n "$backup_dir_name" && -d "backup/${backup_dir_name}" ]]; then
      backup_dir_name="backup/${backup_dir_name}"
      break
    else
      ui_warn "Directory '${backup_dir_name}' does not exist. Please try again."
    fi
  done

  # a backup of an earlier version: the settings in vars/main.yml, the code of that version beside them
  if [[ ! -d "${backup_dir_name}/config" ]]; then
    echo_warning "'${backup_dir_name}' is a backup of an earlier version: ./zebrunner.sh migrate ${backup_dir_name}/vars/main.yml ${backup_dir_name}/defaults/main.yml moves its settings to '${SETTINGS_FILE}' and its devices: to '${DEVICES_FILE}' (README.md#settings)."
    exit 1
  fi

  echo ""
  mkdir -p config
  local file
  for file in $(backup_files); do
    if cp -p "${backup_dir_name}/${file}" "$file" 2> /dev/null; then
      ui_ok "Restoring from '${backup_dir_name}': '${file}'"
    else
      ui_fail "cp for '${backup_dir_name}/${file}' failed"
    fi
  done

  echo_warning "After recovery, you need to reapply the settings: ./zebrunner.sh ansible, then zebrunner-farm start"

  echo ""
  ui_rule
}
