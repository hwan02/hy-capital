import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/shell/app_shell.dart';
import '../../features/dashboard/dashboard_screen.dart';
import '../../features/money/money_screen.dart';
import '../../features/airbnb/airbnb_screen.dart';
import '../../features/airbnb/airbnb_detail_screen.dart';
import '../../features/shorts/shorts_screen.dart';
import '../../features/land/land_screen.dart';
import '../../features/auction/auction_screen.dart';
import '../../features/auction/auction_detail_screen.dart';
import '../../features/knowledge/knowledge_screen.dart';
import '../../features/ipo/ipo_screen.dart';
import '../../features/property/visit_screen.dart';
import '../../features/questions/lecture_questions_screen.dart';
import '../../features/dividend/dividend_screen.dart';
import '../../features/goals/goals_screen.dart';
import '../../features/plan/plan_screen.dart';
import '../../features/travel/travel_screen.dart';
import '../../features/cooking/cook_screen.dart';
import '../../features/books/books_screen.dart';
import '../../features/newspaper/newspaper_screen.dart';
import '../../features/custom/custom_module_screen.dart';
import '../supabase/supabase_providers.dart';

/// 셸 내부 페이지는 전환 애니메이션 없이 즉시 교체 (좌우 슬라이드 버그 방지).
Page<void> _noTransition(Widget child) =>
    NoTransitionPage<void>(child: child);

/// 인증 상태 변화를 GoRouter 에 알리는 리스너.
class _AuthNotifier extends ChangeNotifier {
  late final StreamSubscription _sub;
  _AuthNotifier(SupabaseClient sb) {
    _sub = sb.auth.onAuthStateChange.listen((_) => notifyListeners());
  }
  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final sb = ref.watch(supabaseProvider);
  final notifier = _AuthNotifier(sb);
  ref.onDispose(notifier.dispose);

  return GoRouter(
    initialLocation: '/dashboard',
    refreshListenable: notifier,
    routes: [
      ShellRoute(
        builder: (context, state, child) =>
            AppShell(location: state.uri.path, child: child),
        routes: [
          GoRoute(path: '/dashboard', pageBuilder: (_, __) => _noTransition(const DashboardScreen())),
          GoRoute(path: '/money', pageBuilder: (_, st) => _noTransition(MoneyScreen(tab: st.uri.queryParameters['tab']))),
          // 월급은 돈 관리의 «내 월급» 탭이 됐다(2027-01-01) — 옛 주소는 그 탭으로.
          GoRoute(path: '/salary', redirect: (_, __) => '/money?tab=me'),
          GoRoute(path: '/airbnb', pageBuilder: (_, __) => _noTransition(const AirbnbScreen())),
          GoRoute(
            path: '/airbnb/:id',
            pageBuilder: (_, state) => _noTransition(
                AirbnbDetailScreen(unitId: state.pathParameters['id']!)),
          ),
          GoRoute(path: '/shorts', pageBuilder: (_, __) => _noTransition(const ShortsScreen())),
          GoRoute(path: '/land', pageBuilder: (_, __) => _noTransition(const LandScreen())),
          GoRoute(path: '/auction', pageBuilder: (_, __) => _noTransition(const AuctionScreen())),
          // 경공매 달력은 부동산 탭이 됐다(2026-12-16) — 옛 주소는 부동산으로.
          GoRoute(path: '/sales', redirect: (_, __) => '/auction'),
          GoRoute(
            path: '/auction/:id',
            pageBuilder: (_, state) => _noTransition(
                AuctionDetailScreen(id: state.pathParameters['id']!)),
          ),
          GoRoute(path: '/knowledge', pageBuilder: (_, __) => _noTransition(const KnowledgeScreen())),
          GoRoute(path: '/ipo', pageBuilder: (_, __) => _noTransition(const IpoScreen())),
          GoRoute(
              path: '/visit/:id',
              pageBuilder: (_, st) => _noTransition(
                  VisitScreen(visitId: st.pathParameters['id']!))),
          GoRoute(path: '/questions', pageBuilder: (_, __) => _noTransition(const LectureQuestionsScreen())),
          GoRoute(path: '/dividend', pageBuilder: (_, __) => _noTransition(const DividendScreen())),
          GoRoute(path: '/news', pageBuilder: (_, st) => _noTransition(NewspaperScreen(econ: st.uri.queryParameters['tab'] == 'econ'))),
          GoRoute(path: '/books', pageBuilder: (_, __) => _noTransition(const BooksScreen())),
          GoRoute(path: '/goals', pageBuilder: (_, __) => _noTransition(const GoalsScreen())),
          GoRoute(path: '/plan', pageBuilder: (_, __) => _noTransition(const PlanScreen())),
          GoRoute(path: '/travel', pageBuilder: (_, __) => _noTransition(const TravelScreen())),
          GoRoute(path: '/cook', pageBuilder: (_, _) => _noTransition(const CookScreen())),
          GoRoute(
            path: '/m/:id',
            pageBuilder: (_, state) => _noTransition(
              CustomModuleScreen(moduleId: state.pathParameters['id']!),
            ),
          ),
        ],
      ),
    ],
  );
});
