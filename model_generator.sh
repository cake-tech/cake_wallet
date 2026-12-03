#!/bin/bash
set -euo pipefail

# Batched parallel code generation on a single shared PUB_CACHE.
#
# Why seeded lockfiles + serial pub get + topological build_runner waves:
#   - Every cw_* package symlinks ../pubspec_overrides.yaml (360+ pinned git commits)
#     but has no checked-in pubspec.lock. Without a lockfile, `flutter pub get` (even
#     with --offline) runs `git fetch` across ~195 git repos in PUB_CACHE 14 times
#     (~12 min wasted, and concurrent `pub get` races on .pub-cache/git/cache locks).
#   - Seeding missing cw_*/pubspec.lock from root's pubspec.lock before serial
#     `flutter pub get` lets pub reuse the already-locked git SHAs (~5-8s/pkg instead
#     of ~55s/pkg), never writes concurrently to PUB_CACHE, and uses zero extra disk.
#   - `dart run build_runner build` then runs concurrently within dependency-free
#     topological waves (verified against cw_*/pubspec.yaml and Dart imports):
#       Wave 0 (pub get only, no build_runner): cw_mweb
#       Wave 1 (no cw_* deps):                  cw_core
#       Wave 2 (deps <= {cw_core, cw_mweb}):    cw_bitcoin cw_evm cw_monero cw_nano
#                                               cw_solana cw_tron cw_wownero cw_zano
#                                               cw_decred cw_zcash
#       Wave 3 (deps <= {cw_core, cw_bitcoin}): cw_bitcoin_cash cw_dogecoin
#       Wave 4 (root app, deps on all cw_*):    .
#
# Usage:
#   ./model_generator.sh              # batched parallel, auto-sized to CPU & RAM
#   ./model_generator.sh sync         # force serial execution (MODEL_GEN_JOBS=1)
#   ./model_generator.sh async        # alias for default batched parallel
#   MODEL_GEN_JOBS=4 ./model_generator.sh

WAVE0_PUB_ONLY=(cw_mweb)
WAVE1=(cw_core)
WAVE2=(cw_bitcoin cw_evm cw_monero cw_nano cw_solana cw_tron cw_wownero cw_zano cw_decred cw_zcash)
WAVE3=(cw_bitcoin_cash cw_dogecoin)

ALL_SUBPACKAGES=(
  "${WAVE0_PUB_ONLY[@]}"
  "${WAVE1[@]}"
  "${WAVE2[@]}"
  "${WAVE3[@]}"
)

detect_cpus() {
  local n=""
  if command -v nproc >/dev/null 2>&1; then
    n=$(nproc 2>/dev/null || true)
  elif command -v sysctl >/dev/null 2>&1; then
    n=$(sysctl -n hw.ncpu 2>/dev/null || true)
  elif command -v getconf >/dev/null 2>&1; then
    n=$(getconf _NPROCESSORS_ONLN 2>/dev/null || true)
  fi
  case "$n" in
    ''|*[!0-9]*) echo 2 ;;
    0) echo 2 ;;
    *) echo "$n" ;;
  esac
}

detect_mem_gib() {
  local host_gib="" cg_bytes="" cg_gib=""
  if [ -r /proc/meminfo ]; then
    local kb
    kb=$(awk '/^MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || true)
    if [ -n "$kb" ]; then
      host_gib=$(( kb / 1048576 ))
    fi
    # Respect Docker/Kubernetes cgroup memory limits when present.
    if [ -r /sys/fs/cgroup/memory.max ]; then
      cg_bytes=$(cat /sys/fs/cgroup/memory.max 2>/dev/null || true)
    elif [ -r /sys/fs/cgroup/memory/memory.limit_in_bytes ]; then
      cg_bytes=$(cat /sys/fs/cgroup/memory/memory.limit_in_bytes 2>/dev/null || true)
    fi
    case "$cg_bytes" in
      ''|*[!0-9]*) ;;
      *)
        # Ignore sentinel "unlimited" values (> 1 PiB).
        if [ "$cg_bytes" -gt 0 ] && [ "$cg_bytes" -lt 1125899906842624 ]; then
          cg_gib=$(( cg_bytes / 1073741824 ))
          if [ -z "$host_gib" ] || [ "$cg_gib" -lt "$host_gib" ]; then
            host_gib=$cg_gib
          fi
        fi
        ;;
    esac
  elif command -v sysctl >/dev/null 2>&1; then
    local bytes
    bytes=$(sysctl -n hw.memsize 2>/dev/null || true)
    case "$bytes" in
      ''|*[!0-9]*) ;;
      *) host_gib=$(( bytes / 1073741824 )) ;;
    esac
  fi
  case "$host_gib" in
    ''|*[!0-9]*|0) echo 8 ;;
    *) echo "$host_gib" ;;
  esac
}

