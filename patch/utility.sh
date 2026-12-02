#!/bin/bash
# The helpers of the host scripts; the messages need the functions of patch/ui.sh

# patch/ui.sh for every script that sources this file, also a zebrunner-farm deployed before patch/ui.sh with the
# folder updated since (git pull without the deploy)
if ! declare -F ui_init > /dev/null; then
  # shellcheck source=patch/ui.sh
  source "$(dirname "${BASH_SOURCE[0]}")/ui.sh"
fi

# the colors of failed, warn and succeed
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m'

# random_string [length]: a random string of letters and digits, 48 characters by default
random_string() {
  local length=48
  if [[ -n "$1" && $1 =~ ^[0-9]+$ ]]; then
    length="$1"
  fi
  local result=""
  # Finite chunks of /dev/urandom: with SIGPIPE ignored (e.g. under CI runners) `tr < /dev/urandom | head`
  # never ends. LC_ALL as it overrides a UTF-8 LC_ALL, which makes tr fail on random bytes.
  while [[ ${#result} -lt $length ]]; do
    result+="$(head -c 1024 /dev/urandom | LC_ALL=C tr -dc 'a-zA-Z0-9')"
  done
  echo "${result:0:$length}"
}

# echo_warning <message>: the message as a warning callout for the person at the terminal
echo_warning() {
  ui_callout warn "$1"
}

# echo_telegram: where to get help, after an empty line
echo_telegram() {
  echo ""
  ui_muted "For more help join telegram channel: https://t.me/zebrunner"
}

# confirm_prompt <question> <default y|n>: the prompt of confirm: the question without the indent of the earlier
# callers and the hint of the default ([Y/n] or [y/N])
confirm_prompt() {
  local question="$1"
  local hint="[y/N]"
  if [[ "$2" == "y" ]]; then
    hint="[Y/n]"
  fi
  question="${question#"${question%%[![:space:]]*}"}"
  ui_prompt "$question" "$hint"
}

# confirm <message> <question> <default y|n>: asks the question until the answer is y or n, Enter is the default; 0 for
# yes
confirm() {
  local message="$1"
  local question="$2"
  local default="$3"
  local response

  while true; do
    if [[ -n $message ]]; then
      ui_info "$message"
    fi

    read -r -p "$(confirm_prompt "$question" "$default")" response
    if [[ -z "$response" ]]; then
      if [[ "$default" == "y" ]]; then
        return 0
      fi
      if [[ "$default" == "n" ]]; then
        return 1
      fi
    fi

    if [[ "$response" == "y" || "$response" == "Y" ]]; then
      return 0
    fi

    if [[ "$response" == "n" || "$response" == "N" ]]; then
      return 1
    fi

    ui_warn "Please answer y (yes) or n (no)."
  done
}

# failed <message>: the message in red; the output of zebrunner-farm, the other scripts print with patch/ui.sh
failed() {
  echo -e "${RED}${1}${NC}"
}

# warn <message>: the message in yellow, see failed
warn() {
  echo -e "${YELLOW}${1}${NC}"
}

# succeed <message>: the message in green, see failed
succeed() {
  echo -e "${GREEN}${1}${NC}"
}

# ask_for_sudo: sudo that needs no password now (a NOPASSWD rule, a cached authentication) is enough, otherwise it asks
# for the password now (sudo -v); fails without sudo. Not sudo -v alone: it asks for a password under a NOPASSWD rule
# when another rule of the user has one (verifypw=all of sudo, e.g. the group sudo; sudo-rs always), without a terminal
# it fails then
ask_for_sudo() {
  if sudo -n true 2> /dev/null; then
    return 0
  fi
  ui_info "You need to have sudo permissions"

  # Show sudo prompt to be transparent and extend sudo timeout if the user has sudo permissions
  ui_muted "sudo -v    # Extends the sudo timeout for default period"
  if ! sudo -v; then
    ui_fail "Can't proceed without sudo"
    return 1
  fi
}

# yaml_python: a python with PyYAML for patch/settings.py and patch/enroll.py: $ZEBRUNNER_PYTHON, python3 or the python
# of ansible (ansible-core depends on PyYAML; `ansible-playbook --version` shows its path); fails when there is none
yaml_python() {
  local python
  for python in "${ZEBRUNNER_PYTHON:-}" python3; do
    if [[ -n "$python" ]] && "$python" -c 'import yaml' > /dev/null 2>&1; then
      echo "$python"
      return 0
    fi
  done
  python="$(ansible-playbook --version 2> /dev/null | sed -nE 's/^ *python version = .*[[(](\/[^])]*)[])]$/\1/p' | head -n 1)"
  if [[ -n "$python" ]] && "$python" -c 'import yaml' > /dev/null 2>&1; then
    echo "$python"
    return 0
  fi
  return 1
}

# mcloud_tls <MCLOUD_URL> <MCLOUD_TLS_PIN> <MCLOUD_TLS_PUBLIC> <PUBLIC_IP> <PUBLIC_IP_PORT>: how curl verifies MCloud
# (README.md#tls-of-mcloud), MCLOUD_TLS_BASE the URL to call and MCLOUD_TLS_ARGS the arguments of curl. The deploy found a
# certificate of a public CA valid for PUBLIC_IP (MCLOUD_TLS_PUBLIC): the CAs of the system and the name PUBLIC_IP, on
# the address of MCLOUD_URL (the one of the join string), so a renewal with a new key keeps working without a new join
# string. Otherwise the pinned key only: -k as the chain of a self-signed certificate has no CA, curl refuses any other
# key. Never without a verification.
# the results are for the caller
# shellcheck disable=SC2034
mcloud_tls() {
  local url="${1%/}"
  local pin="$2"
  local public="$3"
  local name="$4"
  local port="${5:-443}"
  MCLOUD_TLS_BASE="$url"
  MCLOUD_TLS_ARGS=(-k --pinnedpubkey "sha256//${pin}")
  [[ "$public" == "true" && -n "$name" ]] || return 0
  # host:port of MCLOUD_URL, [IPv6]:port too
  local address="${url#https://}"
  address="${address%%/*}"
  local address_host="$address"
  local address_port=443
  if [[ "$address" =~ ^(.*):([0-9]+)$ ]]; then
    address_host="${BASH_REMATCH[1]}"
    address_port="${BASH_REMATCH[2]}"
  fi
  MCLOUD_TLS_BASE="https://${name}:${port}"
  MCLOUD_TLS_ARGS=(--connect-to "${name}:${port}:${address_host}:${address_port}")
}
