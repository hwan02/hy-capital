import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';

import '../../core/data/data_providers.dart';
import '../../core/format/formatters.dart';
import '../../core/supabase/supabase_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/module_page.dart';
import 'content_blog.dart';
import 'content_campaigns.dart';
import 'content_coupang.dart';
import 'shorts_trend.dart';
import 'shorts_uploads.dart';
import 'shorts_ypp.dart';

/// 콘텐츠 메뉴 색 하나 — 사이드 메뉴(modules.dart)·머리·세 탭이 같은 네이버 초록(12/09 «통일되게»).
const _contentC = Color(0xFF03C75A);

/// «콘텐츠» 메뉴(옛 Shorts) — Shorts · 체험단 · 블로그 · 쿠팡파트너스(12/10) 탭. 처음 열면 Shorts.
///
/// 2026-12-09 사용자: «shorts탭에 체험단이랑 shorts랑 블로그 각각 탭 하나씩 해서 볼 수 있게 해주고
/// 메뉴명을 그거 3개다 아우를 수 있는걸로». 주소는 /shorts 그대로(메뉴 숨김 설정·대시보드 링크).
/// Shorts 안의 롤모델·편성표·쿠팡 탭은 뺐다(12/09 «필요없어») — 표와 기록은 DB에 그대로.
class ShortsScreen extends ConsumerStatefulWidget {
  const ShortsScreen({super.key});

  @override
  ConsumerState<ShortsScreen> createState() => _ShortsScreenState();
}

class _ShortsScreenState extends ConsumerState<ShortsScreen> {
  int _section = 0; // 0=Shorts · 1=체험단 · 2=블로그 · 3=쿠팡파트너스

  // 맥에 보낸 «원본 다시 읽기» 요청(requestContentSync). 끝나면 콘텐츠 표를 다시 읽는다.
  final Map<String, _Sync> _syncs = {}; // 'quick' · 'deep'

  @override
  void initState() {
    super.initState();
    // 열 때(브라우저 새로고침 포함)와 머리 새로고침 버튼(onRefresh)마다 요청이 나간다.
    _request('quick');
  }

  @override
  void dispose() {
    for (final s in _syncs.values) {
      s.timer?.cancel();
    }
    super.dispose();
  }

  Future<void> _request(String kind) async {
    final id = await requestContentSync(ref.read(supabaseProvider), kind);
    if (mounted) _watch(kind, id);
  }

  void _watch(String kind, String? id) {
    final old = _syncs[kind];
    if (id != null && old?.id == id && old!.timer != null) return;
    old?.timer?.cancel();
    final sync = _Sync(id);
    if (id == null) {
      sync.state = '실패';
      sync.result = '맥에 요청을 못 보냄';
      setState(() => _syncs[kind] = sync);
      return;
    }
    final limit = kind == 'deep' ? const Duration(minutes: 20) : const Duration(minutes: 2);
    sync.timer = Timer.periodic(const Duration(seconds: 2), (t) async {
      if (!mounted) return t.cancel();
      try {
        final r = await ref
            .read(supabaseProvider)
            .from('upload_commands')
            .select('status,result')
            .eq('id', id)
            .single();
        if (!mounted || sync.timer != t) return t.cancel();
        final st = r['status'] as String? ?? '';
        setState(() {
          sync.state = st;
          sync.result = r['result'] as String? ?? '';
        });
        if (st == '완료' || st == '실패') {
          t.cancel();
          sync.timer = null;
          sync.doneAt = DateTime.now();
          ref.invalidate(uploadBoardProvider);
          ref.invalidate(uploadCommandsProvider);
          ref.invalidate(blogStatsProvider);
          ref.invalidate(blogRevenueProvider);
          ref.invalidate(shortsProvider);
          ref.invalidate(shortsStatsProvider);
        }
      } catch (_) {}
      if (DateTime.now().difference(sync.started) > limit && t.isActive) {
        t.cancel();
        sync.timer = null;
        if (mounted) {
          setState(() {
            sync.state = '실패';
            sync.result = '맥이 응답 없음(꺼져 있거나 잠듦) — 마지막으로 올린 현황';
          });
        }
      }
    });
    setState(() => _syncs[kind] = sync);
  }

