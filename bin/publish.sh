#!/bin/bash
# Put one result, or the notice that there is none, into the repository.
#
#   publish.sh <queue> <pkg_version.tar.gz> <result directory> <attempt>
#
# A check that could not run is tried again by the next hourly run. The third
# attempt is always published, so that every package gets an answer.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/common.sh"
queue="$1"; file="$2"; from="$3"; attempt="$4"
cd "$here/.."
awk -F'\t' -v q="$queue" '!/^#/ && $1 == q { found = 1 } END { exit !found }' queues.tsv ||
    die "no queue named $queue"
[[ "$file" =~ ^[A-Za-z][A-Za-z0-9.]*_[0-9][0-9.-]*\.tar\.gz$ ]] || die "not a package file: $file"
name="${file%.tar.gz}"

if [ ! -s "$from/check.dcf" ]; then
    [ "$attempt" -ge 3 ] || die "attempt $attempt gave no result, it will be tried again"
    mkdir -p "$from"
    status="could not be checked"
    printf '** This service could not check %s after %d attempts. This says nothing about the package. **\n' \
        "$name" "$attempt" >"$from/00check.log"
    echo "There is no installation log." >"$from/install.log"
    printf 'Package: %s\nVersion: %s\nQueue: %s\nSubmitted: %s\nStatus: %s\n' \
        "${name%%_*}" "${name#*_}" "$queue" "${SUBMITTED:-unknown}" "$status" >"$from/check.dcf"
    [ -z "${RUN_URL:-}" ] || echo "Run: $RUN_URL" >>"$from/check.dcf"
elif grep -q '^Incomplete: ' "$from/check.dcf" && [ "$attempt" -lt 3 ]; then
    die "attempt $attempt could not install every dependency, it will be tried again"
fi
status="$(sed -n 's/^Status: //p' "$from/check.dcf")"
! grep -q '^Reports: ' "$from/check.dcf" || status="$status, with reports"

git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
put() {
    git fetch --quiet origin main && git reset --quiet --hard origin/main || return 1
    rm -rf ".incoming/$queue/$name"
    mkdir -p ".incoming/$queue/$name"
    if [ -d "$from/reports" ]; then
        (cd "$from/reports" && find . -type f \( -name '*.Rout' -o -name '*.Rout.fail' -o -name build_vignettes.log \) \
            -print0 | tar -cf - --null -T -) | tar -xf - -C ".incoming/$queue/$name"
    fi
    cp "$from/00check.log" "$from/install.log" "$from/check.dcf" ".incoming/$queue/$name/"
    git add -A ".incoming/$queue"
    git diff --cached --quiet && return 0
    git commit --quiet -m "$queue: $name, $status" && git push --quiet origin HEAD:main
}
# Checks finish side by side, so a push can lose to another one.
retry put
echo "published .incoming/$queue/$name ($status)"
