#!/bin/sh
# ~/.ytsum/config.json의 intake_token을 공유 확장 빌드 설정(IntakeSecrets.xcconfig, gitignore)에 기록한다.
set -eu
DIR="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$DIR/ShareExtension/IntakeSecrets.xcconfig"
TOKEN=$(python3 -c 'import json,os;print(json.load(open(os.path.expanduser("~/.ytsum/config.json")))["intake_token"])')
umask 077
printf 'YTSUM_INTAKE_TOKEN = %s\n' "$TOKEN" > "$OUT"
echo "기록: $OUT"
