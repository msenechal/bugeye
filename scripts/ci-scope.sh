#!/usr/bin/env bash
# CI only: decides whether a change can affect the build and tests. Prints `code=false` only when every path
# changed since <base> is documentation (docs/, design/, a Markdown file at the root): no build, test or
# script reads those. Anything else, or anything it can't work out, prints `code=true`. Guards and folder
# ownership never depend on this: they run on every change.
# Usage: scripts/ci-scope.sh <base commit> [head, default HEAD] (a pull request passes its merge commit's first parent; a push to
# main passes the commit before the push; empty means "run everything").
set -uo pipefail
cd "$(dirname "$0")/.."

everything() {
    echo "ci-scope: $1; running everything" >&2
    echo "code=true"
    exit 0
}

base="${1:-}"
[ -n "$base" ] || everything "no base commit"
[[ "$base" =~ ^0+$ ]] && everything "no base commit (new branch)"
if ! git cat-file -e "$base^{commit}" 2>/dev/null; then
    git fetch -q --depth=1 origin "$base" 2>/dev/null || everything "can't fetch $base"
fi
head="${2:-HEAD}"
changed=$(git diff --name-only --no-renames "$base" "$head") || everything "can't diff $base"
[ -n "$changed" ] || everything "no changed paths"

while IFS= read -r path; do
    case "$path" in
    docs/* | design/*) ;;
    */*) everything "$path can affect the build" ;;
    *.md) ;;
    *) everything "$path can affect the build" ;;
    esac
done <<<"$changed"
echo "ci-scope: documentation only ($(wc -l <<<"$changed" | tr -d ' ') paths); build and tests skipped" >&2
echo "code=false"
