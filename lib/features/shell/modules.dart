import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// 앱 기본 모듈 정의 (기획서 순서).
class ModuleDef {
  final String path;
  final String label;
  final IconData icon;
  final Color color;

  /// 처음엔 메뉴에서 숨긴다. 사이드바 「메뉴 보이기·숨기기」로 켜고 끈다
  /// (nav_visibility.dart). 주소(라우트)는 늘 살아 있다.
  final bool hidden;
  const ModuleDef(this.path, this.label, this.icon, this.color,
      {this.hidden = false});
}

const kModules = <ModuleDef>[
  ModuleDef('/dashboard', 'Dashboard', Icons.dashboard_rounded, AppColors.primary),
  // 해외 신문·경제 매체 주요 기사 한국어 요약 + 공포탐욕·DXY·브렌트유(2026-12-22).
  ModuleDef('/news', '신문', Icons.newspaper_rounded, Color(0xFFF97316)),
  ModuleDef('/money', '자금 흐름', Icons.swap_horiz_rounded, AppColors.gold),
  // 월급·토지는 지금 안 쓴다 — 메뉴에서만 숨긴다(2026-10-31).
  ModuleDef('/salary', '월급', Icons.payments_rounded, AppColors.primary,
      hidden: true),
  ModuleDef('/airbnb', '에비', Icons.house_rounded, AppColors.sky),
  // 옛 Shorts — Shorts·체험단·블로그를 한 메뉴에(2026-12-09). 주소는 그대로.
  // 색은 화면 안 탭과 같은 네이버 초록(shorts_screen.dart _contentC).
  ModuleDef('/shorts', '콘텐츠', Icons.video_library_rounded, Color(0xFF03C75A)),
  ModuleDef('/land', '토지', Icons.terrain_rounded, Color(0xFFB4844E),
      hidden: true),
  ModuleDef('/auction', '부동산', Icons.location_city_rounded, Color(0xFF14B8A6)),
  // 배당금·공모주도 지금 안 쓴다 — 메뉴에서만 숨긴다(2026-11-03).
  ModuleDef('/dividend', '배당금', Icons.savings_rounded, AppColors.primary,
      hidden: true),
  ModuleDef('/ipo', '공모주', Icons.confirmation_number_rounded, Color(0xFF6366F1),
      hidden: true),
  ModuleDef('/books', '책', Icons.menu_book_rounded, Color(0xFFB4844E)),
  // 10년 비전 → 숫자 목표(순자산·법인/개인 현금흐름) → 1주 할 일. Goals 에서 떼어 냈다(2026-11-05).
  ModuleDef('/plan', '계획', Icons.route_rounded, AppColors.gold),
  // 비전 «가고 싶은 곳 전부 여행하기»를 적는 곳 — 지도 + 목록(2026-11-05).
  ModuleDef('/travel', '여행', Icons.flight_takeoff_rounded, AppColors.violet),
  // 먹고 싶은 메뉴를 누르면 장볼 것이 나온다(2026-12-30).
  ModuleDef('/cook', '요리', Icons.restaurant_rounded, Color(0xFF84CC16)),
  ModuleDef('/goals', 'Goals', Icons.flag_rounded, AppColors.violet),
];
