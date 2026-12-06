#!/usr/bin/env bash
# `make lint` (scripts/format.sh lint) and `make format` (scripts/format.sh format) with `.swift-format`.
set -euo pipefail
cd "$(dirname "$0")/.."

paths=(Package.swift Sources Tests)
case "${1:-}" in
lint) exec swift format lint --strict --recursive --parallel "${paths[@]}" ;;
format) exec swift format format --in-place --recursive --parallel "${paths[@]}" ;;
*)
    echo "usage: scripts/format.sh lint|format" >&2
    exit 2
    ;;
esac
