#!/bin/bash
# ShareCore.swift 로직 테스트 실행 (macOS swiftc 사용)
set -e
DIR="$(cd "$(dirname "$0")" && pwd)"
OUT="$(mktemp -d)/sharecore_tests"
swiftc -o "$OUT" "$DIR/../ShareCore.swift" "$DIR/main.swift"
"$OUT"
