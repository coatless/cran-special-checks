#!/usr/bin/env python3
"""Tests for bin/queues.py, without the network."""
import importlib.util
import os
import tempfile

here = os.path.dirname(os.path.abspath(__file__))
found = importlib.util.spec_from_file_location("queues", os.path.join(here, "..", "bin", "queues.py"))
q = importlib.util.module_from_spec(found)
found.loader.exec_module(q)

ROW = '<tr><td></td><td><a href="{0}">{0}</a></td><td align="right">{1}  </td><td>9K</td></tr>\n'
PAGE = "<h1>Index of /incoming/special/noLD</h1>\n" + "".join(
    ROW.format(*r) for r in [("a.b_1.0-2.tar.gz", "2026-12-20 10:01"), ("cc_0.1.tar.gz", "2026-12-21 08:00"),
                             ("notes.txt", "2026-12-21 08:00"), ("x;y_1.tar.gz", "2026-12-21 08:00")])

files = q.listing(PAGE, "noLD")
assert files == {"a.b_1.0-2.tar.gz": "2026-12-20T10:01", "cc_0.1.tar.gz": "2026-12-21T08:00"}, files
assert q.listing("<h1>Index of /incoming/special/noLD</h1>", "noLD") == {}
assert q.listing("<h1>503 Service Unavailable</h1>", "noLD") is None
assert q.listing(PAGE, "LTO") is None

with tempfile.TemporaryDirectory() as root:
    q.ROOT = root

    def result(name, submitted):
        d = os.path.join(root, ".incoming", "noLD", name)
        os.makedirs(d)
        with open(os.path.join(d, "check.dcf"), "w") as f:
            f.write(f"Package: x\nSubmitted: {submitted}\nStatus: OK\n")

    both = [("check", "noLD", "a.b_1.0-2.tar.gz", "2026-12-20T10:01"), ("check", "noLD", "cc_0.1.tar.gz", "2026-12-21T08:00")]
    assert list(q.todo("noLD", files)) == both
    result("a.b_1.0-2", "2026-12-20T10:01")  # done
    result("cc_0.1", "2026-12-19T00:00")  # replaced at CRAN since
    result("gone_2.0", "2026-12-01T00:00")  # left the queue
    assert list(q.todo("noLD", files)) == [both[1], ("remove", "noLD", "gone_2.0")]
print("queues.py: all tests passed")
