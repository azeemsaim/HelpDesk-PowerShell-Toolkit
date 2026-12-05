#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/../.." && pwd)
fixtures=$(mktemp -d)
trap 'rm -rf -- "$fixtures"' EXIT
count=0

check() {
    local expected=$1 message=$2 label=$3 actual=0 output
    shift 3
    output=$("$@" 2>&1) || actual=$?
    if [[ ! $actual =~ ^($expected)$ || $output != *"$message"* ]]; then
        printf 'FAIL: %s (expected exit %s and %s, received exit %s and %s)\n' \
            "$label" "$expected" "$message" "$actual" "$output" >&2
        exit 1
    fi
    printf 'PASS: %s\n' "$label"
    count=$((count + 1))
}

mkdir "$fixtures/path with spaces"
check '0|1' 'Filesystem usage' 'native df handles a path with spaces' \
    bash "$root/bash/check-disk.sh" 1 "$fixtures/path with spaces"
check 2 'Check that the path exists' 'native df reports a missing path' \
    bash "$root/bash/check-disk.sh" 85 "$fixtures/missing"
check 0 'PRESENT:' 'native ps inspects a real local process' \
    bash "$root/bash/check-process.sh" "$$"

cat > "$fixtures/df" <<'MOCK'
#!/usr/bin/env bash
if [[ ${FAKE_VOLUME-} == Darwin ]]; then
    case "$2" in
        /) printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/system 100 10 5 67%% /\n'; exit 0 ;;
        /System/Volumes/Data) printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/data 100 95 5 95%% /System/Volumes/Data\n'; exit 0 ;;
    esac
fi
case "${FAKE_DF-}" in
    fail) exit 1 ;;
    no-row) printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\n'; exit 0 ;;
    wrong-columns) printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/example 100 80 20 80 /\n'; exit 0 ;;
esac
printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\n'
printf '/dev/example volume 100 80 20 %s /mounted lab volume\n' "${FAKE_DF-80%}"
MOCK
cat > "$fixtures/ps" <<'MOCK'
#!/usr/bin/env bash
case "${FAKE_PS-}" in
    unavailable) exit 1 ;;
esac
if [[ $2 != 4321 ]]; then printf 'R\n'; exit 0; fi
case "${FAKE_PS-}" in
    missing) exit 1 ;;
    denied) printf 'synthetic provider error\n' >&2; exit 1 ;;
    broken) exit 3 ;;
    malformed) printf 'invalid;state\n' ;;
    extra-line) printf 'R\nWarning\n' ;;
    empty) exit 0 ;;
    *) printf '%s\n' "${FAKE_PS-S+}" ;;
esac
MOCK
chmod +x "$fixtures/df" "$fixtures/ps"
export PATH="$fixtures:$PATH"

disk="$root/bash/check-disk.sh"
process="$root/bash/check-process.sh"
check 0 '80% is below threshold 85%' 'disk below threshold with spaced filesystem names' bash "$disk" 85 /
check 1 '80% meets or exceeds threshold 80%' 'disk threshold is inclusive' bash "$disk" 80 /
FAKE_DF=100% check 1 '100% meets or exceeds' 'disk accepts a 100 percent threshold' bash "$disk" 100 /
FAKE_DF=105% check 1 '105% meets or exceeds' 'disk supports over-capacity reports' bash "$disk" 100 /
FAKE_DF=malformed check 2 'Could not interpret' 'disk rejects malformed output' bash "$disk" 85 /
FAKE_DF=wrong-columns check 2 'Could not interpret' 'disk requires percentage suffix' bash "$disk" 85 /
FAKE_DF=no-row check 2 'Could not interpret' 'disk rejects missing data row' bash "$disk" 85 /
FAKE_DF=fail check 2 'Could not read' 'disk reports provider failure' bash "$disk" 85 /
check 2 'Usage:' 'disk rejects padded thresholds' bash "$disk" 08 /
check 2 'Usage:' 'disk rejects thresholds over 100' bash "$disk" 101 /
check 2 'Usage:' 'disk rejects empty threshold' bash "$disk" '' /
check 2 'Usage:' 'disk rejects relative paths' bash "$disk" 85 relative
check 0 'Usage:' 'disk displays help' bash "$disk" --help
if [[ $(uname -s) == Darwin && -d /System/Volumes/Data ]]; then
    FAKE_VOLUME=Darwin check 1 'macOS Data volume. Available: 5 KiB.' 'APFS defaults to writable Data despite lower System usage' bash "$disk" 85
    FAKE_VOLUME=Darwin check 0 'macOS System volume (use /System/Volumes/Data' 'APFS labels an explicit System volume separately' bash "$disk" 85 /
    FAKE_VOLUME=Darwin check 1 '95% meets or exceeds' 'APFS explicit Data path reports its own capacity' bash "$disk" 85 /System/Volumes/Data
else
    check 0 'Selected filesystem. Available: 20 KiB.' 'non-APFS default inspects root' bash "$disk" 85
fi
check 0 'PRESENT: PID 4321 (state S+)' 'process reports a known visible state' bash "$process" 4321
FAKE_PS=missing check 1 'NOT FOUND OR NOT VISIBLE' 'process distinguishes a missing or hidden PID' bash "$process" 4321
FAKE_PS=T check 1 'is stopped' 'process reports a stopped PID' bash "$process" 4321
FAKE_PS=t check 1 'is stopped' 'process recognises a traced stop' bash "$process" 4321
FAKE_PS=D check 0 'uninterruptible wait' 'process makes a visible I/O wait actionable' bash "$process" 4321
FAKE_PS=Z+ check 1 'is defunct' 'process reports a zombie' bash "$process" 4321
FAKE_PS=denied check 2 'Could not read local process state' 'process handles a provider error without leaking its text' bash "$process" 4321
FAKE_PS=broken check 2 'Could not read local process state' 'process handles an unexpected exit status' bash "$process" 4321
FAKE_PS=malformed check 2 'Could not interpret' 'process rejects malformed state' bash "$process" 4321
FAKE_PS=extra-line check 2 'Could not interpret' 'process rejects a state mixed with diagnostic text' bash "$process" 4321
FAKE_PS=empty check 2 'Could not interpret' 'process rejects an empty successful response' bash "$process" 4321
FAKE_PS=unavailable check 2 'inspection is unavailable' 'process checks whether ps works' bash "$process" 4321
check 2 'Usage:' 'process rejects signal-like input' bash "$process" -1
check 2 'Usage:' 'process rejects zero' bash "$process" 0
check 2 'Usage:' 'process rejects non-numeric IDs' bash "$process" abc
check 0 'Usage:' 'process displays help' bash "$process" --help

printf '%s checks passed\n' "$count"