compute_default_jobs() {
  local cpus mem_gib cpu_jobs mem_jobs jobs
  cpus=$(detect_cpus)
  mem_gib=$(detect_mem_gib)
  cpu_jobs=$(( cpus / 2 ))
  [ "$cpu_jobs" -lt 1 ] && cpu_jobs=1
  # Measured peak RSS is ~760-800 MiB per concurrent build_runner worker; reserve
  # 4 GiB for OS/IDE headroom and budget 3 GiB per worker (gives 4 jobs / ~3.2 GiB
  # on 16 GiB laptops and 8 jobs / ~5.8 GiB on 32-64 GiB machines).
  if [ "$mem_gib" -le 6 ]; then
    mem_jobs=1
  else
    mem_jobs=$(( (mem_gib - 4) / 3 ))
  fi
  [ "$mem_jobs" -lt 1 ] && mem_jobs=1
  jobs=$cpu_jobs
  [ "$mem_jobs" -lt "$jobs" ] && jobs=$mem_jobs
  [ "$jobs" -gt 8 ] && jobs=8
  echo "$jobs"
}

MODE="${1:-auto}"
case "$MODE" in
  sync|serial)
    JOBS=1
    ;;
  async|auto)
    if [ -n "${MODEL_GEN_JOBS:-}" ]; then
      JOBS="$MODEL_GEN_JOBS"
    else
      JOBS=$(compute_default_jobs)
    fi
    ;;
  *)
    echo "Usage: $0 [sync|async]" >&2
    exit 2
    ;;
esac

case "$JOBS" in
  ''|*[!0-9]*|0*)
    echo "Error: MODEL_GEN_JOBS must be a positive integer (got '$JOBS')" >&2
    exit 2
    ;;
esac

LOG_DIR=$(mktemp -d "${TMPDIR:-/tmp}/cake-modelgen.XXXXXX")
ACTIVE_PIDS=()

