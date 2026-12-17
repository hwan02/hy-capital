import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/data/data_providers.dart';
import '../../core/data/swr_client.dart';
import '../../core/supabase/supabase_providers.dart';
import '../../core/format/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/module_page.dart';
import '../../models/models.dart';
import 'content_trial_explore.dart';

/// 드라이브 «쇼츠/체험단_관리_리스트.xlsx» — 체험단 원본.
const _sheetUrl =
    'https://drive.google.com/file/d/1MpCSAUGIhZbGsnvprL8s6ougswaHnhou/view';

const _statusColor = {
  '마감지연': AppColors.rose,
  '후기작성대기': AppColors.gold,
  '수령/방문대기': AppColors.sky,
  '완료': AppColors.primary,
};

/// 콘텐츠 › 체험단 — 드라이브 체험단 리스트를 그대로 보여 준다.
///
/// 엑셀이 원본이다(클립체험단 clip-apply 스킬이 선정 건을 적는다). 앱에서는 고치지 않는다.
/// 탭의 새로고침 버튼을 누르면 맥에 «시트 다시 읽기»를 보내고(ShortsScreen), 끝나면 목록을 다시 읽는다.
/// 열 때 이미 돌고 있던 요청은 campaignSyncProvider 로 찾아 여기서 지켜본다.
class CampaignsTab extends ConsumerStatefulWidget {
  const CampaignsTab({super.key});

  @override
  ConsumerState<CampaignsTab> createState() => _CampaignsTabState();
}

class _CampaignsTabState extends ConsumerState<CampaignsTab> {
  int _filter = 0; // 0=진행 중 · 1=완료 · 2=전체
  bool _explore = false; // «체험단 탐색» 화면
  String? _syncId; // 맥에 보낸 «시트 다시 읽기» 요청
  String _syncState = ''; // '' · 대기 · 실행 중 · 완료 · 실패
  String? _syncError;
  Timer? _poll;

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  /// 요청이 끝날 때까지 3초마다 보고, 끝나면 체험단 목록을 다시 읽는다(2분 넘으면 그만).
  void _watch(String id) {
    if (id == _syncId) return;
    _syncId = id;
    _poll?.cancel();
    final started = DateTime.now();
    setState(() {
      _syncState = '대기';
      _syncError = null;
    });
    _poll = Timer.periodic(const Duration(seconds: 3), (t) async {
      if (!mounted) return t.cancel();
      try {
        final r = await ref
            .read(supabaseProvider)
            .from('upload_commands')
            .select('status,result')
            .eq('id', id)
            .single();
        final st = r['status'] as String? ?? '';
        if (!mounted) return t.cancel();
        if (st == '완료' || st == '실패') {
          t.cancel();
          SwrClient.expire(const ['campaigns']); // 맥이 고친 표 — 앱 전체 다시 읽기 없이
          ref.invalidate(campaignsProvider);
          setState(() {
            _syncState = st;
            _syncError = st == '실패' ? (r['result'] as String?) : null;
          });
        } else if (st != _syncState) {
          setState(() => _syncState = st);
        }
      } catch (_) {}
      if (DateTime.now().difference(started).inMinutes >= 2 && _poll == t && t.isActive) {
        t.cancel();
        if (mounted) setState(() => _syncState = '');
      }
    });
  }

