#!/bin/bash
# ShareCore.swift 라이브 통합 테스트 (배포된 intake 함수 필요, 토큰은 ~/.ytsum/config.json의 intake_token)
set -e
DIR="$(cd "$(dirname "$0")" && pwd)"
OUT="$(mktemp -d)/sharecore_live"
SRC="$(mktemp -d)"
cp "$DIR/live.swift" "$SRC/main.swift"
swiftc -o "$OUT" "$DIR/../ShareCore.swift" "$SRC/main.swift"
"$OUT"
