import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';

import '../data/data_providers.dart';
import '../theme/app_theme.dart';

/// 모듈 화면 공통 래퍼: 최대폭 제한 + 헤더 + 당겨서 새로고침.
class ModulePage extends ConsumerStatefulWidget {
  final String title;
  final String? subtitle;
  final IconData icon;
  final Color color;
  final List<Widget> children;

  /// [children] 대신 — 긴 목록 화면용. 화면에 보이는 줄만 만들어서
  /// 수백 건짜리 목록도 들어갈 때·고칠 때 멈추지 않는다(경공매 달력).
  final List<Widget>? slivers;
  final Widget? action;

  /// 화면 우하단에 고정되는 버튼. 페이지가 길어도 스크롤 없이 누를 수 있다.
  final Widget? fab;

  /// 머리 새로고침(·당겨서 새로고침) 때 invalidateAll 말고 더 할 일 — 예) 콘텐츠: 맥에 원본 다시 읽기 요청.
  final VoidCallback? onRefresh;
  final double maxWidth;

  const ModulePage({
    super.key,
    required this.title,
    this.subtitle,
    required this.icon,
    required this.color,
    this.children = const [],
    this.slivers,
    this.action,
    this.fab,
    this.onRefresh,
    this.maxWidth = 1100,
  });

  @override
  ConsumerState<ModulePage> createState() => _ModulePageState();
}

/// 이만큼 내려가면 오른쪽 아래에 «TOP» 버튼이 뜬다.
const _kTopShowAt = 600.0;

class _ModulePageState extends ConsumerState<ModulePage> {
  // 모든 화면 공통 «TOP» 버튼(2026-12-17 사용자 «TOP 버튼 하나 플로팅으로 띄워줘라 오른쪽 아래에»).
  final _scroll = ScrollController();
  final _showTop = ValueNotifier(false);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() => _showTop.value = _scroll.hasClients && _scroll.offset > _kTopShowAt);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _showTop.dispose();
    super.dispose();
  }

  void _toTop() => _scroll.animateTo(0,
      duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic);

  @override
  Widget build(BuildContext context) {
    final w0 = widget;
    final (title, subtitle, icon, color, children, slivers, action, fab, onRefresh, maxWidth) = (
      w0.title, w0.subtitle, w0.icon, w0.color, w0.children, w0.slivers, w0.action, w0.fab,
      w0.onRefresh, w0.maxWidth,
    );
    final header = Row(
      children: [
        Container(
          height: 44,
          width: 44,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: color, size: 24),
        ),
        const Gap(14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: AppFont.display,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                ),
              ),
              if (subtitle != null) ...[
                const Gap(3),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: AppFont.label,
                  ),
                ),
              ],
            ],
          ),
        ),
        IconButton(
          tooltip: '새로고침',
          onPressed: () {
            invalidateAll(ref);
            onRefresh?.call();
          },
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.refresh_rounded,
              size: 18, color: AppColors.textFaint),
        ),
        if (action != null) action,
      ],
    );

    // 텍스트 드래그 선택·복사 허용 (웹 기본은 선택 불가).
    final page = SelectionArea(
      child: LayoutBuilder(builder: (context, c) {
        // 좁은 화면(모바일)은 여백을 줄여 거의 꽉 차게, 넓은 화면은 90% 폭.
        final narrow = c.maxWidth < 700;
        final w = narrow ? c.maxWidth : (c.maxWidth * 0.9).clamp(0.0, maxWidth);
        final pad = narrow ? 14.0 : 24.0;
        if (slivers != null) {
          // 긴 목록 화면 — 보이는 줄만 만든다. 폭·여백은 아래 ListView 와 같게.
          final inner = w.clamp(0.0, c.maxWidth - pad * 2);
          final side = (c.maxWidth - inner) / 2;
          return CustomScrollView(controller: _scroll, slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side, pad, side, 24),
              sliver: SliverToBoxAdapter(child: header),
            ),
            for (final s in slivers)
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: side),
                sliver: s,
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 60)),
          ]);
        }
        return ListView(
          controller: _scroll,
          padding: EdgeInsets.fromLTRB(pad, pad, pad, 60),
          children: [
            Center(
              child: SizedBox(
                width: w,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [header, const Gap(24), ...children],
                ),
              ),
            ),
          ],
        );
      }),
    );

    // 당겨서 새로고침은 «터치 화면»에서만. 데스크톱에서는 휠로 목록 맨 위를
    // 넘길 때 실수로 발동해 전체 데이터가 다시 로드되고 화면이 깜빡인다.
    final width = MediaQuery.of(context).size.width;
    final body = width < 700
        ? RefreshIndicator(
            onRefresh: () async {
              invalidateAll(ref);
              onRefresh?.call();
            }, child: page)
        : page;

    final top = ValueListenableBuilder<bool>(
      valueListenable: _showTop,
      builder: (context, show, _) => AnimatedScale(
        scale: show ? 1 : 0,
        duration: const Duration(milliseconds: 180),
        child: FloatingActionButton.small(
          heroTag: null,
          tooltip: '맨 위로',
          onPressed: show ? _toTop : null,
          backgroundColor: AppColors.surface,
          foregroundColor: AppColors.textPrimary,
          shape: const CircleBorder(side: BorderSide(color: AppColors.border)),
          child: const Text('TOP',
              style: TextStyle(fontSize: AppFont.micro, fontWeight: FontWeight.w800)),
        ),
      ),
    );
    return Stack(children: [
      body,
      // 화면 버튼(fab)이 있으면 그 위에 얹는다.
      Positioned(right: 18, bottom: 22, child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [top, if (fab != null) ...[const Gap(12), fab]],
      )),
    ]);
  }
}

/// 반응형 그리드: 화면 폭에 따라 열 수 자동 조정.
class ResponsiveGrid extends StatelessWidget {
  final List<Widget> children;
  final double minTileWidth;
  final double spacing;
  final double ratio;

  const ResponsiveGrid({
    super.key,
    required this.children,
    this.minTileWidth = 220,
    this.spacing = 14,
    this.ratio = 1.5,
  });

  @override
  Widget build(BuildContext context) {
    // 높이는 내용에 맞춰 자동(Wrap) → 타일이 절대 넘치지 않는다.
    return LayoutBuilder(
      builder: (context, c) {
        var cols = (c.maxWidth / minTileWidth).floor().clamp(1, 6);
        // 항목 수보다 열이 많으면 낭비 → 항목 수에 맞춰 꽉 차게.
        if (children.isNotEmpty && cols > children.length) cols = children.length;
        final w = (c.maxWidth - spacing * (cols - 1)) / cols;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final child in children) SizedBox(width: w, child: child),
          ],
        );
      },
    );
  }
}
