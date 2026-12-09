import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/data/data_providers.dart';
import '../../core/edit/builtin_crud.dart';
import '../../core/edit/builtin_specs.dart';
import '../../core/format/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/module_page.dart';
import '../../models/models.dart';
import 'content_blog.dart';
import 'content_campaigns.dart';
import 'shorts_calendar.dart';
import 'shorts_coupang.dart';
import 'shorts_trend.dart';
import 'shorts_ypp.dart';

const _insta = Color(0xFFE1306C);
const _coupangC = Color(0xFFE94F37);
const _campaignC = AppColors.gold;
const _blogC = Color(0xFF03C75A); // 네이버 초록

/// 팔로워 수 표기 (1.2만 / 350만 / 8,500).
String _followers(double v) {
  if (v >= 10000) {
    final man = v / 10000;
    final t = man >= 100 ? man.toStringAsFixed(0) : man.toStringAsFixed(1);
    return '${t.endsWith('.0') ? t.substring(0, t.length - 2) : t}만';
  }
  return v.round().toString().replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
}

/// «콘텐츠» 메뉴(옛 Shorts) — 체험단 · Shorts · 블로그 세 탭.
///
/// 2026-12-09 사용자: «shorts탭에 체험단이랑 shorts랑 블로그 각각 탭 하나씩 해서 볼 수 있게 해주고
/// 메뉴명을 그거 3개다 아우를 수 있는걸로». 주소는 /shorts 그대로(메뉴 숨김 설정·대시보드 링크).
class ShortsScreen extends ConsumerStatefulWidget {
  const ShortsScreen({super.key});

  @override
  ConsumerState<ShortsScreen> createState() => _ShortsScreenState();
}

class _ShortsScreenState extends ConsumerState<ShortsScreen> {
  int _section = 0; // 0=체험단 · 1=Shorts · 2=블로그
  int _tab = 0; // Shorts 안: 0=내 채널 · 1=롤모델 · 2=편성표 · 3=쿠팡

