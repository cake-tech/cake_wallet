#!/bin/bash
# Checks that every git dependency pinned in pubspec.lock still exists upstream: the repository is still
# there and the pinned commit can still be reached from one of its branches, tags or pull requests.
#
# A runner with a warm PUB_CACHE resolves those packages from the cache without asking the remote, so a
# deleted repository or a force-pushed commit would otherwise go unnoticed until someone builds from scratch.
#
# It fails only on a definite answer: the remote says the repository does not exist (asked twice), or the
# fetch worked and the commit is not reachable. Network trouble (timeouts, refused connections, 5xx) is
# retried within a time budget and then reported as a warning, never as a failure. If the first few
# repositories all fail that way and none has answered, the rest are not tried.
#
# Usage: scripts/check_git_deps.sh [pubspec.lock]      (run after pub get)
#   CHECK_GIT_DEPS_JOBS       repositories checked at once (default 16)
#   CHECK_GIT_DEPS_BUDGET     seconds after which unanswered repositories are reported as unverified (default 120)
#   CHECK_GIT_DEPS_TIMEOUT    seconds allowed for one fetch (default 20)
#   CHECK_GIT_DEPS_ATTEMPTS   fetch attempts per repository (default 4)
set -uo pipefail

if [ "${1:-}" = --one ]; then
  # Worker: --one <url> <cache dir> <result file> <deadline> <sha>...
  url=$2 dir=$3 out=$4 deadline=$5 state=$(dirname "$4"); shift 5
  export GIT_TERMINAL_PROMPT=0
  fetch() {
    # git leaves the transfer to a helper process, so the timeout has to end the whole process group.
    perl -e '$t = shift; $p = fork; if (!$p) { setpgrp(0, 0); exec @ARGV; exit 127 }
             $SIG{ALRM} = sub { kill "TERM", -$p; sleep 1; kill "KILL", -$p; print "timed out after ${t}s\n" };
             alarm $t; waitpid $p, 0; exit($? ? 1 : 0)' "${CHECK_GIT_DEPS_TIMEOUT:-20}" \
      git --git-dir="$dir" -c credential.helper= fetch --quiet --prune 2>&1
  }
  # What git says when the remote answers "no such repository" (GitHub asks for a login instead of saying so).
  gone_re='not found|could not read (Username|Password)|terminal prompts disabled|unable to get (username|password) from user'
  if [ ! -s "$state/answered" ] && [ "$(wc -l < "$state/netfail")" -ge 8 ]; then
    echo "UNVERIFIED $url network looks down: not tried" > "$out"
    exit 0
  fi
  attempts=${CHECK_GIT_DEPS_ATTEMPTS:-4}
  n=0 gone=0 fetched=0 err=""
  while [ "$n" -lt "$attempts" ]; do
    if [ "$(date +%s)" -ge "$deadline" ]; then err="out of time: ${err:-not tried}"; break; fi
    n=$((n + 1))
    if err=$(fetch); then fetched=1; break; fi
    if grep -qiE "$gone_re" <<<"$err"; then
      gone=$((gone + 1))
      [ "$gone" -ge 2 ] && break
    fi
    [ "$n" -lt "$attempts" ] && sleep $((5 * n))
  done
  err=$(tr '\n' ' ' <<<"$err" | cut -c1-300)
  if [ "$fetched" != 1 ]; then
    if [ "$gone" -ge 2 ]; then
      echo "GONE $url $err" > "$out"; echo >> "$state/answered"
    else
      echo "UNVERIFIED $url $err" > "$out"; echo >> "$state/netfail"
    fi
    exit 0
  fi
  echo >> "$state/answered"
  : > "$out"
  for sha in "$@"; do
    if git --git-dir="$dir" merge-base --is-ancestor "$sha" HEAD 2>/dev/null ||
      [ -n "$(git --git-dir="$dir" for-each-ref --count=1 --contains "$sha" 2>/dev/null)" ]; then
      echo "OK $url $sha" >> "$out"
    else
      echo "UNREACHABLE $url $sha" >> "$out"
    fi
  done
  exit 0