  @override
  Widget build(BuildContext context) {
    final deep = _syncs['deep'];
    final deepBusy = deep != null && deep.timer != null;
    return ModulePage(
      title: '콘텐츠',
      icon: Icons.video_library_rounded,
      color: _contentC,
      onRefresh: () => _request('quick'),
      action: TextButton.icon(
        onPressed: deepBusy ? null : () => _request('deep'),
        icon: deepBusy
            ? const SizedBox(
                width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.travel_explore_rounded, size: 16),
        label: const Text('실제 상태 확인', style: TextStyle(fontSize: AppFont.label)),
        style: TextButton.styleFrom(foregroundColor: _contentC),
      ),
      children: [
        _SyncLine(quick: _syncs['quick'], deep: deep),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (i, label, icon) in const [
            (0, 'Shorts', Icons.play_circle_fill_rounded),
            (1, '체험단', Icons.card_giftcard_rounded),
            (2, '블로그', Icons.edit_note_rounded),
            (3, '쿠팡파트너스', Icons.shopping_bag_rounded),
          ])
            ModuleTab(
                label: label,
                icon: icon,
                color: _contentC,
                selected: _section == i,
                onTap: () => setState(() => _section = i)),
        ]),
        const Gap(18),
        if (_section == 0) ..._myChannels(),
        if (_section == 1) const CampaignsTab(),
        if (_section == 2) const BlogTab(),
        // 쿠팡파트너스 인스타·쓰레드 계정(자취픽·차템픽) — 게시 수·조회수 요약(12/10 «몇 건 올렸고 … 조회수도») + 걸린 예약
        if (_section == 3) const CoupangTab(),
      ],
    );
  }

  /// 콘텐츠 › Shorts 탭 — 채널별 수익화 진행(12/03) → 채널 추이(12/09) → 총 요약.
  List<Widget> _myChannels() => [
        const YppProgressCard(),
        // 채널마다 걸린 예약 — 누르면 상세(바로 올리기·시간 옮기기). 12/09
        const SectionHeader('걸린 예약'),
        const Gap(10),
        const UploadBoardList(),
        const Gap(20),
        const ShortsTrendCard(),
        const Gap(20),
        ref.watch(shortsProvider).when(
              loading: AsyncStatus.loading,
              error: AsyncStatus.error,
              // 채널별 카드·월별 추적은 뺐다(12/03).
              data: (channels) {
                final revenue = channels.fold(0.0, (s, c) => s + c.revenue);
                final profit = channels.fold(0.0, (s, c) => s + c.netProfit);
                // views = 유효 Shorts 조회수(90일) — 수익화 카드와 같은 값(0081).
                final views = channels.fold(0, (s, c) => s + c.views);
                return ResponsiveGrid(
                  minTileWidth: 160,
                  ratio: 1.3,
                  children: [
                    StatTile(
                      label: '총 매출',
                      value: '${Won.compact(revenue)}원',
                      icon: Icons.attach_money_rounded,
                      color: AppColors.gold,
                    ),
                    StatTile(
                      label: '총 순이익',
                      value: '${Won.compact(profit)}원',
                      icon: Icons.trending_up_rounded,
                      color: AppColors.primary,
                    ),
                    StatTile(
                      label: 'Shorts 조회수(90일)',
                      value: '${Won.compact(views.toDouble())}회',
                      icon: Icons.visibility_rounded,
                      color: AppColors.sky,
                    ),
                    StatTile(
                      label: '채널 수',
                      value: '${channels.length}개',
                      icon: Icons.subscriptions_rounded,
                      color: AppColors.rose,
                    ),
                  ],
                );
              },
            ),
      ];
}

class _Sync {
  final String? id;
  final DateTime started = DateTime.now();
  Timer? timer;
  String state = '대기';
  String result = '';
  DateTime? doneAt;
  _Sync(this.id);
}

/// 새로고침 진행 한 줄. 끝나면 «HH:MM 최신»만, 실패하면 왜인지.
class _SyncLine extends StatelessWidget {
  final _Sync? quick;
  final _Sync? deep;
  const _SyncLine({this.quick, this.deep});

  static String _hm(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  Widget _line(String text, Color color, {bool busy = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(children: [
          if (busy) ...[
            const SizedBox(
                width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.6)),
            const Gap(8),
          ],
          Expanded(
              child: Text(text, style: TextStyle(color: color, fontSize: AppFont.caption))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final out = <Widget>[];
    for (final (s, name) in [(quick, '최신 정보'), (deep, '실제 상태 확인')]) {
      if (s == null) continue;
      if (s.timer != null) {
        final step = s.result.isNotEmpty && s.state == '실행 중' ? ' — ${s.result}' : '';
        out.add(_line('맥에서 $name 읽는 중$step', AppColors.textSecondary, busy: true));
      } else if (s.state == '실패') {
        out.add(_line('$name 실패: ${s.result.split('\n').first}', AppColors.rose));
      } else if (s.doneAt != null) {
        final extra = name == '실제 상태 확인' ? ' · ${s.result.replaceAll('\n', ' ')}' : '';
        out.add(_line('${_hm(s.doneAt!)} $name 반영$extra', AppColors.textFaint));
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: out);
  }
}
