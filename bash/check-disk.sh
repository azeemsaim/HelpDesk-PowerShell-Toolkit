#!/usr/bin/env bash
# Exit 0 below threshold, 1 at or above threshold, 2 invalid input or failed inspection.
set -u
export LC_ALL=C

usage() {
    printf 'Usage: bash bash/check-disk.sh [threshold-percent 1-100] [absolute-path]\n'
}

if [[ $# -eq 1 && $1 == --help ]]; then
    usage
    exit 0
fi
threshold=${1-85}
filesystem_path=${2-/}
volume_label='Selected filesystem'
if [[ $(uname -s) == Darwin && -d /System/Volumes/Data ]]; then
    if [[ $# -lt 2 ]]; then filesystem_path=/System/Volumes/Data; fi
    case "$filesystem_path" in
        /) volume_label='macOS System volume (use /System/Volumes/Data or the affected path for user storage)' ;;
        /System/Volumes/Data|/System/Volumes/Data/) volume_label='macOS Data volume' ;;
    esac
fi
if [[ $# -gt 2 || ! $threshold =~ ^([1-9][0-9]?|100)$ || $filesystem_path != /* ]]; then
    usage >&2
    exit 2
fi

if ! report=$(df -Pk "$filesystem_path" 2>/dev/null); then
    printf 'ERROR: Could not read filesystem usage. Check that the path exists and is accessible.\n' >&2
    exit 2
fi

# POSIX df -P emits a header and one record for this path. Find the capacity
# after the three size fields so spaces in filesystem names do not shift it.
if ! usage=$(printf '%s\n' "$report" | awk '
    NR == 2 && match($0, /[[:space:]][0-9]+[[:space:]]+[0-9]+[[:space:]]+-?[0-9]+[[:space:]]+[0-9]+%[[:space:]]/) {
        columns = substr($0, RSTART, RLENGTH)
        sub(/^[[:space:]]+/, "", columns)
        split(columns, values, /[[:space:]]+/)
        available = values[3]
        capacity = values[4]
        sub(/%$/, "", capacity)
    }
    END { if (NR != 2 || capacity == "") exit 1; print capacity, available }
'); then
    printf 'ERROR: Could not interpret filesystem usage. Inspect df -Pk output locally.\n' >&2
    exit 2
fi
read -r used available <<< "$usage"
if [[ ! $used =~ ^[0-9]{1,6}$ ]]; then
    printf 'ERROR: Filesystem usage is outside the supported output format.\n' >&2
    exit 2
fi
printf '%s. Available: %s KiB.\n' "$volume_label" "$available"
if (( 10#$used >= threshold )); then
    printf 'WARNING: Filesystem usage %s%% meets or exceeds threshold %s%%.\n' "$used" "$threshold"
    exit 1
fi
printf 'OK: Filesystem usage %s%% is below threshold %s%%.\n' "$used" "$threshold"
