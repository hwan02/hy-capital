// 물건 상태 — 공주가 1억 이하·경매 찾기·경공매 달력이 같이 쓰는 한 벌.
//
// 왜 (2026-12-17 사용자: «어디는 추적이 있는데 어디는 없고 하나로 통일해 상태는 그리고 공용으로다가 적용되게»)
//   찾기는 입찰예정·관심·패스, 달력은 관심·임장·입찰예정·추적·패스로 따로 놀았고 색도 달랐다.
//   여기 하나만 고치면 세 화면이 같이 바뀐다. DB 허용값은 0100_auction_marks_status.sql,
//   매일 달력 채우기는 scripts/sync_auction_market.py step_calendar 의 WATCH 와 맞춘다.
import 'package:flutter/painting.dart' show Color;

import '../theme/app_theme.dart';

/// 상태 → 색. 순서가 곧 칩 순서다.
const kMarkStatuses = <String, Color>{
  '관심': AppColors.sky,
  '임장': AppColors.gold,
  '입찰예정': AppColors.primary,
  // 이번 회차는 넘기고 유찰되면 다음 회차에 본다(2026-12-16 사용자). 달력 뒤 회차 칸에도 이어진다.
  '추적': AppColors.violet,
  '패스': AppColors.textFaint,
};

const kTrackStatus = '추적';
const kPassStatus = '패스';

/// 상태 색. 모르는 값은 흐린 글자색.
Color markColor(String? s) => kMarkStatuses[s] ?? AppColors.textSecondary;
