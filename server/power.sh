#!/bin/bash
# 요금을 아끼려고 클라우드 서버를 쓸 때만 켠다. 정지해도 디스크와 공인 IP 요금은 나온다.
#   ./server/power.sh on | off | status   [서버 이름, 기본값 memo-linux]
set -euo pipefail
NAME=${2:-memo-linux}
cd ~/ncloud-cli
info() { # "번호 상태"
  ./ncloud vserver getServerInstanceList --regionCode KR --output json | python3 -c '
import json, sys
for s in json.load(sys.stdin)["getServerInstanceListResponse"]["serverInstanceList"]:
    if s["serverName"] == sys.argv[1]: print(s["serverInstanceNo"], s["serverInstanceStatusName"])' "$NAME"
}
read -r NO STATE < <(info) || { echo "$NAME 서버를 찾지 못했습니다."; exit 1; }
case ${1:-} in
  status) echo "$NAME: $STATE"; exit ;;
  on) CMD=startServerInstances WANT=running ;;
  off) CMD=stopServerInstances WANT=stopped ;;
  *) echo "사용법: $0 on | off | status [서버 이름]"; exit 2 ;;
esac
[ "$STATE" = "$WANT" ] && { echo "$NAME: 이미 $STATE"; exit; }
./ncloud vserver $CMD --regionCode KR --serverInstanceNoList "$NO" --output json | grep -q '"returnCode": "0"' || { echo "요청이 실패했습니다."; exit 1; }
for _ in $(seq 40); do
  sleep 5
  read -r _ STATE < <(info)
  [ "$STATE" = "$WANT" ] && { echo "$NAME: $STATE"; exit; }
done
echo "$NAME: 아직 $STATE 입니다. 잠시 뒤 status로 확인하세요."; exit 1
