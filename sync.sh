#!/bin/sh
# Make this copy match the published results. Results for packages that have
# left a queue disappear, and so does any local change.
set -e
cd "$(dirname "$0")"
git fetch --quiet origin main
git checkout --quiet --force -B main origin/main
git clean --quiet -ffdx
