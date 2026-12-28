#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/albummint-benchmark.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
swiftc -O -whole-module-optimization Sources/AlbumMintCore/{Models,Filters,FilterEngine,MapClusterer}.swift scripts/benchmark.swift -o "$tmp/benchmark"
"$tmp/benchmark"
