#!/usr/bin/env python3
"""Compare CRAN's queues with the results already published.

  queues.py [queue...]

prints one tab-separated line for each thing to do.

  check   <queue>  <file>  <submitted>   a tarball without a result
  remove  <queue>  <directory>           a result whose tarball has left

A tarball that CRAN replaces under the same name has a new time in the
listing, so it is checked again. If a listing cannot be read, nothing is
printed for that queue, and its results stay.
"""
import html
import os
import re
import sys
import time
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
URL = os.environ.get("QUEUE_URL", "https://cran.r-project.org/incoming/special")
TARBALL = r"[A-Za-z][A-Za-z0-9.]*_[0-9][0-9.-]*\.tar\.gz"


def queues():
    with open(os.path.join(ROOT, "queues.tsv")) as f:
        return [l.split("\t")[0].strip() for l in f if l.strip() and not l.startswith("#")]


def read(url, tries=4):
    for n in range(tries):
        try:
            request = urllib.request.Request(url, headers={"User-Agent": "cran-special-checks"})
            with urllib.request.urlopen(request, timeout=30) as r:
                return r.read().decode("utf-8", "replace")
        except OSError as e:
            error = e
            if n + 1 < tries:
                time.sleep(5 * (n + 1))
    raise error


def listing(page, queue):
    """The tarballs in a listing, as {file: time}. None if it is another page."""
    if f"Index of /incoming/special/{queue}<" not in page:
        return None
    found = {}
    for row in page.split("<tr>"):
        name = re.search(r'href="([^"]+)"', row)
        when = re.search(r"\d{4}-\d\d-\d\d \d\d:\d\d", row)
        if name and re.fullmatch(TARBALL, html.unescape(name[1])):
            found[name[1]] = when[0].replace(" ", "T") if when else "unknown"
    return found


def published(queue):
    """The results in this repository, as {directory: time submitted}."""
    top = os.path.join(ROOT, ".incoming", queue)
    done = {}
    for d in sorted(os.listdir(top)) if os.path.isdir(top) else []:
        done[d] = None
        try:
            with open(os.path.join(top, d, "check.dcf")) as f:
                for line in f:
                    if line.startswith("Submitted: "):
                        done[d] = line.split(": ", 1)[1].strip()
        except OSError:
            pass
    return done


def todo(queue, files):
    done = published(queue)
    for f, when in sorted(files.items()):
        if done.get(f[: -len(".tar.gz")]) != when:
            yield "check", queue, f, when
    for d in done:
        if d + ".tar.gz" not in files:
            yield "remove", queue, d


if __name__ == "__main__":
    failed = False
    for q in sys.argv[1:] or queues():
        try:
            files = listing(read(f"{URL}/{q}/"), q)
        except OSError as e:
            files = None
            print(f"{q}: {e}", file=sys.stderr)
        if files is None:
            print(f"{q}: the listing could not be read, so this queue is left as it is", file=sys.stderr)
            failed = True
            continue
        for item in todo(q, files):
            print("\t".join(item))
    sys.exit(1 if failed else 0)
