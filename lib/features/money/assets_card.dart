// 자산 한눈에 — 계좌·사업별 잔액을 분류로 묶는다(대시보드 맨 아래에 있던 카드, 2027-01-01 옮김).
// 순자산 = 부채 빼고 다 더한 것 − 부채.
// 잔액은 손으로 고친다 — 그래서 «언제 고쳤는지»를 같이 보여 준다(30일 넘으면 노랗게).
// 줄을 누르면 편집 창(asset_editor.dart) 하나로 수정·삭제까지 끝난다.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';

import '../../core/data/data_providers.dart';
import '../../core/format/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../models/models.dart';
import 'asset_editor.dart';
import 'money_look.dart';

class AssetsCard extends ConsumerWidget {
  const AssetsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final assets = ref.watch(assetsProvider).asData?.value ?? const <Asset>[];
    final cats = assetCategoriesOf(assets).where((c) => assets.any((a) => a.category == c));
    final byCat = {for (final c in cats) c: assets.where((a) => a.category == c).toList()};
    double sum(String c) => (byCat[c] ?? []).fold(0.0, (t, a) => t + a.amount);
    final plusCats = byCat.keys.where((c) => c != '부채' && sum(c) > 0).toList();
    final gross = plusCats.fold(0.0, (t, c) => t + sum(c));
    final debt = sum('부채');
    final net = gross - debt;
    final last = assets.isEmpty
        ? null
        : assets.map((a) => a.updatedAt).reduce((x, y) => x.isAfter(y) ? x : y);

    // ── 위: 자산, 부채, 순자산을 따로(2027-01-02 «자산 표시하고 순자산 표시 따로 따로») ──
    final top = LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 560;
      final stats = [
        _Total('자산', gross, tall: wide),
        _Total('부채', debt,
            tall: wide, minus: debt > 0, color: AppColors.rose),
        _Total('순자산', net, tall: wide),
      ];
      return wide
          ? Row(children: [
              for (final (n, t) in stats.indexed) ...[
                if (n > 0) const Gap(12),
                Expanded(child: t),
              ],
            ])
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final (n, t) in stats.indexed) ...[
                if (n > 0) const Gap(8),
                t,
              ],
            ]);
    });

    // ── 자산이 무엇으로 이뤄졌나 ──
    final bar = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            height: 18,
            child: Row(children: [
              for (final k in plusCats)
                Expanded(
                  flex: (sum(k) / gross * 1000).round().clamp(1, 1000),
                  child: Container(
                    margin: const EdgeInsets.only(right: 2),
                    color: assetColor(k),
                  ),
                ),
            ]),
          ),
        ),
        const Gap(10),
        Wrap(spacing: 14, runSpacing: 6, children: [
          for (final k in plusCats)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                      color: assetColor(k), borderRadius: BorderRadius.circular(3))),
              const Gap(6),
              Text(noDot(k),
                  style: const TextStyle(
                      color: AppColors.textSecondary, fontSize: AppFont.label)),
              const Gap(4),
              Text('${(sum(k) / gross * 100).toStringAsFixed(0)}%',
                  style: const TextStyle(
                      fontSize: AppFont.label, fontWeight: FontWeight.w800)),
            ]),
        ]),
      ],
    );

    // ── 아래: 분류별 칸 ──
    final tiles = [
      for (final k in byCat.keys)
        _AssetTile(
          category: k,
          items: byCat[k]!,
          total: sum(k),
          share: k == '부채' || gross <= 0 ? null : sum(k) / gross,
        ),
    ];
    final grid = LayoutBuilder(builder: (context, c) {
      final cols = c.maxWidth >= 1100
          ? 4
          : c.maxWidth >= 760
              ? 3
              : c.maxWidth >= 460
                  ? 2
                  : 1;
      final rows = <Widget>[];
      for (var i = 0; i < tiles.length; i += cols) {
        if (i > 0) rows.add(const Gap(12));
        rows.add(IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var j = i; j < i + cols; j++) ...[
              if (j > i) const Gap(12),
              Expanded(child: j < tiles.length ? tiles[j] : const SizedBox()),
            ],
          ]),
        ));
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
    });

    return GlassCard(
      accent: AppColors.gold,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader('자산',
              subtitle: last == null ? null : '${Dates.md(last)} 수정',
              trailing: TextButton.icon(
                onPressed: () => showAssetEditor(context),
                style: TextButton.styleFrom(foregroundColor: AppColors.gold),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('추가'),
              )),
          const Gap(14),
          if (assets.isEmpty)
            const EmptyState(
                icon: Icons.account_balance_wallet_outlined,
                message: '계좌마다 잔액을 추가해 보세요')
          else ...[
            top,
            if (gross > 0) ...[const Gap(16), bar],
            const Gap(20),
            grid,
          ],
        ],
      ),
    );
  }
}

