#!/bin/bash
# 지어낸 연습용 메모 100개를 앱을 통해 넣는다. 이미 메모가 있으면 아무것도 하지 않는다.
set -euo pipefail
URL=${1:-http://127.0.0.1:8080}/api/notes
count() { curl -fsS "$URL" | python3 -c 'import json,sys; print(len(json.load(sys.stdin)))'; }
n=$(count)
[ "$n" -eq 0 ] || { echo "이미 메모가 ${n}개 있어 넣지 않았습니다."; exit 1; }
cats=(회의 업무 장보기 공부 아이디어)
for i in $(seq 1 100); do
  curl -fsS -o /dev/null -H 'Content-Type: application/json' "$URL" \
    -d "{\"title\":\"연습 메모 $i\",\"category\":\"${cats[$((i % 5))]}\",\"content\":\"이전 실습용으로 지어낸 내용 $i ✅\"}"
done
echo "메모 $(count)개"
