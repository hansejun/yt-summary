#!/bin/zsh
# launchd가 주기적으로 실행하는 ytsum sync 래퍼.
# install_schedule.sh가 이 파일을 ~/.ytsum/bin/ 으로 복사해 그곳에서 실행한다.
#   - macOS 개인정보 보호로 백그라운드 작업은 ~/Desktop 에 접근할 수 없으므로
#     레포가 아닌 `uv tool install`로 설치한 ytsum(~/.local/bin/ytsum)을 쓴다.
#   - launchd는 PATH가 거의 비어 있으므로 ytsum·claude·aside 경로를 직접 지정한다.
#   - DB 연결 정보 등 비밀값은 ytsum이 ~/.ytsum/.env에서 직접 읽는다 (여기에 쓰지 않음).

set -u

LOG_DIR="$HOME/.ytsum/logs"
LOG_FILE="$LOG_DIR/sync.log"
MAX_LOG_BYTES=$((5 * 1024 * 1024))

export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
export LANG="ko_KR.UTF-8"
export LC_ALL="ko_KR.UTF-8"
# 비대화형 실행: 색상·진행 표시 없이 로그에 남긴다
export NO_COLOR=1
export TERM=dumb
export COLUMNS=120

mkdir -p "$LOG_DIR"

# 로그가 5MB를 넘으면 한 번 회전한다
if [[ -f "$LOG_FILE" ]] && (( $(stat -f%z "$LOG_FILE") > MAX_LOG_BYTES )); then
  mv -f "$LOG_FILE" "$LOG_FILE.1"
fi

{
  echo "===== $(date '+%Y-%m-%d %H:%M:%S') sync 시작 ====="
  cd "$HOME"
  ytsum sync
  code=$?
  echo "===== $(date '+%Y-%m-%d %H:%M:%S') sync 종료 (exit $code) ====="
  echo
  exit $code
} >>"$LOG_FILE" 2>&1
