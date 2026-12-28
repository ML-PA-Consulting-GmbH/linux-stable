#!/usr/bin/env bash
# Sync the mirrored stable branches and their release tags from kernel.org
# stable into this mirror.
#
# Safety rules (the Edge OS build pins the kernel by tag and commit):
#   - A mirrored branch is only fast-forwarded; a rewritten upstream history
#     fails the run. A branch the mirror does not have yet is added.
#   - New tags are added; an existing tag is never moved or deleted. A tag that
#     points elsewhere upstream fails the run.
#   - Nothing is force-pushed. `master` (mainline, from the fork) is not touched.
#
# Usage: sync-upstream.sh <work-dir> <mirror-read-url> <mirror-push-url> <upstream-url>...
# The upstream URLs are tried in order; the first reachable one is used.
#
# Environment:
#   MIRROR_BRANCHES      stable branches to mirror (default: linux-6.18.y)
#   MIRROR_TAG_PATTERNS  tag globs to mirror, one '*' each (default: v6.18*)
set -euo pipefail

WORK_DIR=$1 MIRROR_URL=$2 PUSH_URL=$3
shift 3
UPSTREAM_URLS=("$@")
read -r -a BRANCHES <<< "${MIRROR_BRANCHES:-linux-6.18.y}"
read -r -a TAG_PATTERNS <<< "${MIRROR_TAG_PATTERNS:-v6.18*}"

# Abort stalled transfers instead of hanging: < 1 KB/s for 5 minutes.
export GIT_HTTP_LOW_SPEED_LIMIT=1000 GIT_HTTP_LOW_SPEED_TIME=300
export GIT_TERMINAL_PROMPT=0

summary() { echo "$*"; [ -n "${GITHUB_STEP_SUMMARY:-}" ] && echo "$*" >> "$GITHUB_STEP_SUMMARY"; return 0; }
fail() { summary "::error::$*"; exit 1; }

retry() {
  local n
  for n in 1 2 3; do
    "$@" && return 0
    echo "Attempt $n failed: $*" >&2
    sleep $((n * 30))
  done
  return 1
}

[ "${#BRANCHES[@]}" -gt 0 ] || fail "MIRROR_BRANCHES is empty"

# The mirror's current refs, with their objects: `master` is fetched too, so
# the push below only sends what the mirror does not have (GitHub rejects
# pushes over 2 GB, and the full history is larger than that).
mirror_refspecs=("+refs/heads/*:refs/mirror-heads/*")
upstream_refspecs=()
for branch in "${BRANCHES[@]}"; do
  upstream_refspecs+=("+refs/heads/$branch:refs/upstream/$branch")
done
for pattern in "${TAG_PATTERNS[@]}"; do
  mirror_refspecs+=("+refs/tags/$pattern:refs/mirror-tags/$pattern")
  upstream_refspecs+=("+refs/tags/$pattern:refs/upstream-tags/$pattern")
done

echo "Fetching current mirror state from $MIRROR_URL"
rm -rf "$WORK_DIR"
git init --quiet --bare "$WORK_DIR"
cd "$WORK_DIR"
retry git fetch --quiet --no-tags "$MIRROR_URL" "${mirror_refspecs[@]}"

source_url=""
for url in "${UPSTREAM_URLS[@]}"; do
  echo "Fetching upstream from $url"
  if retry git fetch --quiet --no-tags "$url" "${upstream_refspecs[@]}"; then
    source_url=$url
    break
  fi
done
[ -n "$source_url" ] || fail "No upstream source reachable: ${UPSTREAM_URLS[*]}"

push_refs=()
branch_msgs=()
for branch in "${BRANCHES[@]}"; do
  new=$(git rev-parse -q --verify "refs/upstream/$branch") ||
    fail "Branch $branch not found at $source_url"
  if ! old=$(git rev-parse -q --verify "refs/mirror-heads/$branch"); then
    push_refs+=("refs/upstream/$branch:refs/heads/$branch")
    branch_msgs+=("$branch added at ${new:0:12}")
  elif [ "$old" = "$new" ]; then
    branch_msgs+=("$branch unchanged at ${old:0:12}")
  elif git merge-base --is-ancestor "$old" "$new"; then
    push_refs+=("refs/upstream/$branch:refs/heads/$branch")
    branch_msgs+=("$branch ${old:0:12} -> ${new:0:12} ($(git rev-list --count "$old..$new") commits)")
  elif git merge-base --is-ancestor "$new" "$old"; then
    branch_msgs+=("$branch unchanged: $source_url is behind the mirror")
  else
    fail "Upstream $branch (${new:0:12}) does not contain mirror $branch (${old:0:12}): history was rewritten. Review manually."
  fi
done

new_tags=()
while read -r obj ref; do
  tag=${ref#refs/upstream-tags/}
  if mirror_obj=$(git rev-parse -q --verify "refs/mirror-tags/$tag"); then
    [ "$mirror_obj" = "$obj" ] || fail "Tag $tag moved upstream ($mirror_obj -> $obj). Mirror tags are never moved; review manually."
  else
    new_tags+=("$tag")
    push_refs+=("refs/upstream-tags/$tag:refs/tags/$tag")
  fi
done < <(git for-each-ref --format='%(objectname) %(refname)' refs/upstream-tags/)

if [ "${#push_refs[@]}" -gt 0 ]; then
  echo "Pushing ${#push_refs[@]} ref(s) to the mirror"
  retry git push --quiet "$PUSH_URL" "${push_refs[@]}"
fi

summary "### linux-stable mirror sync"
summary "- Source: $source_url"
for msg in "${branch_msgs[@]}"; do
  summary "- $msg"
done
if [ "${#new_tags[@]}" -gt 0 ]; then
  summary "- New tags (${#new_tags[@]}): ${new_tags[*]}"
else
  summary "- No new tags"
fi
