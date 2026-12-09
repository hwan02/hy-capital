import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';

import '../../core/data/data_providers.dart';
import '../../core/format/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/module_page.dart';
import 'content_blog.dart';
import 'content_campaigns.dart';
import 'shorts_trend.dart';
import 'shorts_ypp.dart';

const _campaignC = AppColors.gold;
const _blogC = Color(0xFF03C75A); // 네이버 초록

/// «콘텐츠» 메뉴(옛 Shorts) — 체험단 · Shorts · 블로그 세 탭.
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
  int _section = 1; // 0=체험단 · 1=Shorts(처음 열면, 12/09) · 2=블로그

  @override
  Widget build(BuildContext context) {
    return ModulePage(
      title: '콘텐츠',
      icon: Icons.video_library_rounded,
      color: switch (_section) {
        0 => _campaignC,
        1 => AppColors.rose,
        _ => _blogC,
      },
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
        if (_section == 1) ..._myChannels(),
      ],
    );
  }

  /// 콘텐츠 › Shorts 탭 — 채널별 수익화 진행(12/03) → 채널 추이(12/09) → 총 요약.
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