fi

LOCK=${1:-pubspec.lock}
CACHE=${PUB_CACHE:-$HOME/.pub-cache}/git/cache
[ -f "$LOCK" ] || { echo "check_git_deps.sh: no $LOCK (run pub get first)" >&2; exit 2; }
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# "<url> <resolved-ref>" for every git package in the lockfile.
awk '/^  [A-Za-z0-9_]+:$/ { u = ""; r = "" }
     /^      resolved-ref:/ { r = $2 }
     /^      url:/ { u = $2 }
     /^    source: git$/ { gsub(/"/, "", u); gsub(/"/, "", r); if (u != "" && r != "") print u, r }' "$LOCK" |
  sort -u > "$TMP/pins"
# "<url> <cache dir>" for every repository pub has cloned.
for d in "$CACHE"/*/; do
  [ -d "$d" ] || continue
  u=$(git --git-dir="$d" config remote.origin.url 2>/dev/null) && echo "$u ${d%/}"
done > "$TMP/dirs"

deadline=$(( $(date +%s) + ${CHECK_GIT_DEPS_BUDGET:-120} ))
i=0
: > "$TMP/jobs"
: > "$TMP/uncached"
: > "$TMP/answered"
: > "$TMP/netfail"
while read -r url; do
  dir=$(awk -v u="$url" '$1 == u { print $2; exit }' "$TMP/dirs")
  if [ -z "$dir" ]; then echo "$url" >> "$TMP/uncached"; continue; fi
  i=$((i + 1))
  shas=$(awk -v u="$url" '$1 == u { printf "%s ", $2 }' "$TMP/pins")
  printf '%s\0%s\0%s\0%s\0%s\0' "$url" "$dir" "$TMP/r.$i" "$deadline" "$shas" >> "$TMP/jobs"
done < <(cut -d' ' -f1 "$TMP/pins" | sort -u)

t0=$(date +%s)
# shellcheck disable=SC2016
[ "$i" -gt 0 ] && xargs -0 -n 5 -P "${CHECK_GIT_DEPS_JOBS:-16}" bash -c '"$0" --one "$1" "$2" "$3" "$4" $5' "$0" < "$TMP/jobs"
cat "$TMP"/r.* 2>/dev/null > "$TMP/results"

count() { grep -c "^$1 " "$TMP/results" || true; }
echo "check_git_deps.sh: $i repositories, $(wc -l < "$TMP/pins" | tr -d ' ') pinned commits, $(( $(date +%s) - t0 ))s:" \
  "$(count OK) ok, $(count UNREACHABLE) unreachable, $(count GONE) gone, $(count UNVERIFIED) unverified," \
  "$(wc -l < "$TMP/uncached" | tr -d ' ') not in the pub cache"

# One warning per repository, or a single one when most of them failed the same way.
unverified=$(count UNVERIFIED)
if [ "$unverified" -gt 10 ]; then
  echo "::warning::check_git_deps.sh: could not verify $unverified repositories (network); first error: $(grep -m1 '^UNVERIFIED ' "$TMP/results" | cut -d' ' -f2-)"
else
  while read -r _ url err; do
    echo "::warning::check_git_deps.sh: could not verify $url (network): $err"
  done < <(grep '^UNVERIFIED ' "$TMP/results")
fi
while read -r url; do
  echo "::warning::check_git_deps.sh: $url is in $LOCK but not in the pub cache; not checked"
done < "$TMP/uncached"

rc=0
while read -r _ url err; do
  echo "::error::check_git_deps.sh: repository is gone: $url ($err)"; rc=1
done < <(grep '^GONE ' "$TMP/results")
while read -r _ url sha; do
  echo "::error::check_git_deps.sh: $url no longer has commit $sha on any branch, tag or pull request (force-pushed or deleted)"; rc=1
done < <(grep '^UNREACHABLE ' "$TMP/results")
[ "$rc" = 0 ] || echo "check_git_deps.sh: a pinned dependency no longer exists upstream; a build from an empty pub cache would fail" >&2
exit $rc
