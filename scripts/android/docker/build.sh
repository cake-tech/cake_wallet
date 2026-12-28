#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname $0)"

CW_DOCKER_REGISTRY="${CW_DOCKER_REGISTRY:-localhost/cake-tech/cake_wallet}"
CW_DOCKER_USE_CLOUD="${CW_DOCKER_USE_CLOUD:-}"
IMAGE_PREFIX="android-deps"

SCRIPT_DIR="$(pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
GIT_CREDENTIAL_HELPER="$REPO_ROOT/scripts/docker/git-credential-github.sh"

ONLY=""
TARGET=""
COIN=""
MERGE=false
EXTRACT=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --only)
      ONLY="$2"
      shift 2
      ;;
    --target)
      TARGET="$2"
      shift 2
      ;;
    --coin)
      COIN="$2"
      shift 2
      ;;
    --merge)
      MERGE=true
      shift
      ;;
    --extract)
      EXTRACT=true
      shift
      ;;
    -h|--help)
      echo "Usage: $0 [--only NAME] [--target TRIPLE] [--coin COIN] [--merge] [--extract]"
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 1
      ;;
  esac
done

TORCH_TARGETS=(
  aarch64-linux-android
  armv7a-linux-androideabi
  x86_64-linux-android
)
MONERO_COINS=(monero wownero zano)
MONERO_TARGETS=(
  aarch64-linux-android
  armv7a-linux-androideabi
  x86_64-linux-android
)

image_exists() {
  docker image inspect "$1" &>/dev/null
}

tinysha() {
  cat "$@" | sha256sum | cut -c1-6
}

slice_extra() {
  if [[ -n "$COIN" && -n "$TARGET" ]]; then
    echo "-${COIN}-${TARGET}"
  elif [[ -n "$TARGET" ]]; then
    echo "-${TARGET}"
  else
    echo ""
  fi
}

# Distinct from the unsuffixed all-in-one tag. The hash of slice suffixes
# invalidates the merge image if a coin or target is added or removed.
assembled_extra() {
  local tmp
  tmp="$(mktemp)"
  printf '%s\n' "$@" > "$tmp"
  echo "-merged-$(tinysha "$tmp")"
  rm -f "$tmp"
}

torch_assembled_extra() {
  local extras=()
  local t
  for t in "${TORCH_TARGETS[@]}"; do
    extras+=("-$t")
  done
  assembled_extra "${extras[@]}"
}

monero_assembled_extra() {
  local extras=()
  local coin t
  for coin in "${MONERO_COINS[@]}"; do
    for t in "${MONERO_TARGETS[@]}"; do
      extras+=("-${coin}-${t}")
    done
  done
  assembled_extra "${extras[@]}"
}

component_extra() {
  local name="$1"
  local sliced
  sliced="$(slice_extra)"
  if [[ -n "$sliced" ]]; then
    echo "$sliced"
    return
  fi
  case "$name" in
    torch) torch_assembled_extra ;;
    monero) monero_assembled_extra ;;
    *) echo "" ;;
  esac
}

img() {
  local name="$1"
  local version="$2"
  local extra="${3:-}"
  echo "$CW_DOCKER_REGISTRY:${IMAGE_PREFIX}-${name}-$(tinysha "$SCRIPT_DIR/Dockerfile.${name}")-${version}${extra}"
}

remote_exists() {
  local tag="$1"
  if docker buildx version >/dev/null 2>&1; then
    docker buildx imagetools inspect "$tag" >/dev/null 2>&1
    return
  fi
  DOCKER_CLI_EXPERIMENTAL=enabled docker manifest inspect "$tag" >/dev/null 2>&1
}

cached() {
  local tag="$1"
  if image_exists "$tag"; then
    return 0
  fi
  if [[ "x$CW_DOCKER_USE_CLOUD" == "xtrue" ]] && remote_exists "$tag"; then
    return 0
  fi
  return 1
}

maybe_push() {
  local tag="$1"
  if [[ "x$CW_DOCKER_USE_CLOUD" == "xtrue" ]]; then
    docker push "$tag"
  fi
}

build() {
  local name="$1"; shift
  local version=$1; shift
  local extra
  extra="$(component_extra "$name")"
  local tag
  tag="$(img "$name" "$version" "$extra")"
  if cached "$tag"; then
    echo "==> skipping $name (cached: $tag)"
    return 0
  fi
  echo "==> building $name${extra}"
  # Pass the token as a BuildKit secret, not a build-arg. Secret values are
  # excluded from the layer cache key, so a new GITHUB_TOKEN does not rebuild.
  local -a secret_args=()
  if [[ -n "${GITHUB_TOKEN:-}" ]]; then
    secret_args+=(--secret id=github_token,env=GITHUB_TOKEN)
  elif [[ -n "${GH_TOKEN:-}" ]]; then
    secret_args+=(--secret id=github_token,env=GH_TOKEN)
  fi
  DOCKER_BUILDKIT=1 docker build \
    ${secret_args[@]+"${secret_args[@]}"} \
    --platform linux/amd64 \
    --file     "$SCRIPT_DIR/Dockerfile.${name}" \
    --tag      "$tag" \
    "$@" \
    "$REPO_ROOT"
  maybe_push "$tag"
}

