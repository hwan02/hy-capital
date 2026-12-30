import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/edit/builtin_crud.dart';
import '../../core/edit/builtin_specs.dart';
import '../../core/edit/record_form.dart' show confirmDelete;
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import 'consultants_store.dart';

/// 화면 글자에는 중간점을 쓰지 않는다. 고칠 때는 원래 글을 그대로 연다.
String _show(String v) => v.trim().replaceAll(RegExp(r'\s*·\s*'), ', ');

const _statusColor = {
  '가능': AppColors.primary,
  '조건부': AppColors.gold,
  '통화 필요': AppColors.sky,
  '어려움': AppColors.rose,
};

/// 저장이 끝날 때까지 화면을 막는다. 저장이나 삭제를 두 번 누르지 못하게.
Future<void> _whileSaving(BuildContext context, Future<void> Function() run) async {
  final nav = Navigator.of(context, rootNavigator: true);
  final route = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(
          canPop: false, child: Center(child: CircularProgressIndicator())));
  nav.push(route);
  try {
    await run();
  } finally {
    if (route.isActive) nav.removeRoute(route);
  }
}

/// 상담사 추가([c] 없음)나 수정.
Future<void> editConsultant(BuildContext context, WidgetRef ref, [Consultant? c]) {
  final store = ref.read(consultantStoreProvider);
  return editBuiltinRecord(context, ref, consultantSpec,
      id: c?.id,
      initial: c == null
          ? const {'status': '가능'}
          : {
              'name': c.name,
              'org': c.org,
              'phone': c.phone,
              'status': c.status,
              'recommended': c.recommended,
              if (c.lastReply.isNotEmpty) 'last_reply': c.lastReply,
              'limit': c.limit,
              'rate': c.rate,
              'note': c.note,
              'replied': c.replied,
            },
      save: (v) => _whileSaving(
          context,
          () => store.save({
                // 비운 칸은 폼이 빼고 준다. 그대로 두면 지운 글이 남아서 빈 글로 보낸다.
                for (final k in const ['name', 'org', 'limit', 'rate', 'note', 'replied']) k: '',
                ...v,
              }, id: c?.id)));
}

Future<void> _deleteConsultant(
    BuildContext context, WidgetRef ref, Consultant c, String name) async {
  final store = ref.read(consultantStoreProvider);
  final messenger = ScaffoldMessenger.of(context);
  if (!await confirmDelete(context, name: name) || !context.mounted) return;
  try {
    await _whileSaving(context, () => store.delete(c.id));
  } catch (e) {
    messenger.showSnackBar(
        SnackBar(content: Text('삭제 실패: $e'), backgroundColor: AppColors.rose));
  }
  if (context.mounted) ref.invalidate(consultantsProvider);
}

/// 부동산 › 상담사. 다음 물건이 생기면 다시 물어볼 사람들.
class ConsultantsView extends ConsumerStatefulWidget {
  const ConsultantsView({super.key});

  @override
  ConsumerState<ConsultantsView> createState() => _ConsultantsViewState();
}

class _ConsultantsViewState extends ConsumerState<ConsultantsView> {
  static const _all = '전체', _pick = '추천';
  String _filter = _all;

  @override
  Widget build(BuildContext context) => ref.watch(consultantsProvider).when(
        loading: AsyncStatus.loading,
        error: AsyncStatus.error,
        data: (items) {
          if (items.isEmpty) {
            return const EmptyState(
                icon: Icons.support_agent_rounded, message: '상담사가 아직 없어요.\n오른쪽 위 «상담사»로 추가하세요.');
          }
          List<Consultant> of(String s) => switch (s) {
                _all => items,
                _pick => items.where((c) => c.recommended).toList(),
                _ => items.where((c) => c.status == s).toList(),
              };
          // 추천이 맨 위, 나머지는 상태 순서대로.
          final shown = of(_filter);
          final sorted = [
            ...shown.where((c) => c.recommended),
            for (final s in _statusColor.keys)
              ...shown.where((c) => !c.recommended && c.status == s),
          ];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final s in [_all, _pick, ..._statusColor.keys])
                  ChoicePill(
                    label: '$s ${of(s).length}',
                    selected: _filter == s,
                    color: _statusColor[s] ?? AppColors.gold,
                    onTap: () => setState(() => _filter = s),
                  ),
              ]),
              const Gap(12),
              const Text('한도와 금리는 답장받은 날 기준',
                  style: TextStyle(
                      color: AppColors.textSecondary, fontSize: AppFont.label)),
              const Gap(12),
              LayoutBuilder(builder: (context, c) {
                final w = c.maxWidth >= 900 ? (c.maxWidth - 12) / 2 : c.maxWidth;
                return Wrap(spacing: 12, runSpacing: 12, children: [
                  for (final x in sorted)
                    SizedBox(width: w, child: _ConsultantCard(x)),
                ]);
              }),
            ],
          );
        },
      );
}

class _ConsultantCard extends ConsumerWidget {
  final Consultant c;
  const _ConsultantCard(this.c);

  /// 전화 앱이나 문자 앱을 연다. 보내는 것은 사용자가 한다.
  void _open(String scheme) => launchUrl(
      Uri(scheme: scheme, path: c.phone.replaceAll(RegExp(r'[^\d+]'), '')),
      webOnlyWindowName: '_self');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = c.name.isEmpty ? '이름 없음' : c.name;
    final rows = [
      ('한도', c.limit),
      ('금리', c.rate),
      ('메모', c.note),
      ('답한 문의', c.replied),
      ('마지막 답장', c.lastReply),
    ].where((r) => r.$2.isNotEmpty);
    return GlassCard(
      padding: const EdgeInsets.all(16),
      accent: c.recommended ? AppColors.gold : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
              child: Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(_show(name),
                  style: const TextStyle(
                      fontSize: AppFont.section, fontWeight: FontWeight.w700)),
              if (c.org.isNotEmpty)
                Text(_show(c.org),
                    style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: AppFont.label)),
              if (c.recommended) const Pill('추천', color: AppColors.gold),
              Pill(c.status, color: _statusColor[c.status] ?? AppColors.sky),
            ],
          )),
          RecordMenu(
              onEdit: () => editConsultant(context, ref, c),
              onDelete: () => _deleteConsultant(context, ref, c, name)),
        ]),
        const Gap(4),
        Wrap(
            spacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  onPressed: () => _open('tel'),
                  child: Text(c.phone,
                      style: const TextStyle(
                          color: AppColors.sky,
                          fontSize: AppFont.section,
                          fontWeight: FontWeight.w700))),
              IconButton(
                  tooltip: '전화',
                  onPressed: () => _open('tel'),
                  icon: const Icon(Icons.call_rounded,
                      size: 20, color: AppColors.primary)),
              IconButton(
                  tooltip: '문자',
                  onPressed: () => _open('sms'),
                  icon: const Icon(Icons.sms_rounded,
                      size: 20, color: AppColors.sky)),
            ]),
        for (final (label, value) in rows)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                  width: 72,
                  child: Text(label,
                      style: const TextStyle(
                          color: AppColors.textFaint,
                          fontSize: AppFont.label))),
              Expanded(
                  child: Text(_show(value),
                      style: const TextStyle(fontSize: AppFont.body))),
            ]),
          ),
      ]),
    );
  }
}
