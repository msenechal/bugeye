#!/usr/bin/env bash
# `make guards` and CI's `linux` job: the bug-class guards, their self-test and the ownership self-test.
set -euo pipefail
cd "$(dirname "$0")/.."

scripts/guards.sh
scripts/test-guards.sh
scripts/test-ownership.sh