merge_slices() {
  local name="$1"
  local version="$2"
  local extra="$3"
  shift 3
  local dest
  dest="$(img "$name" "$version" "$extra")"
  if cached "$dest"; then
    echo "==> skipping merge $name (cached: $dest)"
    return 0
  fi

  local slices=("$@")
  if [[ ${#slices[@]} -eq 0 ]]; then
    echo "merge_slices: no slice images given" >&2
    exit 1
  fi

  local dockerfile
  dockerfile="$(mktemp)"
  local build_args=()
  local i=0
  for slice in "${slices[@]}"; do
    echo "ARG SRC${i}" >> "$dockerfile"
    i=$((i + 1))
  done
  i=0
  for slice in "${slices[@]}"; do
    if ! cached "$slice"; then
      echo "merge_slices: missing slice $slice" >&2
      rm -f "$dockerfile"
      exit 1
    fi
    echo "FROM --platform=linux/amd64 \${SRC${i}} AS s${i}" >> "$dockerfile"
    build_args+=(--build-arg "SRC${i}=$slice")
    i=$((i + 1))
  done
  echo "FROM --platform=linux/amd64 alpine" >> "$dockerfile"
  i=0
  for slice in "${slices[@]}"; do
    echo "COPY --from=s${i} /w /w" >> "$dockerfile"
    i=$((i + 1))
  done

  echo "==> merging $name from ${#slices[@]} slices -> $dest"
  docker build \
    --platform linux/amd64 \
    --file "$dockerfile" \
    --tag "$dest" \
    "${build_args[@]}" \
    "$SCRIPT_DIR"
  rm -f "$dockerfile"
  maybe_push "$dest"
}

base_ver="latest"
torch_ver="$(tinysha $GIT_CREDENTIAL_HELPER $SCRIPT_DIR/Dockerfile.torch $REPO_ROOT/scripts/prepare_torch.sh $REPO_ROOT/scripts/android/build_torch.sh)"
reown_ver=$(tinysha $GIT_CREDENTIAL_HELPER $SCRIPT_DIR/Dockerfile.reown $REPO_ROOT/scripts/functions.sh $REPO_ROOT/scripts/prepare_reown.sh $REPO_ROOT/scripts/android/build_reown_deps.sh)
monero_ver=$(tinysha $GIT_CREDENTIAL_HELPER $SCRIPT_DIR/Dockerfile.monero $REPO_ROOT/scripts/prepare_moneroc.sh $REPO_ROOT/scripts/android/build_monero_all.sh)
mwebd_ver=$(tinysha $GIT_CREDENTIAL_HELPER $SCRIPT_DIR/Dockerfile.mwebd $REPO_ROOT/pubspec_overrides.yaml $(find $REPO_ROOT/cw_mweb/go -type f | sort))
sqlite_ver=$(tinysha $SCRIPT_DIR/Dockerfile.sqlite $REPO_ROOT/scripts/prepare_sqlite.sh)
zcash_ver=$(tinysha $GIT_CREDENTIAL_HELPER $SCRIPT_DIR/Dockerfile.zcash $REPO_ROOT/scripts/prepare_zcash.sh $REPO_ROOT/scripts/android/build_zcash.sh)
scanqr_ver=$(tinysha $GIT_CREDENTIAL_HELPER $SCRIPT_DIR/Dockerfile.scanqr $REPO_ROOT/scripts/prepare_scanqr.sh $REPO_ROOT/scripts/android/build_scanqr.sh)
torch_assembled_extra > /tmp/cw_torch_assembled_extra
decred_ver=$(tinysha $GIT_CREDENTIAL_HELPER $SCRIPT_DIR/Dockerfile.torch $SCRIPT_DIR/Dockerfile.decred $REPO_ROOT/scripts/android/build_decred.sh $REPO_ROOT/cw_decred/pubspec.yaml $REPO_ROOT/pubspec_overrides.yaml /tmp/cw_torch_assembled_extra)
echo $base_ver $torch_ver $reown_ver $monero_ver $mwebd_ver $sqlite_ver $zcash_ver $decred_ver $scanqr_ver "$(torch_assembled_extra)" "$(monero_assembled_extra)" > /tmp/docker_build_versions
final_ver=$(tinysha /tmp/docker_build_versions)

extract_final() {
  local required="${1:-}"
  local tag
  tag="$(img final "$final_ver")"
  if ! image_exists "$tag" && [[ "x$CW_DOCKER_USE_CLOUD" == "xtrue" ]] && remote_exists "$tag"; then
    docker pull "$tag"
  fi
  docker rm -f temp_extract >/dev/null 2>&1 || true
  if docker create --name temp_extract "$tag"; then
    cd "$REPO_ROOT"
    docker cp temp_extract:/w.top w.top
    rsync -av w.top/ .
    rm -rf w.top
    docker rm temp_extract
    echo "cache ok"
    echo "$tag" > /tmp/cakewallet_docker
    return 0
  fi
  docker rm -f temp_extract >/dev/null 2>&1 || true
  echo "cache miss oh"
  if [[ "$required" == "required" ]]; then
    echo "final image missing: $tag" >&2
    exit 1
  fi
  return 1
}

build_base() {
  build base "$base_ver"
}

build_mwebd() {
  build mwebd "$mwebd_ver" --build-arg BASE_IMAGE="$(img base "$base_ver")"
}

build_reown() {
  build reown "$reown_ver" --build-arg BASE_IMAGE="$(img base "$base_ver")"
}

build_zcash() {
  build zcash "$zcash_ver" --build-arg BASE_IMAGE="$(img base "$base_ver")"
}

build_sqlite() {
  build sqlite "$sqlite_ver" --build-arg BASE_IMAGE="$(img base "$base_ver")"
}

build_torch() {
  if [[ "$MERGE" == true ]]; then
    local slices=()
    local t
    for t in "${TORCH_TARGETS[@]}"; do
      slices+=("$(img torch "$torch_ver" "-$t")")
    done
    merge_slices torch "$torch_ver" "$(torch_assembled_extra)" "${slices[@]}"
    return 0
  fi
  build torch "$torch_ver" \
    --build-arg BASE_IMAGE="$(img base "$base_ver")" \
    --build-arg TARGET="${TARGET}"
}

build_monero() {
  if [[ "$MERGE" == true ]]; then
    local slices=()
    local coin t
    for coin in "${MONERO_COINS[@]}"; do
      for t in "${MONERO_TARGETS[@]}"; do
        slices+=("$(img monero "$monero_ver" "-${coin}-${t}")")
      done
    done
    merge_slices monero "$monero_ver" "$(monero_assembled_extra)" "${slices[@]}"
    return 0
  fi
  build monero "$monero_ver" \
    --build-arg BASE_IMAGE="$(img base "$base_ver")" \
    --build-arg COIN="${COIN}" \
    --build-arg TARGET="${TARGET}"
}

build_decred() {
  build decred "$decred_ver" \
    --build-arg BASE_IMAGE="$(img base "$base_ver")" \
    --build-arg TORCH_IMAGE="$(img torch "$torch_ver" "$(torch_assembled_extra)")"
}

build_scanqr() {
  build scanqr "$scanqr_ver" --build-arg BASE_IMAGE="$(img base "$base_ver")"
}

build_final() {
  build final "$final_ver" \
    --build-arg BASE_IMAGE="$(img base "$base_ver")" \
    --build-arg TORCH_IMAGE="$(img torch "$torch_ver" "$(torch_assembled_extra)")" \
    --build-arg REOWN_IMAGE="$(img reown "$reown_ver")" \
    --build-arg MONERO_IMAGE="$(img monero "$monero_ver" "$(monero_assembled_extra)")" \
    --build-arg DECRED_IMAGE="$(img decred "$decred_ver")" \
    --build-arg MWEBD_IMAGE="$(img mwebd "$mwebd_ver")" \
    --build-arg SQLITE_IMAGE="$(img sqlite "$sqlite_ver")" \
    --build-arg ZCASH_IMAGE="$(img zcash "$zcash_ver")" \
    --build-arg SCANQR_IMAGE="$(img scanqr "$scanqr_ver")"
  echo "done: $(img final $final_ver)"
  echo "$(img final $final_ver)" > /tmp/cakewallet_docker
}

run_one() {
  case "$1" in
    base) build_base ;;
    mwebd) build_mwebd ;;
    sqlite) build_sqlite ;;
    reown) build_reown ;;
    zcash) build_zcash ;;
    torch) build_torch ;;
    monero) build_monero ;;
    decred) build_decred ;;
    scanqr) build_scanqr ;;
    final) build_final ;;
    *)
      echo "Unknown component: $1" >&2
      exit 1
      ;;
  esac
}

if [[ "$EXTRACT" == true ]]; then
  extract_final required
  exit 0
fi

if [[ -z "$ONLY" ]]; then
  extract_final && exit 0 || true
  ONLY=""
  TARGET=""
  COIN=""
  MERGE=false
  build_base
  build_sqlite
  build_mwebd
  build_reown
  build_monero
  build_zcash
  build_scanqr
  build_torch
  build_decred
  build_final
  extract_final required
  exit 0
fi

run_one "$ONLY"
