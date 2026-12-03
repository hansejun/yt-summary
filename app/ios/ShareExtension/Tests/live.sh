#!/bin/bash
# ShareCore.swift 라이브 통합 테스트 (실행 중인 ytsum serve 필요, 토큰은 ~/.ytsum/config.json)
set -e
DIR="$(cd "$(dirname "$0")" && pwd)"
OUT="$(mktemp -d)/sharecore_live"
SRC="$(mktemp -d)"
cp "$DIR/live.swift" "$SRC/main.swift"
swiftc -o "$OUT" "$DIR/../ShareCore.swift" "$SRC/main.swift"
"$OUT"