cleanup() {
  if [ "${#ACTIVE_PIDS[@]}" -gt 0 ]; then
    if command -v pkill >/dev/null 2>&1; then
      local p
      for p in "${ACTIVE_PIDS[@]}"; do
        pkill -P "$p" 2>/dev/null || true
      done
    fi
    kill "${ACTIVE_PIDS[@]}" 2>/dev/null || true
    wait "${ACTIVE_PIDS[@]}" 2>/dev/null || true
  fi
  rm -rf "$LOG_DIR"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# Verify that no package in a parallel wave declares a local cw_* path dependency on
# another package in the same or a later wave (prevents silent races if a future PR
# adds a cross-package dependency).
verify_wave_dag() {
  local seen=" ${WAVE0_PUB_ONLY[*]} "
  local wave_list pkg dep
  for wave_list in "${WAVE1[*]}" "${WAVE2[*]}" "${WAVE3[*]}"; do
    for pkg in $wave_list; do
      [ -f "${pkg}/pubspec.yaml" ] || { echo "Error: missing ${pkg}/pubspec.yaml" >&2; exit 1; }
      for dep in $(grep -oE '\.\./cw_[a-z0-9_]+' "${pkg}/pubspec.yaml" 2>/dev/null | sed 's|^\.\./||' | sort -u); do
        if [ "$dep" != "$pkg" ] && [ -f "${dep}/pubspec.yaml" ] && grep -q 'build_runner' "${dep}/pubspec.yaml" && [[ "$seen" != *" ${dep} "* ]]; then
          echo "Error: ${pkg} depends on ${dep}, which is not in an earlier codegen wave" >&2
          exit 1
        fi
      done
    done
    seen="${seen}${wave_list} "
  done
}

pub_get_offline_first() {
  flutter pub get --offline >/dev/null 2>&1 || flutter pub get
}

run_subpackage_pub_get() {
  local pkgs=("$@")
  local t_pub pkg
  t_pub=$(date +%s)
  for pkg in "${pkgs[@]}"; do
    # Seed missing subpackage pubspec.lock from root's lockfile so pub recognizes
    # the ~360 pinned git overrides already in PUB_CACHE instead of re-running
    # `git fetch` across 195 repos per subpackage; pub rewrites the lockfile to
    # match the subpackage's exact dependency graph.
    if [ ! -f "${pkg}/pubspec.lock" ] && [ -f "pubspec.lock" ]; then
      cp "pubspec.lock" "${pkg}/pubspec.lock"
    fi
    local t0
    t0=$(date +%s)
    ( cd "$pkg" && pub_get_offline_first )
    echo "[model_generator] pub get: ${pkg} ($(( $(date +%s) - t0 ))s)"
  done
  echo "[model_generator] subpackage pub get done ($(( $(date +%s) - t_pub ))s)"
}

build_models() {
  dart run build_runner build || {
    dart run build_runner clean
    dart run build_runner build
  }
}

run_wave() {
  local wave_name=$1
  shift
  local pkgs=("$@")
  local t_wave
  t_wave=$(date +%s)

  if [ "${#pkgs[@]}" -eq 0 ]; then
    return 0
  fi

  # Fast path: single package or JOBS=1 runs inline with direct output.
  if [ "$JOBS" -eq 1 ] || [ "${#pkgs[@]}" -eq 1 ]; then
    local pkg t0
    for pkg in "${pkgs[@]}"; do
      t0=$(date +%s)
      echo "[model_generator] ${wave_name}: ${pkg}"
      ( cd "$pkg" && build_models )
      echo "[model_generator] ok ${pkg} ($(( $(date +%s) - t0 ))s)"
    done
    return 0
  fi

  echo "[model_generator] ${wave_name} (${#pkgs[@]} packages, jobs=${JOBS}): ${pkgs[*]}"

  # Bash 3.2-compatible bounded worker pool (no `wait -n` or associative arrays).
  ACTIVE_PIDS=()
  local active_pkgs=()
  local active_starts=()
  local failed_pkg=""
  local failed_rc=0
  local idx=0
  local total=${#pkgs[@]}

  while { [ -z "$failed_pkg" ] && [ "$idx" -lt "$total" ]; } || [ "${#ACTIVE_PIDS[@]}" -gt 0 ]; do
    # Launch new workers while slots are free and no failure has occurred.
    while [ -z "$failed_pkg" ] && [ "$idx" -lt "$total" ] && [ "${#ACTIVE_PIDS[@]}" -lt "$JOBS" ]; do
      local pkg="${pkgs[$idx]}"
      local log="${LOG_DIR}/${pkg}.log"
      (
        cd "$pkg"
        build_models
      ) >"$log" 2>&1 &
      ACTIVE_PIDS+=($!)
      active_pkgs+=("$pkg")
      active_starts+=("$(date +%s)")
      idx=$((idx + 1))
    done

    # Reap any finished workers.
    local next_pids=()
    local next_pkgs=()
    local next_starts=()
    local i=0
    local reaped=0
    while [ "$i" -lt "${#ACTIVE_PIDS[@]}" ]; do
      local pid="${ACTIVE_PIDS[$i]}"
      local pkg="${active_pkgs[$i]}"
      local start="${active_starts[$i]}"
      if kill -0 "$pid" 2>/dev/null; then
        next_pids+=("$pid")
        next_pkgs+=("$pkg")
        next_starts+=("$start")
      else
        reaped=1
        local rc=0
        wait "$pid" || rc=$?
        local dt=$(( $(date +%s) - start ))
        if [ "$rc" -eq 0 ]; then
          echo "[model_generator] ok   ${pkg} (${dt}s)"
        else
          echo "[model_generator] FAIL ${pkg} (rc=${rc}, ${dt}s) ---" >&2
          cat "${LOG_DIR}/${pkg}.log" >&2
          echo "[model_generator] --- end ${pkg} log ---" >&2
          if [ -z "$failed_pkg" ]; then
            failed_pkg="$pkg"
            failed_rc=$rc
          fi
        fi
      fi
      i=$((i + 1))
    done

    if [ "${#next_pids[@]}" -gt 0 ]; then
      ACTIVE_PIDS=("${next_pids[@]}")
      active_pkgs=("${next_pkgs[@]}")
      active_starts=("${next_starts[@]}")
    else
      ACTIVE_PIDS=()
      active_pkgs=()
      active_starts=()
    fi

    if [ "$reaped" -eq 0 ] && [ "${#ACTIVE_PIDS[@]}" -gt 0 ]; then
      sleep 0.2 2>/dev/null || sleep 1
    fi
  done

  if [ -n "$failed_pkg" ]; then
    echo "Error: Failed to generate models in ${failed_pkg} (exit ${failed_rc})" >&2
    exit "$failed_rc"
  fi
  echo "[model_generator] ${wave_name} done ($(( $(date +%s) - t_wave ))s)"
}

T_TOTAL=$(date +%s)
verify_wave_dag
echo "[model_generator] starting (jobs=${JOBS}, cpus=$(detect_cpus), mem=$(detect_mem_gib)GiB)"

# Phase 1: serial `flutter pub get` across all subpackages on the shared PUB_CACHE
# (seeding missing subpackage pubspec.lock from root to skip redundant git fetches).
run_subpackage_pub_get "${ALL_SUBPACKAGES[@]}"

# Phase 2: topological codegen waves.
run_wave "wave1" "${WAVE1[@]}"
run_wave "wave2" "${WAVE2[@]}"
run_wave "wave3" "${WAVE3[@]}"

# Phase 3: root package (depends on all cw_* generated outputs).
T_ROOT=$(date +%s)
echo "[model_generator] wave4: root"
pub_get_offline_first
build_models
pub_get_offline_first
echo "[model_generator] wave4 done ($(( $(date +%s) - T_ROOT ))s)"
echo "[model_generator] total: $(( $(date +%s) - T_TOTAL ))s"
