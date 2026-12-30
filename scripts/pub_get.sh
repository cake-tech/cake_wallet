#!/bin/bash
# Offline-first `flutter pub get`, shared by CI and the build scripts.
#
# Every git dependency is pinned to a SHA in pubspec_overrides.yaml, but only the root pubspec.lock is
# committed. Without a lockfile pub runs `git fetch` for each git dependency even when the pinned SHA is
# already in the pub cache, and it does not retry: one failed fetch fails the build. So:
#   1. a package without a pubspec.lock gets a copy of the root one, so pub reuses the locked SHAs;
#   2. `flutter pub get --offline` resolves from the pub cache alone (a warm cache needs no network);
#   3. if that fails (empty cache, or a dependency that is not cached yet), fall back to an online
#      `flutter pub get`, retried with a pause between attempts.
#
# Usage: scripts/pub_get.sh [package-dir]    (default: the current directory)
#   PUB_GET_ATTEMPTS     online attempts after the offline one (default 4)
#   PUB_GET_RETRY_DELAY  seconds before the first retry; grows by the same amount each time (default 15)
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
ATTEMPTS=${PUB_GET_ATTEMPTS:-4}
DELAY=${PUB_GET_RETRY_DELAY:-15}
[[ "$ATTEMPTS" =~ ^[1-9][0-9]*$ ]] || { echo "pub_get.sh: PUB_GET_ATTEMPTS must be a positive integer (got '$ATTEMPTS')" >&2; exit 2; }
[[ "$DELAY" =~ ^[0-9]+$ ]] || { echo "pub_get.sh: PUB_GET_RETRY_DELAY must be a whole number of seconds (got '$DELAY')" >&2; exit 2; }

cd "${1:-.}"
DIR=$(pwd -P)
[[ -f pubspec.yaml ]] || { echo "pub_get.sh: no pubspec.yaml in $DIR" >&2; exit 2; }

if [[ "$DIR" != "$ROOT" && ! -f pubspec.lock && -f "$ROOT/pubspec.lock" ]]; then
    cp "$ROOT/pubspec.lock" pubspec.lock
fi

if flutter pub get --offline; then
    exit 0
fi
echo "pub_get.sh: offline pub get failed in $DIR; fetching online (up to $ATTEMPTS attempts)" >&2

rc=1
for ((attempt = 1; attempt <= ATTEMPTS; attempt++)); do
    if flutter pub get; then
        exit 0
    else
        rc=$?
    fi
    if ((attempt < ATTEMPTS)); then
        pause=$((DELAY * attempt))
        echo "pub_get.sh: online pub get attempt $attempt of $ATTEMPTS failed (exit $rc) in $DIR; retrying in ${pause}s" >&2
        sleep "$pause"
    fi
done
echo "pub_get.sh: pub get failed in $DIR after the offline attempt and $ATTEMPTS online attempts (last exit $rc)" >&2
exit "$rc"
