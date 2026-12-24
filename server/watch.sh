#!/bin/bash
# 메모 앱의 상태가 바뀔 때마다 시각과 직전 상태가 이어진 시간을 보여 준다. 끝내기: Ctrl+C (10분 뒤 자동 종료)
#   ./server/watch.sh
# 서버 안에서 약 0.5초마다 메모 목록을 요청한다. 200은 정상, 000은 응답 없음, 5xx는 앱 안의 오류다.
ssh -t -o ConnectTimeout=5 memo '
URL=http://127.0.0.1:8080/api/notes
prev= since=$(date +%s%N) end=$((SECONDS + 600))
while [ $SECONDS -lt $end ]; do
  now=$(date +%s%N)
  code=$(curl -s -o /dev/null -m 3 -w "%{http_code}" $URL)
  if [ "$code" != "$prev" ]; then
    [ -n "$prev" ] && took=$(( (now - since) / 100000000 )) && echo "   └ $prev 상태로 $((took / 10)).$((took % 10))초"
    echo "$(date -d @$((now / 1000000000)) "+%F %T")  $code"
    prev=$code since=$now
  fi
  sleep 0.5
done'
