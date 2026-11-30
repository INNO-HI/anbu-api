#!/usr/bin/env bash
# anbu-api 정기 배치 실행 스크립트 — systemd 타이머(anbu-*.timer)에서 호출된다.
# 운영 주기는 docs/운영매뉴얼.md "2. 일상 운영 (정기 배치)" 기준.
# 사용법: run_batch.sh <etl|pipeline|retention>
#   etl       : 매시 — 점등 구간 파생·장비 상태 이력·무신호 추론(SFR-002)
#   pipeline  : 일 1회 — 가명처리 재구축(SFR-004) 후 참여 대학 구독 발행(SFR-006, 실발행)
#   retention : 월 1회 — 보존 정책 적용
set -euo pipefail

APP_DIR=/home/inno-hi/anbu-api
JOB="${1:?사용법: run_batch.sh <etl|pipeline|retention>}"

cd "$APP_DIR"
set -a; . ./.env; set +a

case "$JOB" in
  etl)
    ./.venv/bin/python -m anbu_api.cli etl intervals
    ./.venv/bin/python -m anbu_api.cli etl status
    ./.venv/bin/python -m anbu_api.cli etl inactivity
    ;;
  pipeline)
    # 실발행 — 사전 점검이 필요하면 수동으로 `publish --dry-run`을 먼저 실행한다.
    ./.venv/bin/python -m anbu_api.cli pseudo-run
    ./.venv/bin/python -m anbu_api.cli publish
    ;;
  retention)
    ./.venv/bin/python -m anbu_api.cli etl retention
    ;;
  *)
    echo "알 수 없는 작업: $JOB (etl|pipeline|retention)" >&2
    exit 1
    ;;
esac
