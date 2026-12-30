#!/bin/bash
set -x -e

JOBS=1
while getopts ":j:" opt; do
    case "$opt" in
        j) JOBS="$OPTARG" ;;
        *) echo "Usage: $0 [-j N]" >&2; exit 2 ;;
    esac
done
shift $((OPTIND - 1))
if [[ "${1:-}" == "async" ]]; then
    JOBS=4
fi
[[ "$JOBS" =~ ^[1-9][0-9]*$ ]] || { echo "Error: -j must be a positive integer (got '$JOBS')" >&2; exit 2; }

cleanup() {
    local pids
    pids=$(jobs -rp)
    if [[ -n "$pids" ]]; then
        # shellcheck disable=SC2086
        kill $pids 2>/dev/null || true
    fi
}
trap cleanup EXIT

build_models() {
    flutter pub run build_runner build || {
        flutter pub run build_runner clean
        flutter pub run build_runner build
    }
}

pub_get() {
    flutter pub get --offline || flutter pub get
}

wait_slot() {
    { set +x; } 2>/dev/null
    while (( $(jobs -rp | wc -l) >= JOBS )); do
        sleep 0.2
    done
    set -x
}

run_wave() {
    local pids=() cwcoin pid ec
    for cwcoin in "$@"; do
        if (( JOBS == 1 )); then
            (cd "$cwcoin" && build_models)
        else
            wait_slot
            (cd "$cwcoin" && build_models) &
            pids+=($!)
        fi
    done
    for pid in "${pids[@]}"; do
        wait "$pid" || { ec=$?; echo "Error: Failed to generate models: $ec" >&2; exit "$ec"; }
    done
}

# Seed missing subpackage pubspec.lock from root so pub reuses locked git SHAs
# instead of re-fetching ~195 git repos per subpackage; keep pub get serial so
# concurrent runs never race on PUB_CACHE git locks.
for cwcoin in cw_{mweb,core,evm,monero,bitcoin,nano,bitcoin_cash,solana,tron,wownero,zano,decred,dogecoin,zcash}; do
    if [[ ! -f "$cwcoin/pubspec.lock" && -f pubspec.lock ]]; then
        cp pubspec.lock "$cwcoin/pubspec.lock"
    fi
    (cd "$cwcoin" && pub_get)
done

# Run build_runner in topological waves (cw_core first; cw_bitcoin_cash & cw_dogecoin depend on cw_bitcoin).
run_wave cw_core
run_wave cw_{evm,monero,bitcoin,nano,solana,tron,wownero,zano,decred,zcash}
run_wave cw_{bitcoin_cash,dogecoin}

pub_get
build_models
pub_get