/// 자산, 부채, 순자산 중 하나 — 넓으면 세 칸을 나란히, 폰에서는 한 줄씩.
class _Total extends StatelessWidget {
  final String label;
  final double value;
  final bool tall, minus;
  final Color color;
  const _Total(this.label, this.value,
      {required this.tall,
      this.minus = false,
      this.color = AppColors.textPrimary});

  @override
  Widget build(BuildContext context) {
    final name = Text(label,
        style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: AppFont.label,
            fontWeight: FontWeight.w700));
    final amount = WonText(value,
        prefix: minus ? '−' : '',
        style: TextStyle(
            fontSize: tall ? AppFont.display : AppFont.title,
            fontWeight: FontWeight.w900,
            color: color));
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: tall ? 12 : 10),
      decoration: BoxDecoration(
          color: AppColors.surfaceAlt, borderRadius: BorderRadius.circular(12)),
      child: tall
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [name, const Gap(2), amount])
          : Row(children: [name, const Spacer(), amount]),
    );
  }
}

/// 분류 한 칸 — 색 띠 · 합계 크게 · 항목 목록 · 「+」.
class _AssetTile extends StatelessWidget {
  final String category;
  final List<Asset> items;
  final double total;
  final double? share;
  const _AssetTile(
      {required this.category, required this.items, required this.total, this.share});

  @override
  Widget build(BuildContext context) {
    final color = assetColor(category);
    final debt = category == '부채';
    return Container(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(height: 4, color: color),
          // 머리 — 누르면 분류 이름 바꾸기·삭제
          InkWell(
            onTap: () => showCategoryEditor(context, category, items.length),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Text(noDot(category),
                        style: TextStyle(
                            color: color,
                            fontSize: AppFont.label,
                            fontWeight: FontWeight.w800)),
                    const Spacer(),
                    if (share != null)
                      Text('${(share! * 100).toStringAsFixed(0)}%',
                          style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: AppFont.caption,
                              fontWeight: FontWeight.w700)),
                  ]),
                  const Gap(4),
                  WonText(total,
                      prefix: debt ? '−' : '',
                      style: TextStyle(
                          fontSize: AppFont.title,
                          fontWeight: FontWeight.w900,
                          color: debt ? AppColors.rose : AppColors.textPrimary)),
                ],
              ),
            ),
          ),
          Container(height: 1, color: color.withValues(alpha: 0.18)),
          const Gap(4),
          for (final a in items) _AssetRow(a: a, onTap: () => showAssetEditor(context, asset: a)),
          const Spacer(),
          InkWell(
            onTap: () => showAssetEditor(context, category: category),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
              child: Row(children: [
                Icon(Icons.add_rounded, size: 15, color: color.withValues(alpha: 0.8)),
                const Gap(4),
                Text('추가',
                    style: TextStyle(
                        color: color.withValues(alpha: 0.8),
                        fontSize: AppFont.caption,
                        fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class _AssetRow extends StatelessWidget {
  final Asset a;
  final VoidCallback onTap;
  const _AssetRow({required this.a, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final days = DateTime.now().difference(a.updatedAt).inDays;
    final empty = a.amount == 0;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Row(children: [
          Expanded(
            child: Text(noDot(a.name),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: AppColors.textSecondary, fontSize: AppFont.label)),
          ),
          // 30일 넘게 안 고친 잔액 — 지금 숫자가 아닐 수 있다.
          if (!empty && days > 30) ...[
            Text('$days일 전',
                style: const TextStyle(color: AppColors.gold, fontSize: AppFont.micro)),
            const Gap(6),
          ],
          if (empty)
            const Text('—',
                style: TextStyle(
                    fontSize: AppFont.label,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textFaint))
          else
            WonText(a.amount,
                unit: false,
                style: const TextStyle(
                    fontSize: AppFont.label, fontWeight: FontWeight.w700)),
        ]),
      ),
    );
  }
}
