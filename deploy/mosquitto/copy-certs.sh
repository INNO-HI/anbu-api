#!/usr/bin/env bash
# Let's Encrypt 인증서를 Mosquitto용으로 복사하는 스크립트(루트로 실행 전제).
# - mosquitto 프로세스는 루트 소유 /etc/letsencrypt/live/ 를 직접 읽을 수 없어
#   /etc/mosquitto/certs/ 복사본(mosquitto 소유, 640)을 사용한다.
# - install_mosquitto.sh 가 certbot deploy hook
#   (/etc/letsencrypt/renewal-hooks/deploy/)으로도 설치하므로 갱신 때마다 자동 실행된다.
set -euo pipefail

DOMAIN=dashddokddok.safe-hi.xyz
LIVE_DIR=/etc/letsencrypt/live/${DOMAIN}
CERT_DIR=/etc/mosquitto/certs

# certbot deploy hook으로 호출된 경우: 다른 도메인 갱신이면 건너뜀
if [ -n "${RENEWED_LINEAGE:-}" ] && [ "$(basename "$RENEWED_LINEAGE")" != "$DOMAIN" ]; then
  exit 0
fi

if [ ! -f "${LIVE_DIR}/fullchain.pem" ] || [ ! -f "${LIVE_DIR}/privkey.pem" ]; then
  echo "오류: Let's Encrypt 인증서가 없습니다: ${LIVE_DIR}" >&2
  exit 1
fi

mkdir -p "$CERT_DIR"
# -L: live/ 는 archive/ 로의 심볼릭 링크이므로 실파일로 복사
cp -L "${LIVE_DIR}/fullchain.pem" "${CERT_DIR}/fullchain.pem"
cp -L "${LIVE_DIR}/privkey.pem" "${CERT_DIR}/privkey.pem"
chown mosquitto:mosquitto "${CERT_DIR}/fullchain.pem" "${CERT_DIR}/privkey.pem"
chmod 640 "${CERT_DIR}/fullchain.pem" "${CERT_DIR}/privkey.pem"

# 새 인증서 반영 — mosquitto 미설치/미기동이면 무시
systemctl restart mosquitto 2>/dev/null || true
echo "mosquitto 인증서 복사 완료: ${CERT_DIR}"
