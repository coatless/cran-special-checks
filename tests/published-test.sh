#!/bin/bash
# published() has to tell a missing image from a registry that is in trouble.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
export RETRY_WAIT=0 PATH="$work:$PATH" WORK="$work"
failed=0

# A stand-in for docker that gives the recorded answers in turn, and the last
# one from then on.
cat >"$work/docker" <<'END'
#!/bin/bash
n=$(($(cat "$WORK/calls") + 1)); echo "$n" >"$WORK/calls"
answer="$(sed -n "${n}p" "$WORK/answers")"
[ -n "$answer" ] || answer="$(tail -n 1 "$WORK/answers")"
[ "$answer" = ok ] && exit 0
echo "$answer" >&2
exit 1
END
chmod +x "$work/docker"

try() { # <name> <expected exit> <expected calls> <answer>...
    local name="$1" want="$2" calls="$3" got=0
    shift 3
    printf '%s\n' "$@" >"$work/answers"; echo 0 >"$work/calls"
    # The scripts exit with 1 for "no" and for an error, so tell them apart.
    bash -c '. "$1/../bin/common.sh"; if published some/image:tag; then exit 0; else exit 3; fi' _ "$here" 2>/dev/null || got=$?
    if [ "$got" -ne "$want" ] || [ "$(cat "$work/calls")" -ne "$calls" ]; then
        echo "FAILED $name: exit $got after $(cat "$work/calls") calls, expected $want after $calls"
        failed=1
    fi
}
missing='ERROR: ghcr.io/coatless/cran-special-checks:gccsan: not found'
refused='ERROR: failed to authorize: failed to fetch anonymous token: unexpected status from GET request to https://ghcr.io/token?scope=repository%3Acoatless%2Fcran-special-checks%3Apull&service=ghcr.io: 403 Forbidden'
trouble='ERROR: failed to do request: Head "https://ghcr.io/v2/": net/http: TLS handshake timeout'
busy='ERROR: unexpected status from HEAD request to https://ghcr.io/v2/: 429 Too Many Requests'

try "an image that exists" 0 1 ok
try "a missing tag" 3 1 "$missing"
try "a package that does not exist yet" 3 1 "$refused"
try "trouble that passes" 0 3 "$trouble" "$busy" ok
try "trouble, then missing" 3 2 "$busy" "$missing"
try "trouble that stays" 1 5 "$trouble"
[ "$failed" -eq 0 ] && echo "published(): all tests passed"
exit "$failed"