  @override
  Widget build(BuildContext context) {
    final shortsColor = switch (_tab) {
      0 => AppColors.rose,
      1 => _insta,
      2 => AppColors.gold,
      _ => _coupangC,
    };
    return ModulePage(
      title: '콘텐츠',
      icon: Icons.video_library_rounded,
      color: switch (_section) {
        0 => _campaignC,
        1 => shortsColor,
        _ => _blogC,
      },
      // «내 채널»은 수익화 카드 + 추이 + 총 요약만 보여 줘서 추가 버튼이 없다(12/03).
      action: _section != 1
          ? null
          : _tab == 1
              ? AddButton(
                  color: _insta,
                  label: '롤모델',
                  onTap: () =>
                      editBuiltinRecord(context, ref, referenceAccountSpec))
              : _tab == 2
                  ? AddButton(
                      color: AppColors.rose,
                      label: '편성',
                      onTap: () =>
                          editBuiltinRecord(context, ref, shortsSlotSpec))
                  : null,
      children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          ModuleTab(
              label: '체험단',
              icon: Icons.card_giftcard_rounded,
              color: _campaignC,
              selected: _section == 0,
              onTap: () => setState(() => _section = 0)),
          ModuleTab(
              label: 'Shorts',
              icon: Icons.play_circle_fill_rounded,
              color: AppColors.rose,
              selected: _section == 1,
              onTap: () => setState(() => _section = 1)),
          ModuleTab(
              label: '블로그',
              icon: Icons.edit_note_rounded,
              color: _blogC,
              selected: _section == 2,
              onTap: () => setState(() => _section = 2)),
        ]),
        const Gap(18),
        if (_section == 0) const CampaignsTab(),
        if (_section == 2) const BlogTab(),
        if (_section == 1) ...[
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final (i, label, icon, color) in [
              (0, '내 채널', Icons.play_circle_fill_rounded, AppColors.rose),
              (1, '롤모델', Icons.star_rounded, _insta),
              (2, '편성표', Icons.calendar_month_rounded, AppColors.gold),
              (3, '쿠팡', Icons.shopping_bag_rounded, _coupangC),
            ])
              ChoicePill(
                  label: label,
                  icon: icon,
                  color: color,
                  selected: _tab == i,
                  onTap: () => setState(() => _tab = i)),
          ]),
          const Gap(16),
          if (_tab == 3) const CoupangGuide(),
          if (_tab == 2) const ShortsCalendar(),
          if (_tab == 1) const _RoleModelList(),
          if (_tab == 0) ..._myChannels(),
        ],
      ],
    );
  }

  /// Shorts «내 채널» — 채널별 수익화 진행(12/03) → 채널 추이(12/09) → 총 요약.
  List<Widget> _myChannels() => [
        const YppProgressCard(),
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

/// 롤모델 계정 목록 — 플랫폼별 필터 + 링크 열기.
class _RoleModelList extends ConsumerStatefulWidget {
  const _RoleModelList();

  @override
  ConsumerState<_RoleModelList> createState() => _RoleModelListState();
}

class _RoleModelListState extends ConsumerState<_RoleModelList> {
  String _platform = '전체';

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(referenceAccountsProvider);
    return async.when(
      loading: AsyncStatus.loading,
      error: AsyncStatus.error,
      data: (all) {
        if (all.isEmpty) {
          return const EmptyState(
            icon: Icons.star_outline_rounded,
            message: '롤모델 계정이 없어요.\n벤치마킹할 인스타·유튜브 계정을 추가하세요.',
          );
        }
        final platforms = <String>{for (final a in all) a.platform}.toList()
          ..sort();
        final list = _platform == '전체'
            ? all
            : all.where((a) => a.platform == _platform).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              _pf('전체', all.length),
              for (final p in platforms)
                _pf(p, all.where((a) => a.platform == p).length),
            ]),
            const Gap(14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final a in list)
                  _RoleModelCard(
                    acct: a,
                    onEdit: () => editBuiltinRecord(
                        context, ref, referenceAccountSpec,
                        initial: {
                          'name': a.name,
                          'platform': a.platform,
                          'url': a.url,
                          'category': a.category,
                          'followers': a.followers,
                          'memo': a.memo,
                        },
                        id: a.id),
                    onDelete: () => deleteBuiltinRecord(
                        context, ref, referenceAccountSpec, a.id,
                        name: a.name),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _pf(String label, int n) {
    final sel = _platform == label;
    return InkWell(
      onTap: () => setState(() => _platform = label),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: BoxDecoration(
          color: sel ? _insta.withValues(alpha: 0.18) : Colors.transparent,
          border: Border.all(
              color: sel ? _insta : AppColors.border, width: sel ? 1.4 : 1),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text('$label $n',
            style: TextStyle(
                color: sel ? _insta : AppColors.textSecondary,
                fontSize: AppFont.label,
                fontWeight: FontWeight.w700)),
      ),
    );
  }
}

class _RoleModelCard extends StatelessWidget {
  final ReferenceAccount acct;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  const _RoleModelCard(
      {required this.acct, required this.onEdit, required this.onDelete});

  static const _pfColor = {
    'Instagram': _insta,
    'YouTube': AppColors.rose,
    'TikTok': AppColors.sky,
  };
  static const _pfIcon = {
    'Instagram': Icons.camera_alt_rounded,
    'YouTube': Icons.smart_display_rounded,
    'TikTok': Icons.music_note_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final c = _pfColor[acct.platform] ?? AppColors.textFaint;
    final hasUrl = (acct.url ?? '').isNotEmpty;
    return InkWell(
      onTap: hasUrl ? () => _openLink(acct.url!) : null,
      onLongPress: onEdit,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 7, 6, 7),
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border.all(color: c.withValues(alpha: 0.4)),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(_pfIcon[acct.platform] ?? Icons.public_rounded,
              size: 14, color: c),
          const Gap(6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 170),
            child: Text(acct.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: AppFont.label, fontWeight: FontWeight.w700)),
          ),
          if (acct.followers > 0) ...[
            const Gap(6),
            Text(_followers(acct.followers),
                style: const TextStyle(
                    color: AppColors.textFaint, fontSize: AppFont.micro)),
          ],
          if (hasUrl) ...[
            const Gap(5),
            Icon(Icons.open_in_new_rounded, size: 12, color: c),
          ],
          const Gap(2),
          PopupMenuButton<String>(
            padding: EdgeInsets.zero,
            splashRadius: 14,
            constraints: const BoxConstraints(minWidth: 90),
            color: AppColors.surfaceAlt,
            onSelected: (v) => v == 'edit' ? onEdit() : onDelete(),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'edit', height: 36, child: Text('수정')),
              PopupMenuItem(value: 'delete', height: 36, child: Text('삭제')),
            ],
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 3, vertical: 2),
              child: Icon(Icons.more_horiz_rounded,
                  color: AppColors.textFaint, size: 15),
            ),
          ),
        ]),
      ),
    );
  }
}

/// 웹에서 새 탭으로 링크 열기. (Flutter web 은 webOnlyWindowName 없으면 새 창이 안 열린다)
Future<void> _openLink(String url) async {
  var u = url.trim();
  if (!u.startsWith('http')) u = 'https://$u';
  await launchUrl(
    Uri.parse(u),
    mode: LaunchMode.externalApplication,
    webOnlyWindowName: '_blank',
  );
}
