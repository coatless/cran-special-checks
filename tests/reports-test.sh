#!/bin/bash
# Look for reports in a made-up check directory.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
t="$(mktemp -d)"; trap 'rm -rf "$t"' EXIT
ok() { if "$@"; then echo "ok: $*"; else echo "FAILED: $*"; exit 1; fi; }
start() {
    rm -rf "$t/a.Rcheck" "$t/out"; mkdir -p "$t/a.Rcheck/tests" "$t/a.Rcheck/a/tests" "$t/out"
    printf '* DONE\nStatus: OK\n' >"$t/out/00check.log"
    printf 'Package: a\nStatus: OK\n' >"$t/out/check.dcf"
    echo "* installing" >"$t/out/install.log"
}

# Nothing to report: valgrind always writes a summary, and a package may
# print the words "runtime error" itself.
start
printf '> f()\n==12== ERROR SUMMARY: 0 errors from 0 contexts (suppressed: 0 from 0)\n' >"$t/a.Rcheck/a-Ex.Rout"
echo 'runtime error: this is what the package calls it' >"$t/a.Rcheck/tests/words.Rout"
cp -R "$t/out" "$t/before"
"$here/bin/reports.sh" "$t/a.Rcheck" "$t/out"
ok diff -r "$t/before" "$t/out"

# One of each kind, with the check itself being OK.
start
printf '> f()\nx.cpp:12:29: runtime error: signed integer overflow\n    #0 0x7be1 in f\n' >"$t/a.Rcheck/a-Ex.Rout"
printf '==7==ERROR: AddressSanitizer: heap-use-after-free on address 0x1\n' >"$t/a.Rcheck/tests/my test.Rout.fail"
printf '==12== Invalid read of size 8\n==12== ERROR SUMMARY: 15 errors from 4 contexts (suppressed: 0 from 0)\n' >"$t/a.Rcheck/tests/vg.Rout"
printf '==12== ERROR SUMMARY: 0 errors from 0 contexts (suppressed: 0 from 0)\n' >"$t/a.Rcheck/tests/fine.Rout"
printf 'y.c:3:1: runtime error: division by zero\n' >"$t/out/install.log"
printf 'z.c:3:1: runtime error: division by zero\n' >"$t/secret"
ln -s "$t/secret" "$t/a.Rcheck/tests/link.Rout"
"$here/bin/reports.sh" "$t/a.Rcheck" "$t/out"
ok cmp "$t/a.Rcheck/a-Ex.Rout" "$t/out/reports/a-Ex.Rout"
ok test -s "$t/out/reports/tests/my_test.Rout.fail"
ok test -s "$t/out/reports/tests/vg.Rout"
ok test ! -e "$t/out/reports/tests/fine.Rout"
ok test ! -e "$t/out/reports/tests/link.Rout"
ok grep -qx "Reports: install.log a-Ex.Rout tests/my_test.Rout.fail tests/vg.Rout" "$t/out/check.dcf"
ok grep -qx "Status: OK" "$t/out/check.dcf"
ok grep -qx "a-Ex.Rout: x.cpp:12:29: runtime error: signed integer overflow" "$t/out/00check.log"
ok grep -q "^tests/vg.Rout: ==12== ERROR SUMMARY: 15 errors" "$t/out/00check.log"
ok test "$(sed -n 's/^Status: //p' "$t/out/00check.log")" = OK
echo "reports.sh: all tests passed"