  Widget _exploreButton() => Align(
        alignment: Alignment.centerLeft,
        child: FilledButton.icon(
          onPressed: () => setState(() => _explore = true),
          icon: const Icon(Icons.travel_explore_rounded, size: 18),
          label: const Text('체험단 탐색'),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (_explore) {
      return TrialExploreView(onBack: () => setState(() => _explore = false));
    }
    final sync = ref.watch(campaignSyncProvider).asData?.value;
    if (sync != null && sync != _syncId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _watch(sync);
      });
    }
    return ref.watch(campaignsProvider).when(
          loading: AsyncStatus.loading,
          error: AsyncStatus.error,
          data: (all) {
            if (all.isEmpty) {
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _exploreButton(),
                    const Gap(14),
                    const EmptyState(
                      icon: Icons.card_giftcard_rounded,
                      message: '체험단이 아직 없어요.\n'
                          '드라이브 체험단 리스트를 맞추면 여기에 보여요.',
                    ),
                  ]);
            }
            final todo = all.where((c) => !c.done).toList()
              ..sort((a, b) => (a.dueOn ?? DateTime(9999))
                  .compareTo(b.dueOn ?? DateTime(9999)));
            final done = all.where((c) => c.done).toList()
              ..sort((a, b) => (b.uploadedOn ?? DateTime(0))
                  .compareTo(a.uploadedOn ?? DateTime(0)));
            final soon = todo
                .where((c) => c.daysLeft != null && c.daysLeft! <= 3)
                .length;
            final benefit =
                all.fold<double>(0, (s, c) => s + (c.amount ?? 0));
            final list = switch (_filter) {
              0 => todo,
              1 => done,
              _ => [...todo, ...done],
            };
            final synced = all
                .map((c) => c.syncedAt)
                .whereType<DateTime>()
                .fold<DateTime?>(
                    null, (a, b) => a == null || b.isAfter(a) ? b : a);

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _exploreButton(),
                const Gap(14),
                ResponsiveGrid(minTileWidth: 150, children: [
                  StatTile(
                      label: '진행 중',
                      value: '${todo.length}건',
                      icon: Icons.local_shipping_rounded,
                      color: AppColors.sky),
                  StatTile(
                      label: '마감 3일 안',
                      value: '$soon건',
                      icon: Icons.alarm_rounded,
                      color: soon > 0 ? AppColors.rose : AppColors.textFaint),
                  StatTile(
                      label: '후기 완료',
                      value: '${done.length}건',
                      icon: Icons.task_alt_rounded,
                      color: AppColors.primary),
                  StatTile(
                      label: '받은 혜택',
                      value: '${Won.compact(benefit)}원',
                      icon: Icons.card_giftcard_rounded,
                      color: AppColors.gold),
                ]),
                const Gap(18),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final (i, label, n) in [
                    (0, '진행 중', todo.length),
                    (1, '완료', done.length),
                    (2, '전체', all.length),
                  ])
                    ChoicePill(
                        label: '$label $n',
                        color: AppColors.gold,
                        selected: _filter == i,
                        onTap: () => setState(() => _filter = i)),
                ]),
                const Gap(14),
                if (list.isEmpty)
                  const EmptyState(
                      icon: Icons.inbox_rounded, message: '해당하는 체험단이 없어요.')
                else
                  ResponsiveGrid(minTileWidth: 320, children: [
                    for (final c in list) _CampaignCard(c),
                  ]),
                const Gap(16),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    if (_syncState == '대기' || _syncState == '실행 중')
                      const Text('시트 읽는 중…',
                          style: TextStyle(
                              color: AppColors.gold, fontSize: AppFont.caption))
                    else if (_syncState == '실패')
                      Text('시트를 못 읽었어요${_syncError == null ? '' : ': ${_syncError!.split('\n').last}'}',
                          style: const TextStyle(
                              color: AppColors.rose, fontSize: AppFont.caption))
                    else if (synced != null)
                      Text(
                          '${Dates.md(synced.toLocal())} '
                          '${synced.toLocal().hour}:${synced.toLocal().minute.toString().padLeft(2, '0')} 시트 반영',
                          style: const TextStyle(
                              color: AppColors.textFaint,
                              fontSize: AppFont.caption)),
                    TextButton.icon(
                      onPressed: () => _open(_sheetUrl),
                      icon: const Icon(Icons.open_in_new_rounded, size: 14),
                      label: const Text('시트 열기'),
                    ),
                  ],
                ),
              ],
            );
          },
        );
  }
}

class _CampaignCard extends StatelessWidget {
  final Campaign c;
  const _CampaignCard(this.c);

  @override
  Widget build(BuildContext context) {
    final color = _statusColor[c.status] ?? AppColors.textSecondary;
    final left = c.daysLeft;
    final facts = [
      if (c.dueOn != null) '마감 ${Dates.md(c.dueOn!)}',
      if (c.done && c.uploadedOn != null) '올림 ${Dates.md(c.uploadedOn!)}',
      if (!c.done && (c.receipt ?? '').isNotEmpty) c.receipt!,
      if (!c.done && (c.review ?? '').isNotEmpty) c.review!,
      if ((c.kind ?? '').isNotEmpty) c.kind!,
    ];
    return GlassCard(
      accent: color,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                if ((c.platform ?? '').isNotEmpty)
                  Pill(c.platform!, color: AppColors.textSecondary),
                if ((c.channel ?? '').isNotEmpty)
                  Pill(c.channel!, color: AppColors.violet),
                Pill(c.status, color: color),
              ]),
            ),
            if (!c.done && left != null)
              Text(Dates.dday(c.dueOn!),
                  style: TextStyle(
                      color: left <= 3 ? AppColors.rose : AppColors.textSecondary,
                      fontSize: AppFont.section,
                      fontWeight: FontWeight.w800)),
          ]),
          const Gap(10),
          Text(c.title,
              style: const TextStyle(
                  fontSize: AppFont.body, fontWeight: FontWeight.w800)),
          if ((c.offer ?? '').isNotEmpty || c.amount != null) ...[
            const Gap(4),
            Text(
                [
                  if ((c.offer ?? '').isNotEmpty) c.offer!,
                  if (c.amount != null) '${Won.compact(c.amount!)}원',
                ].join(' · '),
                style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: AppFont.caption,
                    height: 1.45)),
          ],
          if (facts.isNotEmpty) ...[
            const Gap(8),
            Text(facts.join(' · '),
                style: const TextStyle(
                    fontSize: AppFont.label, fontWeight: FontWeight.w600)),
          ],
          if ((c.memo ?? '').isNotEmpty) ...[
            const Gap(8),
            Text(c.memo!,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: AppColors.textFaint,
                    fontSize: AppFont.caption,
                    height: 1.45)),
          ],
          if ((c.url ?? '').isNotEmpty) ...[
            const Gap(6),
            TextButton.icon(
              style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                  foregroundColor: color),
              onPressed: () => _open(c.url!),
              icon: const Icon(Icons.open_in_new_rounded, size: 14),
              label: const Text('할 일 보기'),
            ),
          ],
        ],
      ),
    );
  }
}

/// 웹에서 새 탭으로 링크 열기. (Flutter web 은 webOnlyWindowName 없으면 새 창이 안 열린다)
Future<void> _open(String url) => launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
      webOnlyWindowName: '_blank',
    );
