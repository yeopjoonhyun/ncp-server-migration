#!/bin/bash
# 맥북을 "사무실 서버"로 켠다: MySQL(Docker) + 메모 앱(Java). 여러 번 실행해도 된다.
set -euo pipefail
cd "$(dirname "$0")/.."
set -a; . ./.env; set +a
export DOCKER_HOST="unix://$HOME/.colima/default/docker.sock"
DB=memo-office-db

if docker container inspect $DB >/dev/null 2>&1; then
  docker start $DB >/dev/null
else
  # 클라우드 서버(Ubuntu 24.04)에 설치될 MySQL과 같은 버전. 맥북 안에서만 접속할 수 있다.
  # 맥북에 원래 있던 MySQL이 3306을 쓰므로 3307로 연다.
  export MYSQL_DATABASE=$DB_NAME MYSQL_USER=$DB_USERNAME MYSQL_PASSWORD=$DB_PASSWORD MYSQL_ROOT_PASSWORD=$DB_ROOT_PASSWORD
  docker run -d --name $DB -p 127.0.0.1:3307:3306 -v memo-office-data:/var/lib/mysql -e TZ=Asia/Seoul \
    -e MYSQL_DATABASE -e MYSQL_USER -e MYSQL_PASSWORD -e MYSQL_ROOT_PASSWORD mysql:8.0.46 >/dev/null
fi
# 첫 실행의 임시 서버는 TCP를 열지 않으므로 127.0.0.1로 확인해야 준비 완료를 정확히 안다.
for _ in $(seq 60); do
  docker exec $DB sh -c 'MYSQL_PWD=$MYSQL_PASSWORD mysql -h127.0.0.1 -u$MYSQL_USER -e "SELECT 1" $MYSQL_DATABASE' >/dev/null 2>&1 && ready=1 && break
  sleep 1
done
[ "${ready:-}" ] || { echo "MySQL이 켜지지 않았습니다: docker logs $DB"; exit 1; }

if ! curl -fsS http://127.0.0.1:8080/actuator/health >/dev/null 2>&1; then
  SPRING_DATASOURCE_URL="jdbc:mysql://127.0.0.1:3307/$DB_NAME" SPRING_PROFILES_ACTIVE=prod SERVER_ADDRESS=127.0.0.1 nohup java -jar app/build/libs/saa-notes-0.0.2.jar > office/app.log 2>&1 &
  echo $! > office/app.pid
fi
for _ in $(seq 40); do
  curl -fsS http://127.0.0.1:8080/actuator/health 2>/dev/null && echo && exit 0
  kill -0 "$(cat office/app.pid)" 2>/dev/null || break
  sleep 1
done
echo "앱이 켜지지 않았습니다: office/app.log 확인"; exit 1
