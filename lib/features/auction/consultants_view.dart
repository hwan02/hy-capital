import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/supabase/supabase_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';

/// 대출 문의에 답장을 준 상담사 한 명.
class Consultant {
  final String name, org, phone, status, limit, rate, note, lastReply;
  final bool recommended;

  Consultant.fromMap(Map<String, dynamic> m)
      : name = _text(m['name']),
        org = _text(m['org']),
        phone = _text(m['phone']),
        status = _text(m['status']),
        limit = _text(m['limit']),
        rate = _text(m['rate']),
        note = _text(m['note']),
        lastReply = _text(m['last_reply']),
        recommended = m['recommended'] == true;

  /// 화면 글자에는 중간점을 쓰지 않는다.
  static String _text(Object? v) =>
      '${v ?? ''}'.trim().replaceAll(RegExp(r'\s*·\s*'), ', ');
}

const _statusColor = {
  '가능': AppColors.primary,
  '조건부': AppColors.gold,
  '통화 필요': AppColors.sky,
  '어려움': AppColors.rose,
};

/// 이름과 번호가 남의 개인정보라 공개 저장소에 넣지 않는다. 비공개 버킷의 내 폴더(0021 정책)에서만 읽는다.
/// 넣는 법: scripts/loan_consultants.py
final consultantsProvider =
    FutureProvider.autoDispose<List<Consultant>>((ref) async {
  final uid = ref.watch(currentUserProvider.select((u) => u?.id));
  if (uid == null) throw '로그인이 필요해요';
  try {
    final bytes = await ref.watch(supabaseProvider).storage.from('knowledge').download(
        '$uid/settings/loan_consultants.json',
        queryParams: {'t': '${DateTime.now().millisecondsSinceEpoch}'});
    return [
      for (final m in jsonDecode(utf8.decode(bytes)) as List)
        Consultant.fromMap(Map<String, dynamic>.from(m as Map))
    ];
  } on StorageException catch (e) {
    if (e.statusCode == '404' || e.message.contains('not_found')) return [];
    rethrow;
  }
});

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
                icon: Icons.support_agent_rounded, message: '상담사가 아직 없어요.');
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

class _ConsultantCard extends StatelessWidget {
  final Consultant c;
  const _ConsultantCard(this.c);

  /// 전화 앱이나 문자 앱을 연다. 보내는 것은 사용자가 한다.
  void _open(String scheme) => launchUrl(
      Uri(scheme: scheme, path: c.phone.replaceAll(RegExp(r'[^\d+]'), '')),
      webOnlyWindowName: '_self');

  @override
  Widget build(BuildContext context) {
    final rows = [
      ('한도', c.limit),
      ('금리', c.rate),
      ('메모', c.note),
      ('마지막 답장', c.lastReply),
    ].where((r) => r.$2.isNotEmpty);
    return GlassCard(
      padding: const EdgeInsets.all(16),
      accent: c.recommended ? AppColors.gold : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(c.name,
                  style: const TextStyle(
                      fontSize: AppFont.section, fontWeight: FontWeight.w700)),
              if (c.org.isNotEmpty)
                Text(c.org,
                    style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: AppFont.label)),
              if (c.recommended) const Pill('추천', color: AppColors.gold),
              Pill(c.status, color: _statusColor[c.status] ?? AppColors.sky),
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
                  child: Text(value,
                      style: const TextStyle(fontSize: AppFont.body))),
            ]),
          ),
      ]),
    );
  }
}
