import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/data/data_providers.dart';
import '../../core/supabase/supabase_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../models/models.dart';

/// Shorts «예약» — 채널마다 걸려 있는 예약을 보고, 지원하는 채널은 바로 올리거나 시간을 옮긴다.
///
/// 2026-12-09 사용자: «맨날 물어보기 귀찮아 죽겠는데 정치실검 상세 클릭해서 예약 뭐뭐 걸려있는지 …
/// 바로 갈지 … 예약 시간 옮기게». 예약은 맥에만 있어서 맥(scripts/upload_board.py)이 5분마다
/// upload_board 에 올리고, 버튼은 upload_commands 에 쌓여 맥이 1분 안에 실행한다.

const _plat = {'youtube': '유튜브', 'instagram': '인스타', 'threads': '쓰레드', 'naver_blog': '블로그'};
const _wd = ['월', '화', '수', '목', '금', '토', '일'];

Color _stateColor(UploadItem i, DateTime now) {
  if (i.state == 'failed') return AppColors.rose;
  if (i.state == 'pending') return AppColors.gold;
  return (i.at?.isAfter(now) ?? false) ? AppColors.sky : AppColors.primary;
}

String _two(int v) => v.toString().padLeft(2, '0');
String _slot(DateTime d) =>
    '${d.year}-${_two(d.month)}-${_two(d.day)} ${_two(d.hour)}:${_two(d.minute)}';
String _dayLabel(DateTime d) => '${d.month}/${d.day} (${_wd[d.weekday - 1]})';

/// «예약» 탭 — 채널 카드 목록. 누르면 상세 시트.
class UploadBoardList extends ConsumerWidget {
  /// 'shorts' = Shorts 채널 · 'blog' = 블로그(콘텐츠 › 블로그) · 'coupang' = 쿠팡파트너스(콘텐츠 › 쿠팡파트너스).
  final String group;
  const UploadBoardList({super.key, this.group = 'shorts'});

  static bool isBlog(UploadBoard b) => b.plat.contains('블로그');

  /// 맥(upload_share.CHANNELS)이 plat 앞에 '쿠팡파트너스'를 붙여 올린다(자취픽·차템픽, 12/10).
  /// 'coupang_stats'는 채널이 아니라 쿠팡파트너스 요약 숫자(scripts/coupang_stats.py)라 어느 목록에도 안 넣는다.
  static String groupOf(UploadBoard b) => b.channelKey == 'coupang_stats'
      ? 'stats'
      : isBlog(b) ? 'blog' : (b.plat.contains('쿠팡파트너스') ? 'coupang' : 'shorts');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(uploadBoardProvider);
    return async.when(
      loading: AsyncStatus.loading,
      error: AsyncStatus.error,
      data: (all) {
        final boards = all.where((b) => groupOf(b) == group).toList();
        if (boards.isEmpty) {
          return const EmptyState(
              icon: Icons.schedule_rounded,
              message: '예약 현황 없음');
        }
        final now = DateTime.now();
        final synced = boards
            .map((b) => b.syncedAt)
            .whereType<DateTime>()
            .fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _SyncNote(synced),
          const Gap(12),
          for (final b in boards) ...[
            _BoardCard(b, now),
            const Gap(12),
          ],
        ]);
      },
    );
  }
}

class _SyncNote extends StatelessWidget {
  final DateTime? at;
  const _SyncNote(this.at);

  @override
  Widget build(BuildContext context) {
    final t = at;
    final stale = t == null || DateTime.now().difference(t).inMinutes > 15;
    // 평소엔 아무것도 안 적는다(2026-12-09 사용자: 설명 문구 적지 말 것). 오래된 현황일 때만 표시
    if (!stale) return const SizedBox.shrink();
    return Text(
      t == null ? '업데이트 안 됨' : '${_two(t.hour)}:${_two(t.minute)} 이후 업데이트 안 됨',
      style: const TextStyle(color: AppColors.gold, fontSize: AppFont.caption),
    );
  }
}

class _BoardCard extends StatelessWidget {
  final UploadBoard b;
  final DateTime now;
  const _BoardCard(this.b, this.now);

