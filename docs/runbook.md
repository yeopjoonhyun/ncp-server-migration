# 작업 안내서: 메모 서버 점검과 복구

메모 서버에 문제가 생겼을 때 따라 하는 순서입니다. 가정한 상황의 개인 실습용입니다.

명령은 관리자 맥북의 프로젝트 폴더에서 실행합니다. `ssh memo`는 미리 등록한 접속 설정이며, 허용된 IP에서만 접속됩니다.

## 지킬 것

- 고치기 전에 상태와 로그를 먼저 남깁니다.
- 원인을 모르면 재부팅하거나 파일을 지우지 않습니다.
- `/var/lib/mysql` 안의 파일은 지우지 않습니다. 메모가 저장된 곳입니다.
- 비밀번호는 문서나 메신저에 적지 않습니다.

## 1. 상태 확인

```bash
./server/power.sh status
ssh memo 'systemctl is-active memo-app mysql'
ssh memo 'curl -s -o /dev/null -m 5 -w "%{http_code}\n" localhost:8080/api/notes'
ssh memo 'df -h /'
```

위에서부터 서버 전원, 앱과 MySQL, 메모 조회, 저장 공간을 봅니다. 정상이면 `running`, `active` 두 줄, `200`이 나오고 저장 공간에 여유가 있습니다.

## 2. 증상으로 원인 찾기

| 확인 결과 | 의심할 원인 | 갈 곳 |
|---|---|---|
| 서버가 `stopped` | 서버가 꺼짐 | 3-1 |
| `ssh memo`가 응답 없음 | 내 IP가 바뀌어 ACG가 막음 | 3-2 |
| `memo-app`이 `active`가 아님 | 앱이 멈춤 | 3-3 |
| `mysql`이 `active`가 아님 | DB가 멈춤 | 3-4 |
| 둘 다 `active`인데 조회가 `000`이나 `500` | 앱과 DB 사이가 막힘 | 3-5 |
| 저장이 실패하고 저장 공간이 `100%` | 디스크 부족 | 3-6 |

## 3. 복구

### 3-1. 서버가 꺼짐

```bash
./server/power.sh on
```

켜지면 요금이 나옵니다. 앱과 MySQL은 자동으로 켜집니다.

### 3-2. 접속이 막힘

```bash
curl https://checkip.amazonaws.com
```

나온 IP가 ACG의 22번 허용 주소와 다르면, ACG 규칙을 새 IP 하나(`/32`)로 바꿉니다. `0.0.0.0/0`으로 열지 않습니다.

### 3-3. 앱이 멈춤

갑자기 종료된 앱은 5초 뒤 자동으로 다시 켜집니다. 30초를 기다려도 그대로면 로그를 보고 켭니다.

```bash
ssh memo 'sudo journalctl -u memo-app -n 50 --no-pager'
ssh memo 'sudo systemctl start memo-app'
```

### 3-4. DB가 멈춤

```bash
ssh memo 'sudo tail -20 /var/log/mysql/error.log'
ssh memo 'df -h /'
ssh memo 'sudo systemctl start mysql'
```

저장 공간이 가득 찼다면 3-6을 먼저 합니다. 앱은 다시 켜지 않아도 됩니다. 실습에서는 DB를 켜고 약 6초 뒤 조회가 정상으로 돌아왔습니다.

### 3-5. 앱과 DB 사이가 막힘

```bash
ssh memo 'nc -zv -w 4 127.0.0.1 3306'
ssh memo 'sudo iptables -S'
```

`timed out`이 나오고 3306번을 막는 `DROP` 규칙이 있으면, 누가 왜 넣었는지 확인한 뒤 그 규칙만 지웁니다. 아래는 실습에서 넣은 규칙을 지우는 예입니다.

```bash
ssh memo 'sudo iptables -D OUTPUT -o lo -p tcp --dport 3306 -j DROP'
```

### 3-6. 디스크 부족

```bash
ssh memo 'sudo journalctl -u disk-check -p warning -n 5 --no-pager'
ssh memo 'sudo find / -xdev -type f -size +1G -exec ls -lh {} +'
```

첫 줄은 저장 공간이 80% 이상일 때 남은 경고를, 둘째 줄은 1GB가 넘는 파일을 보여 줍니다.

큰 파일을 찾으면 무엇에 쓰는 파일인지 먼저 확인합니다. 지워도 되는 파일만 지우고, 모르는 파일이면 담당자에게 묻습니다.

공간을 비워도 저장은 바로 되지 않을 수 있습니다. MySQL이 60초마다 다시 시도하기 때문입니다. 실습에서는 약 34초가 걸렸습니다. **MySQL을 바로 재시작하지 말고 1분을 먼저 기다립니다.**

## 4. 복구 확인

1번의 상태 확인을 다시 하고, 메모 개수를 봅니다.

```bash
ssh memo 'sudo mysql -N -e "select count(*) from memo.note"'
```

장애 중에 저장한 메모가 중복됐는지도 확인합니다. 실패로 보인 요청이 나중에 저장될 수 있습니다.

발생 시각, 증상, 원인, 조치, 복구 시각을 기록합니다.

## 5. 작업 전 백업

```bash
FILE=office/memo-$(date +%Y%m%d-%H%M%S).sql
ssh memo 'sudo mysqldump --single-transaction --no-tablespaces memo' > "$FILE"
chmod 600 "$FILE"
tail -1 "$FILE"
```

`chmod 600`은 나만 읽을 수 있게 합니다. 마지막 줄에 `Dump completed`가 있어야 끝까지 받은 것입니다. `.sql` 파일은 Git에 올라가지 않습니다.

## 6. Windows 웹 서버가 밖에서 안 열릴 때

서버 안의 PowerShell에서 확인합니다.

```powershell
Get-Service W3SVC
(Invoke-WebRequest http://localhost -UseBasicParsing).StatusCode
Get-NetFirewallRule -Name "IIS-WebServerRole-HTTP-In-TCP" | Select-Object Enabled, Action
```

서버 안에서 `200`인데 밖에서 안 되면 Windows 방화벽과 ACG의 80번 규칙을 모두 확인합니다. 방화벽을 켤 때는 원격 접속(3389번) 허용 규칙을 먼저 확인합니다.
