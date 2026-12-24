# shellcheck shell=bash disable=SC2034
# Settings and helpers shared by the scripts in this directory.
ARMS_IMAGE="${ARMS_IMAGE:-ghcr.io/coatless/docker-r-check}"
LIBRARY_IMAGE="${LIBRARY_IMAGE:-ghcr.io/coatless/cran-special-checks}"

# The registry, the package mirrors and git all refuse a request now and then.
retry() {
    local n=1
    until "$@"; do
        [ "$n" -lt 5 ] || { echo "gave up after $n tries: $*" >&2; return 1; }
        sleep $((n * ${RETRY_WAIT:-15}))
        n=$((n + 1))
    done
}

die() { echo "** $*" >&2; exit 1; }

label() { docker image inspect --format "{{index .Config.Labels \"$2\"}}" "$1"; }

# Packages compiled by one compiler or for one R series do not go with
# another, so a library is only carried on while this stays the same.
toolchain() {
    docker run --rm --entrypoint bash "$1" -c '
        cc=$(/build/bin/R CMD config CC | cut -d" " -f1)
        echo "R $(cut -d. -f1,2 /src/R/VERSION), $cc $("$cc" -dumpversion | cut -d. -f1), $(. /etc/os-release; echo "$VERSION_CODENAME")"'
}

# Is there an image under this name? The registry answers "not found" for a
# missing tag and 403 for a package that does not exist yet. Any other answer
# is asked for again and then an error, so that a bad connection is not taken
# for a missing image.
published() {
    local answer n
    for n in 1 2 3 4 5; do
        answer="$(docker buildx imagetools inspect "$1" 2>&1 >/dev/null)" && return 0
        case "$answer" in
        *": not found"* | *denied* | *"403 Forbidden"*) return 1 ;;
        esac
        [ "$n" -eq 5 ] || sleep $((n * ${RETRY_WAIT:-15}))
    done
    die "cannot tell whether $1 exists: $answer"
}