  @override
  Widget build(BuildContext context) {
    final up = b.upcoming(now);
    final pending = up.where((i) => i.state == 'pending').length;
    final failed = up.where((i) => i.state == 'failed').length +
        b.todayLines.where((l) => l.startsWith('❌')).length;
    final next = up.where((i) => i.state != 'failed').toList();
    return GlassCard(
      padding: const EdgeInsets.all(16),
      accent: failed > 0 ? AppColors.rose : (pending > 0 ? AppColors.gold : null),
      onTap: () => showUploadSheet(context, b.channelName),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(b.channelName,
                style: const TextStyle(
                    fontSize: AppFont.section, fontWeight: FontWeight.w800)),
          ),
          if (failed > 0) ...[
            Pill('빈 칸·실패 $failed', color: AppColors.rose),
            const Gap(6),
          ],
          if (pending > 0) ...[
            Pill('대기 $pending', color: AppColors.gold),
            const Gap(6),
          ],
          if (b.driveRoot.isNotEmpty)
            IconButton(
              tooltip: '드라이브 폴더',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.folder_open_rounded, size: 18, color: AppColors.textSecondary),
              onPressed: () => launchUrl(Uri.parse(b.driveRoot), webOnlyWindowName: '_blank'),
            ),
          const Icon(Icons.chevron_right_rounded, color: AppColors.textFaint),
        ]),
        const Gap(4),
        Text(b.plat,
            style: const TextStyle(
                color: AppColors.textSecondary, fontSize: AppFont.caption)),
        const Gap(10),
        if (next.isEmpty)
          const Text('앞으로 걸린 예약 없음',
              style: TextStyle(color: AppColors.textFaint, fontSize: AppFont.label))
        else
          for (final i in next.take(3)) _ItemLine(i, now),
        if (next.length > 3)
          Text('외 ${next.length - 3}개',
              style: const TextStyle(
                  color: AppColors.textFaint, fontSize: AppFont.caption)),
      ]),
    );
  }
}

class _ItemLine extends StatelessWidget {
  final UploadItem i;
  final DateTime now;
  const _ItemLine(this.i, this.now);

  @override
  Widget build(BuildContext context) {
    final at = i.at;
    final c = _stateColor(i, now);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 92,
          child: Text(
              at == null ? i.atText : '${at.month}/${at.day} ${_two(at.hour)}:${_two(at.minute)}',
              style: const TextStyle(
                  fontSize: AppFont.label, fontWeight: FontWeight.w700)),
        ),
        Text(i.label,
            style: TextStyle(
                color: c, fontSize: AppFont.label, fontWeight: FontWeight.w700)),
        const Gap(6),
        Expanded(
          child: Text(
              '${i.platform == 'youtube' || i.platform == 'naver_blog' ? '' : '${_plat[i.platform] ?? i.platform} · '}${i.title}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  color: AppColors.textSecondary, fontSize: AppFont.label)),
        ),
      ]),
    );
  }
}

/// 채널 상세 시트. 수익화 카드의 채널 줄에서도 연다.
/// 콘텐츠 › Shorts «유튜브 채널» 옆 «걸린 예약» 버튼 — 채널 전체 걸린 예약 목록(12/13).
Future<void> showAllUploads(BuildContext context) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.85,
        maxChildSize: 0.95,
        builder: (_, sc) => ListView(
          controller: sc,
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
          children: const [
            SectionHeader('걸린 예약'),
            Gap(12),
            UploadBoardList(),
          ],
        ),
      ),
    );

Future<void> showUploadSheet(BuildContext context, String channelName) =>
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      builder: (_) => _UploadSheet(channelName),
    );

class _UploadSheet extends ConsumerStatefulWidget {
  final String channelName;
  const _UploadSheet(this.channelName);

  @override
  ConsumerState<_UploadSheet> createState() => _UploadSheetState();
}

