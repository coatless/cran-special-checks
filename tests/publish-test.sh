#!/bin/bash
# Publish results into a throwaway remote and read them back with sync.sh.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
t="$(mktemp -d)"; trap 'rm -rf "$t"' EXIT
export RETRY_WAIT=1 GIT_CONFIG_GLOBAL="$t/config" GIT_CONFIG_NOSYSTEM=1
git config --global user.name test; git config --global user.email test@example.org
git config --global init.defaultBranch main
git init -q --bare "$t/origin"
mkdir "$t/first"; cp -R "$here/bin" "$here/queues.tsv" "$here/sync.sh" "$t/first/"
git -C "$t/first" init -q; git -C "$t/first" add -A; git -C "$t/first" commit -qm start
git -C "$t/first" remote add origin "$t/origin"; git -C "$t/first" push -q origin main
for c in one two copy; do git clone -q "$t/origin" "$t/$c"; done
result() {
    mkdir -p "$t/$1"; echo "* checking" >"$t/$1/00check.log"; echo "* installing" >"$t/$1/install.log"
    printf 'Package: a\nSubmitted: 2026-12-20T10:01\nStatus: %s\n' "$2" >"$t/$1/check.dcf"
}
ok() { if "$@"; then echo "ok: $*"; else echo "FAILED: $*"; exit 1; fi; }
result r1 OK; result r2 "1 ERROR"
# Two results at once: the second push has to go on top of the first.
"$t/one/bin/publish.sh" noLD a_1.0.tar.gz "$t/r1" 1 &
"$t/two/bin/publish.sh" gcc-san a_1.0.tar.gz "$t/r2" 1 &
wait
"$t/copy/sync.sh"
ok grep -qx "Status: OK" "$t/copy/.incoming/noLD/a_1.0/check.dcf"
ok grep -qx "Status: 1 ERROR" "$t/copy/.incoming/gcc-san/a_1.0/check.dcf"
# No answer: silent twice, then a notice.
no() { if "$@" 2>/dev/null; then echo "FAILED: should not succeed: $*"; exit 1; fi; }
no "$t/one/bin/publish.sh" LTO b_2.0.tar.gz "$t/none" 1
SUBMITTED=2026-12-21T08:00 "$t/one/bin/publish.sh" LTO b_2.0.tar.gz "$t/none" 3
# A missing dependency is tried again too, and published the third time.
result r3 "1 ERROR"; echo "Incomplete: a dependency could not be installed" >>"$t/r3/check.dcf"
no "$t/one/bin/publish.sh" LTO c_1.tar.gz "$t/r3" 2
"$t/one/bin/publish.sh" LTO c_1.tar.gz "$t/r3" 3
# Output with a report in it is published next to the logs. Nothing else is,
# and it cannot take the place of a log.
result r4 OK; echo "Reports: d-Ex.Rout tests/x.Rout" >>"$t/r4/check.dcf"; mkdir -p "$t/r4/reports/tests"
for f in d-Ex.Rout tests/x.Rout 00check.log run.sh; do echo "report" >"$t/r4/reports/$f"; done
"$t/one/bin/publish.sh" gcc-san d_1.tar.gz "$t/r4" 1
ok test "$(git -C "$t/origin" log -1 --format=%s main)" = "gcc-san: d_1, OK, with reports"
no "$t/one/bin/publish.sh" nowhere a_1.0.tar.gz "$t/r1" 1
no "$t/one/bin/publish.sh" LTO "../a_1.0.tar.gz" "$t/r1" 1
echo stray >"$t/copy/.incoming/stray"
"$t/copy/sync.sh"
ok grep -qx "Submitted: 2026-12-21T08:00" "$t/copy/.incoming/LTO/b_2.0/check.dcf"
ok test -s "$t/copy/.incoming/LTO/c_1/00check.log"
ok test ! -e "$t/copy/.incoming/stray"
ok test "$(cd "$t/copy/.incoming/gcc-san/d_1" && find . -type f | sort | tr '\n' ' ')" = \
    "./00check.log ./check.dcf ./d-Ex.Rout ./install.log ./tests/x.Rout "
ok grep -qx "\* checking" "$t/copy/.incoming/gcc-san/d_1/00check.log"
echo "publish.sh and sync.sh: all tests passed"
