#!/usr/bin/env bash
# Exit 0 present, 1 missing/not visible or stopped/defunct, 2 invalid input or failed inspection.
set -u
export LC_ALL=C

usage() {
    printf 'Usage: bash bash/check-process.sh PID\n'
}

if [[ $# -eq 1 && $1 == --help ]]; then
    usage
    exit 0
fi
if [[ $# -ne 1 || ! ${1:-} =~ ^[1-9][0-9]{0,8}$ ]]; then
    usage >&2
    exit 2
fi

pid=$1
if ! ps -p "$$" -o stat= >/dev/null 2>&1; then
    printf 'ERROR: Local process inspection is unavailable.\n' >&2
    exit 2
fi
if state=$(ps -p "$pid" -o stat= 2>&1); then
    status=0
else
    status=$?
fi
if [[ $status -ne 0 ]]; then
    if [[ $status -eq 1 && -z $state ]]; then
        printf 'NOT FOUND OR NOT VISIBLE: PID %s.\n' "$pid"
        exit 1
    fi
    printf 'ERROR: Could not read local process state.\n' >&2
    exit 2
fi

# Accept only a single short state token. Do not echo provider diagnostics.
state_pattern='^[[:blank:]]*([DEIPRSTtUWXZx][+<>0-9A-Za-z-]{0,7})[[:blank:]]*$'
if [[ ! $state =~ $state_pattern ]]; then
    printf 'ERROR: Could not interpret local process state.\n' >&2
    exit 2
fi
state=${BASH_REMATCH[1]}
case "$state" in
    [Tt]*) printf 'WARNING: PID %s is stopped.\n' "$pid"; exit 1 ;;
    [DU]*) printf 'NOTICE: PID %s is in an uninterruptible wait. Check I/O and application health.\n' "$pid" ;;
    [ZXx]*) printf 'WARNING: PID %s is defunct.\n' "$pid"; exit 1 ;;
    *) printf 'PRESENT: PID %s (state %s). Check application health separately.\n' "$pid" "$state" ;;
esac
