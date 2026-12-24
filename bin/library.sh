#!/bin/bash
# Build or update the installed packages kept for one container.
#
#   library.sh <arm> <list> [rebuild]
#
# The result is the local image $LIBRARY_IMAGE:<arm>. It holds the packages
# and nothing else, and its label names the container they were compiled in.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/common.sh"
arm="$1"; list="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"; mode="${3:-}"
minutes="${LIBRARY_MINUTES:-270}"

retry docker pull --quiet "$ARMS_IMAGE:$arm"
image="$(docker image inspect --format '{{index .RepoDigests 0}}' "$ARMS_IMAGE:$arm")"
now="$(toolchain "$image")"
echo "== $arm: $now"

work="$(mktemp -d)"
box="library-$arm-$$"
trap 'docker rm -fv "$box" "$box-old" >/dev/null 2>&1 || true; rm -rf "$work"' EXIT

# Carry on from the last library when it was built by the same tools.
from=()
if published "$LIBRARY_IMAGE:$arm"; then
    retry docker pull --quiet "$LIBRARY_IMAGE:$arm"
    before="$(label "$LIBRARY_IMAGE:$arm" check.toolchain)"
    if [ "$before" = "$now" ]; then
        docker create --name "$box-old" "$LIBRARY_IMAGE:$arm" none >/dev/null
        from=(--volumes-from "$box-old")
    else
        echo "== starting over, the last library was built by $before"
    fi
fi
if [ ${#from[@]} -eq 0 ]; then
    from=(-v /build/CRAN)
fi

# The same compiler settings as a check. The volume of a first build belongs
# to root, so it is handed to the build user before anything is installed.
docker run --name "$box" "${from[@]}" --user 0 --entrypoint bash \
    -v "$here/library.R:/library.R:ro" -v "$list:/library.txt:ro" "$image" -c '
    chown rbuild:rbuild /build/CRAN
    exec setpriv --reuid=rbuild --regid=rbuild --init-groups --no-new-privs env HOME=/home/rbuild LANG=C.UTF-8 bash -c "
        mkdir -p ~/.R && cp /src/QA/.R/* ~/.R/
        set -a; [ ! -r /etc/rcheck/check.env ] || . /etc/rcheck/check.env; set +a
        cd /tmp && MAKEFLAGS=-j2 /build/bin/Rscript --vanilla /library.R /library.txt '"$minutes $mode"'"
' 2>&1 | tee "$work/log" | grep --line-buffered -E '^(library:|ERROR|[0-9]+ packages|out of time|  [A-Za-z][A-Za-z0-9. ]*$)|had non-zero exit|installation of .* failed' || true
grep -q '^library: ' "$work/log" || { tail -n 60 "$work/log"; die "the library for $arm was not built"; }

mkdir "$work/image"
docker cp -q "$box:/build/CRAN/Library" "$work/image/Library"
cat >"$work/image/Dockerfile" <<'END'
FROM scratch
COPY --chown=1000:1000 Library /build/CRAN/Library
VOLUME /build/CRAN
END
docker build --quiet --label "check.image=$image" --label "check.toolchain=$now" \
    --label "org.opencontainers.image.source=https://github.com/coatless/cran-special-checks" \
    --label "org.opencontainers.image.description=Installed packages for the $arm container" \
    -t "$LIBRARY_IMAGE:$arm" "$work/image"
echo "== $LIBRARY_IMAGE:$arm, $(du -sh "$work/image/Library" | cut -f1)"
