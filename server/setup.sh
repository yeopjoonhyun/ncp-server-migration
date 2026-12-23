#!/bin/bash
# 새 Ubuntu 24.04 서버에 Java, MySQL, 빈 DB, 앱 계정을 준비한다. 여러 번 실행해도 된다.
# 실행: ssh memo 'bash -s' < server/setup.sh
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a
apt-get update -qq
apt-get install -y -qq openjdk-21-jre-headless mysql-server >/dev/null

id memo >/dev/null 2>&1 || useradd --system --home-dir /opt/memo --shell /usr/sbin/nologin memo
install -d -o root -g root -m 755 /opt/memo

# 비밀번호는 서버에서 만들어 root만 읽는 파일에 둔다. 화면이나 Git에 남기지 않는다.
if [ ! -e /etc/memo-app.env ]; then
  (umask 077; cat > /etc/memo-app.env <<ENV
SPRING_PROFILES_ACTIVE=prod
SERVER_ADDRESS=127.0.0.1
DB_HOST=127.0.0.1
DB_NAME=memo
DB_USERNAME=memo
DB_PASSWORD=$(openssl rand -hex 16)
ENV
  )
fi
. /etc/memo-app.env
mysql <<SQL
CREATE DATABASE IF NOT EXISTS memo;
CREATE USER IF NOT EXISTS 'memo'@'localhost' IDENTIFIED BY '$DB_PASSWORD';
ALTER USER 'memo'@'localhost' IDENTIFIED BY '$DB_PASSWORD';
GRANT ALL ON memo.* TO 'memo'@'localhost';
SQL
echo "준비 완료"