class _UploadSheetState extends ConsumerState<_UploadSheet> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // 맥이 버튼을 실행하면 결과가 몇 분 안에 바뀐다 — 시트를 열어 둔 동안 15초마다 다시 읽는다.
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      ref.invalidate(uploadBoardProvider);
      ref.invalidate(uploadCommandsProvider);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final boards = ref.watch(uploadBoardProvider).asData?.value ?? const <UploadBoard>[];
    final cmds = ref.watch(uploadCommandsProvider).asData?.value ?? const <UploadCommand>[];
    final key = widget.channelName.replaceAll(' ', '');
    final b = boards.where((x) => x.channelName.replaceAll(' ', '') == key).firstOrNull;
    final now = DateTime.now();
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (context, scroll) {
        if (b == null) {
          return ListView(controller: scroll, padding: const EdgeInsets.all(20), children: [
            Text(widget.channelName,
                style: const TextStyle(fontSize: AppFont.title, fontWeight: FontWeight.w800)),
            const Gap(20),
            if (ref.watch(uploadBoardProvider).isLoading)
              AsyncStatus.loading()
            else
              const EmptyState(
                  icon: Icons.schedule_rounded, message: '예약 현황 없음'),
          ]);
        }
        final mine = cmds.where((c) => c.channelKey == b.channelKey).toList();
        final busy = {for (final c in mine.where((c) => c.active)) c.ref};
        final up = b.upcoming(now)..sort((x, y) => x.atText.compareTo(y.atText));
        final groups = <String, List<UploadItem>>{};
        for (final i in up) {
          groups.putIfAbsent(i.atText.length >= 10 ? i.atText.substring(0, 10) : i.atText, () => []).add(i);
        }
        return ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          children: [
            Center(
              child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                      color: AppColors.border, borderRadius: BorderRadius.circular(2))),
            ),
            const Gap(14),
            Text(b.channelName,
                style: const TextStyle(fontSize: AppFont.title, fontWeight: FontWeight.w800)),
            const Gap(4),
            _SyncNote(b.syncedAt),
            if (b.driveRoot.isNotEmpty) ...[
              const Gap(10),
              Align(
                  alignment: Alignment.centerLeft,
                  child: _LinkBtn('드라이브 폴더', b.driveRoot)),
            ],
            const Gap(18),
            const SectionHeader('오늘'),
            const Gap(8),
            for (final l in b.todayLines)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(l.replaceAll('*', '').replaceAll('_', ''),
                    style: const TextStyle(fontSize: AppFont.label)),
              ),
            const Gap(20),
            const SectionHeader('앞으로 걸린 예약'),
            const Gap(8),
            if (up.isEmpty)
              const Text('없음',
                  style: TextStyle(color: AppColors.textFaint, fontSize: AppFont.label)),
            for (final g in groups.entries) ...[
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 6),
                child: Text(
                    DateTime.tryParse(g.key) == null ? g.key : _dayLabel(DateTime.parse(g.key)),
                    style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: AppFont.caption,
                        fontWeight: FontWeight.w700)),
              ),
              for (final i in g.value)
                _ItemCard(
                    item: i, channelKey: b.channelKey, busy: busy.contains(i.ref), now: now),
            ],
            if (mine.isNotEmpty) ...[
              const Gap(20),
              const SectionHeader('보낸 요청'),
              const Gap(8),
              for (final c in mine.take(6)) _CommandRow(c),
            ],
          ],
        );
      },
    );
  }
}

class _ItemCard extends ConsumerWidget {
  final UploadItem item;
  final String channelKey;
  final bool busy;
  final DateTime now;
  const _ItemCard(
      {required this.item, required this.channelKey, required this.busy, required this.now});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final i = item;
    final at = i.at;
    final c = _stateColor(i, now);
    final notes = [
      if (i.state == 'pending' && i.auto.isNotEmpty) '${i.auto} 답 없으면 자동으로 올림',
      if (i.state == 'pending' && i.auto.isEmpty && i.deadline.isNotEmpty) '시한 ${i.deadline}',
      if (i.movedFrom.isNotEmpty) '${i.movedFrom}에서 옮김',
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(
        padding: const EdgeInsets.all(14),
        accent: c,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(at == null ? i.atText : '${_two(at.hour)}:${_two(at.minute)}',
                style: const TextStyle(fontSize: AppFont.section, fontWeight: FontWeight.w800)),
            const Gap(8),
            Pill(_plat[i.platform] ?? i.platform, color: AppColors.textSecondary),
            const Gap(6),
            Pill(i.label, color: c),
          ]),
          const Gap(6),
          Text(i.title, style: const TextStyle(fontSize: AppFont.body)),
          if (notes.isNotEmpty) ...[
            const Gap(4),
            Text(notes.join(' · '),
                style: const TextStyle(color: AppColors.textSecondary, fontSize: AppFont.caption)),
          ],
          if (i.url.isNotEmpty || i.drive.isNotEmpty || i.actions.isNotEmpty) ...[
            const Gap(10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (i.url.isNotEmpty) _LinkBtn('영상', i.url),
              if (i.drive.isNotEmpty)
                _LinkBtn(i.driveName.isEmpty ? '드라이브 폴더' : '드라이브 · ${i.driveName}', i.drive),
              if (busy)
                const Pill('맥에서 처리 중…', color: AppColors.gold)
              else ...[
                if (i.actions.contains('confirm'))
                  _ActBtn('예약대로 올리기', AppColors.primary,
                      () => _confirmAndSend(context, ref, 'confirm')),
                if (i.actions.contains('publish_now'))
                  _ActBtn('지금 공개', AppColors.rose,
                      () => _confirmAndSend(context, ref, 'publish_now')),
                if (i.actions.contains('move'))
                  _ActBtn('시간 옮기기', AppColors.sky, () => _move(context, ref)),
              ],
            ]),
          ],
        ]),
      ),
    );
  }

  Future<void> _confirmAndSend(BuildContext context, WidgetRef ref, String action) async {
    final what = action == 'confirm'
        ? '${item.atText} 예약'
        : '지금 공개';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(action == 'confirm' ? '예약대로 올릴까요?' : '지금 공개할까요?'),
        content: Text('${item.title}\n\n$what'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('취소')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('보내기')),
        ],
      ),
    );
    if (ok == true && context.mounted) await _send(context, ref, action);
  }

  Future<void> _move(BuildContext context, WidgetRef ref) async {
    final cur = item.at ?? DateTime.now().add(const Duration(hours: 1));
    final today = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: cur.isBefore(today) ? today : cur,
      firstDate: DateTime(today.year, today.month, today.day),
      lastDate: today.add(const Duration(days: 60)),
    );
    if (d == null || !context.mounted) return;
    final t = await showTimePicker(
        context: context, initialTime: TimeOfDay(hour: cur.hour, minute: cur.minute));
    if (t == null || !context.mounted) return;
    final when = DateTime(d.year, d.month, d.day, t.hour, t.minute);
    String? err;
    if (when.minute % 15 != 0) {
      err = '유튜브 예약은 15분 단위만 됩니다 (예: 17:00, 17:15)';
    } else if (when.isBefore(DateTime.now().add(const Duration(minutes: 25)))) {
      err = '지금부터 25분 뒤 이후로만 옮길 수 있습니다';
    }
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('시간을 옮길까요?'),
        content: Text('${item.title}\n\n${item.atText} → ${_slot(when)}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('취소')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('옮기기')),
        ],
      ),
    );
    if (ok == true && context.mounted) await _send(context, ref, 'move', newSlot: _slot(when));
  }

  Future<void> _send(BuildContext context, WidgetRef ref, String action, {String? newSlot}) async {
    final sb = ref.read(supabaseProvider);
    try {
      await sb.from('upload_commands').insert({
        'user_id': sb.auth.currentUser!.id,
        'channel_key': channelKey,
        'action': action,
        'ref': item.ref,
        'title': item.title,
        'old_slot': item.atText,
        'new_slot': newSlot,
      });
      ref.invalidate(uploadCommandsProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('보냈습니다')));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('보내지 못했습니다: $e')));
      }
    }
  }
}

