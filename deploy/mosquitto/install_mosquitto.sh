#!/usr/bin/env bash
# Mosquitto 운영 브로커 설치 스크립트 (Ubuntu 22.04, 서버에서 실행; 멱등).
# SFR-006 실동작: 계정 인증 + ACL + TLS(8883) + LE 인증서 자동 갱신 연동.
# 필요한 환경변수: SUDO_PW(sudo 비밀번호),
#                  MQTT_PUBLISHER_PW(anbu_publisher 브로커 비밀번호 — .env MQTT_PASSWORD와 동일 값)
set -euo pipefail

APP_DIR=/home/inno-hi/anbu-api
: "${SUDO_PW:?SUDO_PW 환경변수가 필요합니다(sudo 비밀번호)}"
: "${MQTT_PUBLISHER_PW:?MQTT_PUBLISHER_PW 환경변수가 필요합니다(anbu_publisher 브로커 비밀번호)}"

sudo_do() { echo "$SUDO_PW" | sudo -S -p '' "$@"; }

echo "### 1. mosquitto 패키지 설치"
sudo_do apt-get update -qq
sudo_do DEBIAN_FRONTEND=noninteractive apt-get install -y -qq \
    mosquitto mosquitto-clients >/dev/null

echo "### 2. LE 인증서 복사(/etc/mosquitto/certs)"
sudo_do mkdir -p /etc/mosquitto/certs
sudo_do bash "$APP_DIR/deploy/mosquitto/copy-certs.sh"

echo "### 3. 브로커 설정 설치(conf.d/anbu.conf)"
sudo_do cp "$APP_DIR/deploy/mosquitto/anbu-mosquitto.conf" /etc/mosquitto/conf.d/anbu.conf

echo "### 4. ACL 파일(없으면 발행 계정만 담긴 최소본 생성)"
if ! sudo_do test -f /etc/mosquitto/acl; then
  ACL_TMP=$(mktemp)
  cat > "$ACL_TMP" <<'EOF'
# 최소 ACL(설치 시 생성) — 구독 등록 후 `anbu gen-acl`로 재생성해 교체할 것
user anbu_publisher
topic readwrite anbu/#
EOF
  sudo_do cp "$ACL_TMP" /etc/mosquitto/acl
  rm -f "$ACL_TMP"
  echo "/etc/mosquitto/acl 최소본 생성"
else
  echo "/etc/mosquitto/acl 기존 파일 유지"
fi
sudo_do chown mosquitto:mosquitto /etc/mosquitto/acl
sudo_do chmod 640 /etc/mosquitto/acl

echo "### 5. 발행 계정(anbu_publisher) 등록"
# -c 는 파일을 새로 만들며 기존 계정을 지우므로 passwd 파일이 없을 때(최초)만 사용
if ! sudo_do test -f /etc/mosquitto/passwd; then
  sudo_do mosquitto_passwd -c -b /etc/mosquitto/passwd anbu_publisher "$MQTT_PUBLISHER_PW"
  echo "/etc/mosquitto/passwd 생성 + anbu_publisher 등록"
else
  sudo_do mosquitto_passwd -b /etc/mosquitto/passwd anbu_publisher "$MQTT_PUBLISHER_PW"
  echo "기존 passwd 유지 + anbu_publisher 비밀번호 갱신"
fi
sudo_do chown mosquitto:mosquitto /etc/mosquitto/passwd
sudo_do chmod 640 /etc/mosquitto/passwd

echo "### 6. certbot 갱신 deploy hook 설치(갱신 시 인증서 자동 재복사)"
sudo_do mkdir -p /etc/letsencrypt/renewal-hooks/deploy
sudo_do cp "$APP_DIR/deploy/mosquitto/copy-certs.sh" \
    /etc/letsencrypt/renewal-hooks/deploy/anbu-mosquitto-certs.sh
sudo_do chmod 755 /etc/letsencrypt/renewal-hooks/deploy/anbu-mosquitto-certs.sh

echo "### 7. certbot 자동 갱신 타이머(venv certbot) 설치"
# apt certbot은 깨져 있으므로 기본 certbot.timer는 비활성화(없으면 무시)
sudo_do systemctl disable --now certbot.timer 2>/dev/null || true
sudo_do cp "$APP_DIR/deploy/systemd/certbot-renew.service" /etc/systemd/system/certbot-renew.service
sudo_do cp "$APP_DIR/deploy/systemd/certbot-renew.timer" /etc/systemd/system/certbot-renew.timer
sudo_do systemctl daemon-reload
sudo_do systemctl enable --now certbot-renew.timer

echo "### 8. mosquitto 기동"
sudo_do systemctl enable mosquitto
sudo_do systemctl restart mosquitto
sleep 2
sudo_do systemctl --no-pager --full status mosquitto | head -5 || true

echo "### 9. 리스닝 확인"
if ss -ltn | grep -q "127.0.0.1:1883"; then
  echo "1883(127.0.0.1, 내부 발행용) 리스닝 확인"
else
  echo "경고: 1883(127.0.0.1) 리스닝 미확인 — journalctl -u mosquitto 점검 필요" >&2
fi
if ss -ltn | grep -q ":8883"; then
  echo "8883(TLS, 참여 대학 수신용) 리스닝 확인"
else
  echo "경고: 8883 리스닝 미확인 — 인증서/설정 점검 필요" >&2
fi
echo "### mosquitto 설치 완료"
