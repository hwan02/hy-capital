#!/bin/bash
# GitHub 예약(cron)이 매시를 자주 건너뛴다(12월: 하루 2~3번만 떴다).
# 이 맥의 launchd(local.hy-hourly)가 매시 41분에 이걸 불러 «매시 동기화»를 손으로 건다.
# 45분 안에 이미 돈 실행이 있으면(예약이 제때 떴으면) 건너뛴다. 맥이 꺼져 있으면 GitHub 예약이 받친다.
set -u
export PATH=/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin
REPO=hwan02/hy-capital
last=$(gh run list --repo "$REPO" --workflow hourly.yml -L1 --json createdAt -q '.[0].createdAt' 2>/dev/null)
if [ -n "$last" ]; then
  age=$(( $(date -u +%s) - $(date -u -j -f '%Y-%m-%dT%H:%M:%SZ' "$last" +%s) ))
  if [ "$age" -lt 2700 ]; then echo "$(date '+%F %T') 최근 실행 ${age}s 전 — 건너뜀"; exit 0; fi
fi
gh workflow run hourly.yml --repo "$REPO" && echo "$(date '+%F %T') 매시 동기화 걸음"
