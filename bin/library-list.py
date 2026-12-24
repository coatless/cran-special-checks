#!/usr/bin/env python3
"""List the CRAN packages that other packages need most often to be checked.

  library-list.py [how many, 400 by default]

A check needs the package's Depends, Imports, LinkingTo and Suggests, and
whatever those need in turn to load. The packages listed here are kept
installed for each container, so a check compiles only what is missing.
"""
import collections
import gzip
import re
import sys
import time
import urllib.request

MIRROR = "https://cloud.r-project.org"
# The check scripts load these two themselves.
ALWAYS = ["curl", "xml2"]


def read(url, tries=6):
    """The mirror answers "too many requests" now and then, so ask again."""
    for n in range(tries):
        try:
            request = urllib.request.Request(url, headers={"User-Agent": "cran-special-checks"})
            with urllib.request.urlopen(request, timeout=60) as r:
                return r.read()
        except OSError as e:
            if n + 1 == tries:
                raise
            print(f"{e}, trying again", file=sys.stderr)
            time.sleep(15 * (n + 1))


def packages():
    text = gzip.decompress(read(f"{MIRROR}/src/contrib/PACKAGES.gz")).decode("utf-8", "replace")
    for record in text.split("\n\n"):
        fields = dict(re.findall(r"^(\S+):\s*((?:.*)(?:\n[ \t].*)*)", record, re.M))
        if "Package" in fields and "/" not in fields.get("Path", ""):
            yield fields


def names(fields, *keys):
    text = ",".join(fields.get(k, "") for k in keys)
    return {re.split(r"[\s(]", p.strip())[0] for p in text.split(",") if p.strip()}


def closure(start, hard):
    seen, new = set(start), set(start)
    while new:
        new = set().union(*(hard[p] for p in new)) - seen
        seen |= new
    return seen


def main(n):
    db = {f["Package"]: f for f in packages()}
    hard = {p: names(f, "Depends", "Imports", "LinkingTo") & db.keys() for p, f in db.items()}
    count = collections.Counter()
    for p, f in db.items():
        count.update(closure(hard[p] | (names(f, "Suggests") & db.keys()), hard) - {p})
    top = [p for p, _ in sorted(count.items(), key=lambda x: (-x[1], x[0]))[:n]]
    return sorted(closure(set(top) | set(ALWAYS), hard))


if __name__ == "__main__":
    print("\n".join(main(int(sys.argv[1]) if len(sys.argv) > 1 else 400)))
