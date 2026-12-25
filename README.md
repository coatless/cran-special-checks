# cran-special-checks

Checks packages in [CRAN's queues for additional checks][queues] and keeps the
logs here. This is still being tried out.

```sh
git clone https://github.com/coatless/cran-special-checks
cd cran-special-checks
./sync.sh
```

Run `./sync.sh` again for the newest results. They are in
`.incoming/<queue>/<package>_<version>/`, laid out as in the
[linux-arm64 checks][arm64], and the containers come from
[docker-r-check][images]. If a sanitizer or valgrind reports an error, the output
with the report is there too.

Licensed under GPL (>= 2), as R is.

[queues]: https://cran.r-project.org/incoming/special/
[arm64]: https://github.com/r-devel/linux-arm64-checks
[images]: https://github.com/coatless/docker-r-check
