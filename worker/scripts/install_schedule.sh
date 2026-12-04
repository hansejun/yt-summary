#!/bin/zsh
# ytsum sync를 launchd로 주기 실행하도록 등록한다.
#   사용: worker/scripts/install_schedule.sh [간격(분), 기본 120]
#   해제: worker/scripts/install_schedule.sh --uninstall
# 로그: ~/.ytsum/logs/sync.log
#
# macOS 개인정보 보호 때문에 백그라운드 작업은 ~/Desktop 의 레포를 읽을 수 없다.
# 그래서 worker를 `uv tool install`로 복사 설치하고(~/.local/bin/ytsum),
# 실행 스크립트도 ~/.ytsum/bin/ 으로 복사해 그것을 실행한다.
# → worker 코드를 고친 뒤에는 이 스크립트를 다시 실행해야 예약 실행에 반영된다.

set -eu

LABEL="com.hansejun.ytsum.sync"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
SRC_SCRIPT="${0:A:h}/scheduled_sync.sh"
WORKER_DIR="${0:A:h:h}"
SCRIPT="$HOME/.ytsum/bin/scheduled_sync.sh"
DOMAIN="gui/$(id -u)"

if [[ "${1:-}" == "--uninstall" ]]; then
  launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
  rm -f "$PLIST" "$HOME/.ytsum/bin/scheduled_sync.sh"
  echo "해제했습니다: $LABEL"
  exit 0
fi

MINUTES="${1:-120}"
if ! [[ "$MINUTES" == <-> ]] || (( MINUTES < 10 )); then
  echo "간격은 10분 이상의 정수(분)로 지정하세요." >&2
  exit 1
fi
INTERVAL=$((MINUTES * 60))

mkdir -p "$HOME/Library/LaunchAgents" "$HOME/.ytsum/logs" "$HOME/.ytsum/bin"

# 최신 worker 코드를 설치하고 실행 스크립트를 복사한다
uv tool install --reinstall --quiet "$WORKER_DIR"
install -m 755 "$SRC_SCRIPT" "$SCRIPT"

cat >"$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/zsh</string>
    <string>$SCRIPT</string>
  </array>
  <!-- ${MINUTES}분마다 실행. 잠자기 중 놓친 실행은 깨어난 뒤 한 번만 실행된다. -->
  <key>StartInterval</key>
  <integer>$INTERVAL</integer>
  <key>RunAtLoad</key>
  <false/>
  <key>StandardOutPath</key>
  <string>$HOME/.ytsum/logs/launchd.out.log</string>
  <key>StandardErrorPath</key>
  <string>$HOME/.ytsum/logs/launchd.err.log</string>
</dict>
</plist>
EOF

plutil -lint "$PLIST" >/dev/null
launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
launchctl bootstrap "$DOMAIN" "$PLIST"
echo "등록했습니다: $LABEL (${MINUTES}분마다)"
echo "지금 한 번 실행: launchctl kickstart $DOMAIN/$LABEL"
echo "로그: ~/.ytsum/logs/sync.log"
