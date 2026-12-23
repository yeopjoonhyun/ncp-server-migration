#!/bin/bash
# 맥북(사무실 서버)의 메모를 클라우드 서버로 옮기고, 데이터 비교 결과와 멈춘 시간을 기록한다.
#   ./server/migrate.sh check   준비 상태만 확인 (아무것도 바꾸지 않음)
#   ./server/migrate.sh run     실제 이전
# 원본 데이터는 지우지 않는다. 중간에 실패하면 맥북 앱을 다시 켠다.
set -euo pipefail
cd "$(dirname "$0")/.."
export DOCKER_HOST="unix://$HOME/.colima/default/docker.sock"
MODE=${1:-}
[ "$MODE" = check ] || [ "$MODE" = run ] || { echo "사용법: $0 check | run"; exit 2; }

ROWS="SELECT id, title, category, content, created_at FROM note ORDER BY id"
cloud() { ssh -o BatchMode=yes -o ConnectTimeout=10 memo "$@"; }
office_sql() { docker exec -i memo-office-db sh -c 'MYSQL_PWD=$MYSQL_PASSWORD mysql --default-character-set=utf8mb4 -h127.0.0.1 -u$MYSQL_USER -N $MYSQL_DATABASE'; }
cloud_sql() { cloud '. /etc/memo-app.env; MYSQL_PWD=$DB_PASSWORD mysql --default-character-set=utf8mb4 -h127.0.0.1 -u$DB_USERNAME -N $DB_NAME'; }
# "개수 지문": 모든 메모의 모든 칸을 합쳐 만든 지문이라, 한 글자만 달라도 값이 바뀐다.
summary() { local rows; rows=$("$1" <<<"$ROWS"); echo "$(grep -c . <<<"$rows") $(shasum -a 256 <<<"$rows" | cut -c1-16)"; }
now() { python3 -c 'import time; print(time.time())'; }
since() { python3 -c "import time; print(f'{time.time()-$1:.1f}')"; }
fail() { echo "중단: $*" >&2; exit 1; }

echo "[1/6] 준비 확인"
PID=$(cat office/app.pid 2>/dev/null) || fail "맥북 앱이 꺼져 있습니다. ./office/start.sh를 먼저 실행하세요."
ps -p "$PID" -o command= | grep -q saa-notes || fail "맥북 앱이 꺼져 있습니다. ./office/start.sh를 먼저 실행하세요."
cloud 'command -v curl >/dev/null && test -r /opt/memo/app.jar && ! systemctl -q is-active memo-app' || fail "서버 준비가 안 됐거나 서버 앱이 이미 켜져 있습니다."
TABLES=$(cloud_sql <<<"SHOW TABLES")
[ -z "$TABLES" ] || fail "서버 DB에 이미 테이블이 있습니다. 덮어쓰지 않고 멈춥니다."
echo "      맥북 메모: $(summary office_sql) (개수, 지문)"
[ "$MODE" = run ] || { echo "준비 완료. 아무것도 바꾸지 않았습니다."; exit 0; }

DONE=
rollback() {
  [ -z "$DONE" ] || return 0
  echo "이전에 실패해 맥북 앱을 다시 켭니다. 원본 데이터는 그대로입니다." >&2
  cloud 'systemctl disable --now memo-app' >/dev/null 2>&1 || true
  ./office/start.sh </dev/null >&2 || echo "맥북 앱도 켜지지 않았습니다. ./office/start.sh를 직접 실행하세요." >&2
}
trap rollback EXIT
trap 'exit 130' INT TERM

echo "[2/6] 맥북 앱 멈추기 (멈춘 시간 재기 시작)"
START=$(now)
kill "$PID"
for _ in $(seq 60); do kill -0 "$PID" 2>/dev/null || break; sleep 0.5; done
! kill -0 "$PID" 2>/dev/null || fail "맥북 앱이 멈추지 않습니다."
BEFORE=$(summary office_sql)

echo "[3/6] 데이터를 파일로 내보내기"
DUMP=office/memo-$(date +%Y%m%d-%H%M%S).sql
(umask 077; docker exec memo-office-db sh -c 'MYSQL_PWD=$MYSQL_PASSWORD mysqldump --default-character-set=utf8mb4 --single-transaction --no-tablespaces -h127.0.0.1 -u$MYSQL_USER $MYSQL_DATABASE' > "$DUMP")
tail -1 "$DUMP" | grep -q 'Dump completed' || fail "내보낸 파일이 끝까지 저장되지 않았습니다."

echo "[4/6] 서버 DB에 넣기"
cloud_sql < "$DUMP"

echo "[5/6] 데이터 비교"
AFTER=$(summary cloud_sql)
echo "      이전 전: $BEFORE"
echo "      이전 후: $AFTER"
[ "$BEFORE" = "$AFTER" ] || fail "이전 전후 데이터가 다릅니다."

echo "[6/6] 서버 앱 켜기"
cloud 'systemctl enable --now memo-app 2>/dev/null; for i in $(seq 120); do curl -fsS http://127.0.0.1:8080/actuator/health >/dev/null 2>&1 && exit 0; sleep 0.5; done; exit 1' || fail "서버 앱이 60초 안에 켜지지 않았습니다. ssh memo journalctl -u memo-app 로 확인하세요."
DOWN=$(since "$START")
DONE=1

LOG=server/migration-log.md
[ -e "$LOG" ] || printf '# 이전 기록\n\n멈춘 시간은 맥북 앱에 종료 신호를 보낸 때부터 서버 앱의 상태 확인이 처음 성공한 때까지입니다. 지문은 모든 메모 내용의 SHA-256 앞 16자리입니다.\n\n| 날짜 | 이전 전 (개수, 지문) | 이전 후 (개수, 지문) | 멈춘 시간 |\n|---|---|---|---|\n' > "$LOG"
echo "| $(date '+%Y-%m-%d %H:%M') | $BEFORE | $AFTER | ${DOWN}초 |" >> "$LOG"
echo "이전 성공. 멈춘 시간: ${DOWN}초 (기록: $LOG)"
