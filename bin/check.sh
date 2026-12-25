#!/bin/bash
# Check one package the way its queue asks for.
#
#   check.sh <queue> <pkg_version.tar.gz> <output directory>
#
# Writes 00check.log, install.log and check.dcf, and to reports/ any output
# with a sanitizer or valgrind report in it. Exits 0 when R CMD check
# gave an answer, whatever it was, and 1 when it could not run.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/common.sh"
queue="$1"; tarball="$2"; out="$3"
minutes="${CHECK_MINUTES:-300}"

line="$(awk -F'\t' -v q="$queue" '!/^#/ && $1 == q' "$here/../queues.tsv")"
[ -n "$line" ] || die "no queue named $queue"
arm="$(cut -f2 <<<"$line")"
setting="$(cut -sf3 <<<"$line")"
file="$(basename "$tarball")"
[[ "$file" =~ ^[A-Za-z][A-Za-z0-9.]*_[0-9][0-9.-]*\.tar\.gz$ ]] || die "not a package file: $file"
package="${file%%_*}"
mkdir -p "$out"

box="check-$$"
stage="$(mktemp -d)"
trap 'docker rm -fv "$box" "$box-library" >/dev/null 2>&1 || true; rm -rf "$stage"' EXIT
cp "$tarball" "$stage/$file"
chmod 0755 "$stage"; chmod 0644 "$stage/$file"

# The library names the container it was compiled in. Without a library the
# check still runs, and compiles every dependency.
library=()
image="$ARMS_IMAGE:$arm"
if docker image inspect "$LIBRARY_IMAGE:$arm" >/dev/null 2>&1 || published "$LIBRARY_IMAGE:$arm"; then
    docker image inspect "$LIBRARY_IMAGE:$arm" >/dev/null 2>&1 || retry docker pull --quiet "$LIBRARY_IMAGE:$arm"
    image="$(label "$LIBRARY_IMAGE:$arm" check.image)"
    docker create --name "$box-library" "$LIBRARY_IMAGE:$arm" none >/dev/null
    library=(--volumes-from "$box-library")
fi
docker image inspect "$image" >/dev/null 2>&1 || retry docker pull --quiet "$image"

start=$SECONDS
rc=0
timeout -k 60 "${minutes}m" docker run --name "$box" ${library[@]+"${library[@]}"} \
    --security-opt no-new-privileges --cap-drop ALL --pids-limit 4096 \
    -e RCC_RUNNER=dir -e RCC_NCPUS="$(nproc)" -e _R_CHECK_CRAN_STATUS_SUMMARY_=false ${setting:+-e "$setting"} \
    -v "$stage:/pkg:ro" "$image" -r >"$out/console.log" 2>&1 || rc=$?
docker kill "$box" >/dev/null 2>&1 || true
spent=$(((SECONDS - start + 30) / 60))

check="$stage/result"; mkdir "$check"
docker cp -q "$box:/build/CRAN/$package.Rcheck/00check.log" "$check/" 2>/dev/null || true
docker cp -q "$box:/build/CRAN/$package.Rcheck/00install.out" "$check/" 2>/dev/null || true
docker cp -q "$box:/build/CRAN/$package.Rcheck" "$check/" 2>/dev/null || true
# A package can leave links behind, and those are not to be followed here.
find "$check" -type l -delete 2>/dev/null || true
[ -s "$check/00check.log" ] || { tail -n 40 "$out/console.log"; die "no check log for $file, the container exited $rc"; }
cp "$check/00check.log" "$out/00check.log"
cp "$check/00install.out" "$out/install.log" 2>/dev/null || echo "There is no installation log." >"$out/install.log"

status="$(sed -n 's/^Status: //p' "$out/00check.log" | tail -n 1)"
if [ -z "$status" ]; then
    status="did not finish"
    printf '\n** The check did not finish. It was stopped after %d minutes. **\n' "$spent" >>"$out/00check.log"
fi
{
    echo "Package: $package"
    echo "Version: $(sed 's/^[^_]*_//; s/\.tar\.gz$//' <<<"$file")"
    echo "Queue: $queue"
    echo "Submitted: ${SUBMITTED:-unknown}"
    echo "Status: $status"
    echo "R: r$(label "$image" rcheck.r-svn-rev)"
    echo "Container: $image"
    echo "Minutes: $spent"
    [ -z "${RUN_URL:-}" ] || echo "Run: $RUN_URL"
} >"$out/check.dcf"
[ ! -d "$check/$package.Rcheck" ] || "$here/reports.sh" "$check/$package.Rcheck" "$out"
cat "$out/check.dcf"
# A dependency that would not install may be the network's fault.
if grep -q -E 'Packages? (required|suggested) but not available|required but not available' "$out/00check.log"; then
    echo "Incomplete: a dependency could not be installed" >>"$out/check.dcf"
fi