class _LinkBtn extends StatelessWidget {
  final String label;
  final String url;
  const _LinkBtn(this.label, this.url);

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        onPressed: () => launchUrl(Uri.parse(url), webOnlyWindowName: '_blank'),
        icon: const Icon(Icons.open_in_new_rounded, size: 14),
        label: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 240),
          child: Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: AppFont.label)),
        ),
        style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.textSecondary,
            side: const BorderSide(color: AppColors.border),
            visualDensity: VisualDensity.compact),
      );
}

class _ActBtn extends StatelessWidget {
  final String label;
  final Color color;
  final VoidCallback onTap;
  const _ActBtn(this.label, this.color, this.onTap);

  @override
  Widget build(BuildContext context) => FilledButton(
        onPressed: onTap,
        style: FilledButton.styleFrom(
            backgroundColor: color.withValues(alpha: 0.18),
            foregroundColor: color,
            visualDensity: VisualDensity.compact),
        child: Text(label,
            style: const TextStyle(fontSize: AppFont.label, fontWeight: FontWeight.w700)),
      );
}

class _CommandRow extends StatelessWidget {
  final UploadCommand c;
  const _CommandRow(this.c);

  @override
  Widget build(BuildContext context) {
    final what = switch (c.action) {
      'confirm' => '예약대로 올리기',
      'publish_now' => '지금 공개',
      _ => '시간 옮기기 → ${c.newSlot ?? ''}',
    };
    final color = switch (c.status) {
      '완료' => AppColors.primary,
      '실패' => AppColors.rose,
      _ => AppColors.gold,
    };
    final t = c.createdAt;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Pill(c.status, color: color),
          const Gap(8),
          Expanded(
            child: Text('${t.month}/${t.day} ${_two(t.hour)}:${_two(t.minute)} · $what',
                style: const TextStyle(fontSize: AppFont.label, fontWeight: FontWeight.w700)),
          ),
        ]),
        if ((c.title ?? '').isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(c.title!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: AppColors.textSecondary, fontSize: AppFont.caption)),
          ),
        if ((c.result ?? '').isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(c.result!,
                style: const TextStyle(color: AppColors.textFaint, fontSize: AppFont.caption)),
          ),
      ]),
    );
  }
}
