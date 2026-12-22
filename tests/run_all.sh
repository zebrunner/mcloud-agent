#!/bin/bash
# Runs all *_test.sh scripts; tests for another OS or without their tools skip themselves.
# TEST_JOBS scripts run at once, the number of CPUs by default: the output of a script is kept until it ends, then printed
# whole in the order of the names (the bigger scripts, usually the longer ones, start first); TEST_JOBS=1 runs them one
# after another with their output as it comes. The scripts of `serial` change the state of the whole machine: they run
# alone, one after another, after the others.
cd "$(dirname "$0")" || exit 1

# the scripts that must not share the machine, each with its reason
serial=(
  # creates a macOS user, turns pf on, loads a launch daemon, listens on fixed ports and boots a simulator (short sleeps)
  simulator_user_test.sh
)

# is_serial <script>: whether the script runs alone
is_serial() {
  local test
  for test in "${serial[@]}"; do
    [[ "$test" == "$1" ]] && return 0
  done
  return 1
}

# cpus: the number of CPUs this process may use
cpus() {
  nproc 2> /dev/null || getconf _NPROCESSORS_ONLN 2> /dev/null || echo 1
}

# descendants <pid>: the processes a process started, their children too
descendants() {
  local child
  for child in $(pgrep -P "$1" 2> /dev/null); do
    echo "$child"
    descendants "$child"
  done
}

# stop_running: stops the scripts still running with the processes they started, their own cleanup runs
stop_running() {
  local i
  local stopped=()
  for i in "${order[@]:0:next}"; do
    if [[ -z "${statuses[i]}" ]]; then
      # the pids are words (bash 3.2 has no mapfile)
      # shellcheck disable=SC2207
      stopped+=("${pids[i]}" $(descendants "${pids[i]}"))
    fi
  done
  [[ "${#stopped[@]}" -eq 0 ]] || kill "${stopped[@]}" 2> /dev/null
  wait
}

jobs="${TEST_JOBS:-$(cpus)}"
if [[ ! "$jobs" =~ ^[1-9][0-9]*$ ]]; then
  echo "TEST_JOBS is the number of the test scripts run at once (1 or more), not '${jobs}'"
  exit 2
fi
tests=(*_test.sh)
failed=""

if [[ "$jobs" -eq 1 ]]; then
  for test in "${tests[@]}"; do
    echo "===== ${test}"
    /bin/bash "$test" || failed="${failed} ${test}"
  done
else
  out="$(mktemp -d)" || exit 1
  # the scripts in the background ignore Ctrl-C (no job control): the runner stops them
  trap 'stop_running; rm -rf "$out"' EXIT
  trap 'exit 130' INT TERM
  # the indexes of the tests in the order of their starts, the biggest scripts first (ls -S), the serial ones last; the
  # names have no spaces
  order=()
  serial_order=()
  # shellcheck disable=SC2045
  for test in $(ls -S "${tests[@]}"); do
    for i in "${!tests[@]}"; do
      [[ "${tests[i]}" == "$test" ]] || continue
      if is_serial "$test"; then
        serial_order+=("$i")
      else
        order+=("$i")
      fi
    done
  done
  order+=("${serial_order[@]}")
  pids=()
  starts=()
  seconds=()
  statuses=()
  next=0
  printed=0
  while [[ "$printed" -lt "${#tests[@]}" ]]; do
    running=0
    for i in "${order[@]:0:next}"; do
      [[ -z "${statuses[i]}" ]] || continue
      if kill -0 "${pids[i]}" 2> /dev/null; then
        running=$((running + 1))
      else
        wait "${pids[i]}"
        statuses[i]=$?
        seconds[i]=$((SECONDS - starts[i]))
      fi
    done
    while [[ "$running" -lt "$jobs" && "$next" -lt "${#tests[@]}" ]]; do
      i="${order[next]}"
      # a serial script starts when the others ended, nothing starts beside it
      ! is_serial "${tests[i]}" || [[ "$running" -eq 0 ]] || break
      /bin/bash "${tests[i]}" > "${out}/${tests[i]}.log" 2>&1 &
      pids[i]=$!
      starts[i]="$SECONDS"
      next=$((next + 1))
      running=$((running + 1))
      ! is_serial "${tests[i]}" || break
    done
    while [[ "$printed" -lt "${#tests[@]}" && -n "${statuses[printed]}" ]]; do
      echo "===== ${tests[printed]} (${seconds[printed]} s)"
      cat "${out}/${tests[printed]}.log"
      [[ "${statuses[printed]}" -eq 0 ]] || failed="${failed} ${tests[printed]}"
      printed=$((printed + 1))
    done
    if [[ "$printed" -lt "${#tests[@]}" ]]; then
      sleep 0.2
    fi
  done
fi

echo "====="
if [[ -n "$failed" ]]; then
  echo "FAILED:${failed}"
  exit 1
fi
echo "all tests passed"
