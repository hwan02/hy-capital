import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/data/data_providers.dart';
import '../../core/format/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/module_page.dart';
import '../../models/models.dart';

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
/// 엑셀이 원본이다(클립체험단 clip-apply 스킬이 선정 건을 적는다). 앱에서는 고치지 않고
/// scripts/content_sync.py campaigns 가 하루 두 번 맞춘다(이 맥 launchd, 0090).
class CampaignsTab extends ConsumerStatefulWidget {
  const CampaignsTab({super.key});

  @override
  ConsumerState<CampaignsTab> createState() => _CampaignsTabState();
}

class _CampaignsTabState extends ConsumerState<CampaignsTab> {
  int _filter = 0; // 0=진행 중 · 1=완료 · 2=전체

  @override
  Widget build(BuildContext context) {
    return ref.watch(campaignsProvider).when(
          loading: AsyncStatus.loading,
          error: AsyncStatus.error,
          data: (all) {
            if (all.isEmpty) {
              return const EmptyState(
                icon: Icons.card_giftcard_rounded,
                message: '체험단이 아직 없어요.\n'
                    '드라이브 체험단 리스트를 맞추면 여기에 보여요.',
              );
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
                    Text(
                        '드라이브 체험단_관리_리스트.xlsx 기준'
                        '${synced == null ? '' : ' · ${Dates.md(synced.toLocal())} '
                            '${synced.toLocal().hour}시 ${synced.toLocal().minute}분 맞춤'}',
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
