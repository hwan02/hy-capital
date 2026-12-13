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
  // 'quick' · 'deep:coupang' · 'deep:pingpen' · 'deep:revenue' (deepItems)
  final Map<String, _Sync> _syncs = {};

  @override
  void initState() {
    super.initState();
    // 열 때(브라우저 새로고침 포함)와 머리 새로고침 버튼(onRefresh)마다 요청이 나간다.
    _request('quick');
    _loadDeep();
  }

  @override
  void dispose() {
    for (final s in _syncs.values) {
      s.timer?.cancel();
    }
    super.dispose();
  }

  /// 항목별 마지막 «실제 상태 확인» — 진행 중이면 이어서 지켜보고, 끝났으면 시각·걸린 시간만 보인다.
  Future<void> _loadDeep() async {
    final last = await lastDeepChecks(ref.read(supabaseProvider));
    if (!mounted) return;
    for (final (key, _) in deepItems) {
      final r = last['deep:$key'];
      if (r == null || _syncs.containsKey('deep:$key')) continue;
      final created = DateTime.tryParse(r['created_at'] as String? ?? '')?.toLocal();
      final st = r['status'] as String? ?? '';
      final open = st == '대기' || st == '실행 중';
      if (open && created != null && DateTime.now().difference(created) < _deepLimit) {
        _watch('deep:$key', r['id'] as String, started: created);
        continue;
      }
      final s = _Sync(r['id'] as String?, started: created)
        ..state = open ? '실패' : st
        ..result = open ? '맥이 응답 없음' : (r['result'] as String? ?? '')
        ..doneAt = DateTime.tryParse(r['done_at'] as String? ?? '')?.toLocal();
      setState(() => _syncs['deep:$key'] = s);
    }
  }

  static const _deepLimit = Duration(minutes: 30);

  Future<void> _request(String kind) async {
    final id = await requestContentSync(ref.read(supabaseProvider), kind);
    if (mounted) _watch(kind, id);
  }

  void _watch(String kind, String? id, {DateTime? started}) {
    final old = _syncs[kind];
    if (id != null && old?.id == id && old!.timer != null) return;
    old?.timer?.cancel();
    final sync = _Sync(id, started: started);
    if (id == null) {
      sync.state = '실패';
      sync.result = '맥에 요청을 못 보냄';
      setState(() => _syncs[kind] = sync);
      return;
    }
    final limit = kind.startsWith('deep') ? _deepLimit : const Duration(minutes: 2);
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

  /// 탭 안 «실제 상태 확인» 카드 — 그 탭 항목만(12/13 «각 탭에서 해줘야지»).
  Widget _deepCard(List<String> keys) => _DeepCard(
        items: [for (final (k, n) in deepItems) if (keys.contains(k)) (k, n, _syncs['deep:$k'])],
        onCheck: (k) => _request('deep:$k'),
      );

  @override
  Widget build(BuildContext context) {
    return ModulePage(
      title: '콘텐츠',
      icon: Icons.video_library_rounded,
      color: _contentC,
      onRefresh: () => _request('quick'),
      children: [
        _SyncLine(quick: _syncs['quick']),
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
        if (_section == 2) ...[
          _deepCard(const ['pingpen', 'revenue']),
          const Gap(18),
          const BlogTab(),
        ],
        // 쿠팡파트너스 인스타·쓰레드 계정(자취픽·차템픽) — 게시 수·조회수 요약(12/10 «몇 건 올렸고 … 조회수도») + 걸린 예약
        if (_section == 3) ...[
          _deepCard(const ['coupang']),
          const Gap(18),
          const CoupangTab(),
        ],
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
  final DateTime started;
  Timer? timer;
  String state = '대기';
  String result = '';
  DateTime? doneAt;
  _Sync(this.id, {DateTime? started}) : started = started ?? DateTime.now();
}

String _hm(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String _dur(Duration d) {
  final s = d.inSeconds < 0 ? 0 : d.inSeconds;
  return s < 60 ? '$s초' : '${s ~/ 60}분 ${(s % 60).toString().padLeft(2, '0')}초';
}

/// 새로고침(quick) 진행 한 줄. 끝나면 «HH:MM 최신»만, 실패하면 왜인지.
class _SyncLine extends StatelessWidget {
  final _Sync? quick;
  const _SyncLine({this.quick});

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
    final s = quick;
    if (s == null) return const SizedBox.shrink();
    if (s.timer != null) {
      return _line('맥에서 최신 정보 읽는 중', AppColors.textSecondary, busy: true);
    }
    if (s.state == '실패') {
      return _line('최신 정보 실패: ${s.result.split('\n').first}', AppColors.rose);
    }
    if (s.doneAt != null) return _line('${_hm(s.doneAt!)} 최신 정보 반영', AppColors.textFaint);
    return const SizedBox.shrink();
  }
}

/// 탭 안 «실제 상태 확인» 카드 — 그 탭 항목만 한 줄씩(상태·확인 시각·걸린 시간) + 항목마다 «확인» 버튼.
/// 이름과 상태를 두 줄로 쌓아 좁은 폭에서도 글자가 눌리지 않는다.
class _DeepCard extends StatelessWidget {
  final List<(String, String, _Sync?)> items;
  final void Function(String key) onCheck;
  const _DeepCard({required this.items, required this.onCheck});

  /// 맥 결과 «✅ 쿠팡 조회수 210초 · 못 읽은 칸 2개» → «못 읽은 칸 2개»
  static String _note(String result) {
    final first = result.split('\n').first;
    final i = first.indexOf(' · ');
    if (i >= 0) return first.substring(i + 3);
    return RegExp(r'^[✅⚠️⏳]').hasMatch(first) ? '' : first;
  }

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (i, (key, name, s)) in items.indexed) ...[
          if (i > 0) const Divider(height: 14, color: AppColors.border),
          _row(key, name, s),
        ],
      ]),
    );
  }

  Widget _row(String key, String name, _Sync? s) {
    final busy = s?.timer != null;
    String text;
    Color color = AppColors.textFaint;
    Widget lead = const Icon(Icons.radio_button_unchecked_rounded, size: 14, color: AppColors.textFaint);
    if (s == null) {
      text = '확인한 적 없음';
    } else if (busy) {
      text = s.state == '대기' ? '맥이 받기를 기다리는 중' : '읽는 중 · ${_dur(DateTime.now().difference(s.started))}';
      color = AppColors.textSecondary;
      lead = const SizedBox(
          width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 1.6));
    } else if (s.state == '실패') {
      final n = _note(s.result);
      text = '실패${n.isEmpty ? '' : ' · $n'}';
      color = AppColors.rose;
      lead = const Icon(Icons.error_outline_rounded, size: 14, color: AppColors.rose);
    } else {
      final at = s.doneAt;
      final n = _note(s.result);
      text = [
        if (at != null) '${_hm(at)} 확인',
        if (at != null) _dur(at.difference(s.started)),
        if (n.isNotEmpty) n,
      ].join(' · ');
      if (text.isEmpty) text = '확인함';
      lead = Icon(Icons.check_circle_rounded, size: 14, color: _contentC.withValues(alpha: 0.8));
    }
    return Row(children: [
      Padding(padding: const EdgeInsets.only(top: 1), child: lead),
      const Gap(10),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$name 실제 확인',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: AppFont.label, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
          const Gap(2),
          Text(text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: AppFont.caption, color: color)),
        ]),
      ),
      const Gap(6),
      TextButton.icon(
        onPressed: busy ? null : () => onCheck(key),
        icon: const Icon(Icons.travel_explore_rounded, size: 15),
        label: Text(busy ? '확인 중' : '확인', style: const TextStyle(fontSize: AppFont.label)),
        style: TextButton.styleFrom(
            foregroundColor: _contentC,
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 10)),
      ),
    ]);
  }
}
