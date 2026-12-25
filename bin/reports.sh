#!/bin/bash
# Keep the output in which a sanitizer or valgrind reported an error.
#
#   reports.sh <package.Rcheck> <output directory>
#
# R CMD check says OK when the examples and tests ran to their end, whatever
# was reported on the way. The files go to <output directory>/reports, the
# end of the check log names them, and check.dcf lists them.
set -euo pipefail
rcheck="$1"; out="$2"
report='(:[0-9]+|<unknown>): runtime error: |(ERROR|WARNING): [A-Za-z]+Sanitizer|==[0-9]+== ERROR SUMMARY: [1-9]'

first() { grep -a -m 1 -E "$report" "$1" | cut -c1-300 | iconv -c -f UTF-8 -t UTF-8 || true; }

names=(); lines=()
line="$(first "$out/install.log")"
[ -z "$line" ] || { names+=(install.log); lines+=("install.log: $line"); }
while IFS= read -r -d '' file; do
    line="$(first "$file")"
    [ -n "$line" ] || continue
    # The package chose these names.
    name="$(basename "$file" | tr -c 'A-Za-z0-9._\n-' _ | sed 's/^[.-]/_/')"
    [ "$(dirname "$file")" = "$rcheck" ] || name="tests/$name"
    mkdir -p "$(dirname "$out/reports/$name")"
    tail -c 5000000 "$file" >"$out/reports/$name"
    names+=("$name"); lines+=("$name: $line")
done < <({
    find "$rcheck" -maxdepth 1 -type f \( -name '*-Ex.Rout' -o -name '*-Ex.Rout.fail' -o -name build_vignettes.log \) -print0
    find "$rcheck" -mindepth 2 -maxdepth 2 -type f -path "$rcheck/tests*" \( -name '*.Rout' -o -name '*.Rout.fail' \) -print0
} | sort -z)

[ ${#names[@]} -gt 0 ] || exit 0
{
    printf '\n** A sanitizer or valgrind reported errors in these files, which are next to this log. The first line of each: **\n'
    printf '%s\n' "${lines[@]}"
} >>"$out/00check.log"
echo "Reports: ${names[*]}" >>"$out/check.dcf"
