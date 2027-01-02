// 돈 관리 — 종합 탭. 세 주머니를 모아 «얼마 들어와서 어디로 가나»를 먼저 보고,
// 그 밑에 할부와 빚의 기한, 자산.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';

import '../../core/data/data_providers.dart';
import '../../core/format/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../models/models.dart';
import 'asset_editor.dart';
import 'assets_card.dart';
import 'money_edit.dart';
import 'money_look.dart';
import 'money_math.dart';

class OverviewTab extends StatelessWidget {
  final MoneyMonth m;
  final ValueChanged<MoneyPool> onPool;
  final SpentSetter onSpent;
  const OverviewTab(this.m,
      {super.key, required this.onPool, required this.onSpent});

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _TotalCard(m, onPool),
          const Gap(14),
          _FlowCard(m, onPool, onSpent),
          const Gap(14),
          LayoutBuilder(builder: (context, c) {
            final cards = [_InstallmentsCard(m, onSpent), const _DebtsCard()];
            if (c.maxWidth < 760) {
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [cards[0], const Gap(14), cards[1]]);
            }
            return IntrinsicHeight(
              child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: cards[0]),
                    const Gap(14),
                    Expanded(child: cards[1]),
                  ]),
            );
          }),
          const Gap(14),
          const AssetsCard(),
        ],
      );
}

// ══════════════════════════════════════════════════════════════
// 들어온 돈 — 합계와 주머니 셋
// ══════════════════════════════════════════════════════════════

class _TotalCard extends StatelessWidget {
  final MoneyMonth m;
  final ValueChanged<MoneyPool> onPool;
  const _TotalCard(this.m, this.onPool);

  @override
  Widget build(BuildContext context) {
    final head = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('${m.month.month}월에 들어온 돈', style: kSub),
        const Gap(2),
        WonText(m.income,
            style: const TextStyle(
                fontSize: AppFont.hero,
                fontWeight: FontWeight.w900,
                height: 1.15)),
        const Gap(4),
        Wrap(spacing: 14, runSpacing: 4, children: [
          LabeledWon('나눈 돈', m.planned),
          LabeledWon('보낸 돈', m.sent),
        ]),
      ],
    );
    return GlassCard(
      child: LayoutBuilder(builder: (context, c) {
        final row = c.maxWidth >= 640;
        final tiles = [
          for (final p in m.pools.values)
            _PoolTile(p, tall: row, onTap: () => onPool(p.pool)),
        ];
        final pools = row
            ? IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (n, t) in tiles.indexed) ...[
                      if (n > 0) const Gap(12),
                      Expanded(child: t),
                    ],
                  ],
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (n, t) in tiles.indexed) ...[
                    if (n > 0) const Gap(8),
                    t,
                  ],
                ],
              );
        return c.maxWidth >= 900
            ? Row(children: [
                SizedBox(width: 220, child: head),
                const Gap(20),
                Expanded(child: pools),
              ])
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [head, const Gap(16), pools]);
      }),
    );
  }
}

/// 주머니 하나 — 누르면 그 탭으로.
class _PoolTile extends StatelessWidget {
  final PoolMonth p;

  /// 셋을 나란히 놓을 때(높이가 정해져 있다). 폰에서는 한 줄씩 쌓는다.
  final bool tall;
  final VoidCallback onTap;
  const _PoolTile(this.p, {required this.tall, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = p.pool.color;
    final notes = [
      // 주머니끼리 옮긴 돈 — 셋을 더해도 위 합계와 안 맞는 까닭이 여기 보인다.
      for (final g in p.groups)
        if (g.movesTo case final to?) LabeledWon('${to.label}으로', g.planned),
      if (p.goal case final goal? when goal > 0) LabeledWon('목표', goal),
    ];
    final name = Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(p.pool.icon, size: 16, color: color),
      const Gap(7),
      Text(p.pool.label,
          style: const TextStyle(
              fontSize: AppFont.body, fontWeight: FontWeight.w800)),
      if (p.guessed) ...[
        const Gap(8),
        const Pill('예상', color: AppColors.gold),
      ],
    ]);
    final amount = WonText(p.income,
        style: TextStyle(
            fontSize: tall ? AppFont.display : AppFont.section,
            fontWeight: FontWeight.w800));
    final progress = Row(children: [
      Expanded(
        child: ProgressBar(
            value: p.lineCount == 0 ? 0 : p.doneCount / p.lineCount,
            color: color,
            track: AppColors.border,
            height: 5),
      ),
      const Gap(10),
      Text('확인 ${p.doneCount}/${p.lineCount}', style: kFaint),
    ]);
    const chevron =
        Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.textFaint);
    return Material(
      color: AppColors.surfaceAlt,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: EdgeInsets.fromLTRB(14, tall ? 12 : 10, 10, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                name,
                const Spacer(),
                if (!tall) amount,
                chevron,
              ]),
              if (tall) ...[const Gap(4), amount],
              if (notes.isNotEmpty) ...[
                const Gap(2),
                Wrap(spacing: 12, runSpacing: 2, children: notes),
              ],
              const Gap(10),
              if (tall) const Spacer(),
              Padding(padding: const EdgeInsets.only(right: 4), child: progress),
            ],
          ),
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════
// 어디로 가나
// ══════════════════════════════════════════════════════════════

class _FlowCard extends ConsumerStatefulWidget {
  final MoneyMonth m;
  final ValueChanged<MoneyPool> onPool;
  final SpentSetter onSpent;
  const _FlowCard(this.m, this.onPool, this.onSpent);

  @override
  ConsumerState<_FlowCard> createState() => _FlowCardState();
}

class _FlowCardState extends ConsumerState<_FlowCard> {
  /// 펴 둔 묶음.
  final _open = <String>{};

  @override
  Widget build(BuildContext context) {
    final m = widget.m;
    final all = m.groups.fold(0.0, (s, g) => s + g.total);
    final whole = math.max(all, m.income); // 더 나눴으면 나눈 돈이 100%
    final top = m.groups.fold(0.0, (s, g) => math.max(s, g.total));
    final pools = [
      for (final p in MoneyPool.values)
        if (m.groups.any((g) => (g.by[p] ?? 0) > 0)) p,
    ];
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader('어디로 가나'),
          if (m.groups.isEmpty)
            const EmptyState(
                icon: Icons.call_split_rounded, message: '나눈 돈이 아직 없습니다')
          else ...[
            if (pools.length > 1) ...[
              const Gap(8),
              Wrap(spacing: 14, runSpacing: 6, children: [
                for (final p in pools)
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    PoolDot(p),
                    const Gap(6),
                    Text(p.label, style: kSub),
                  ]),
              ]),
            ],
            const Gap(12),
            LayoutBuilder(builder: (context, c) {
              Widget row(FlowGroup g) => _FlowRow(
                    g,
                    top: top,
                    whole: whole,
                    wide: c.maxWidth >= 560,
                    open: _open.contains(g.name),
                    onTap: g.lines.isEmpty
                        ? null
                        : () => setState(() => _open.contains(g.name)
                            ? _open.remove(g.name)
                            : _open.add(g.name)),
                    onPool: widget.onPool,
                    onSpent: widget.onSpent,
                  );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final s in m.sections) ...[
                    _KindRow(s, whole: whole),
                    for (final g in s.groups) row(g),
                    const Gap(10),
                  ],
                  if (m.left case final left?) ...[
                    const Divider(height: 1, color: AppColors.border),
                    const Gap(4),
                    row(left),
                  ],
                ],
              );
            }),
            if (m.income > 0) ...[
              const Gap(8),
              _EmergencyLine(m),
            ],
          ],
        ],
      ),
    );
  }
}

/// 갈래 줄 — 고정비, 변동비, 저축과 투자.
class _KindRow extends StatelessWidget {
  final FlowSection s;
  final double whole;
  const _KindRow(this.s, {required this.whole});

  @override
  Widget build(BuildContext context) {
    const big =
        TextStyle(fontSize: AppFont.section, fontWeight: FontWeight.w800);
    return Container(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.border))),
      child: Row(children: [
        Expanded(
          child: Wrap(
            spacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(s.kind.label, style: big),
              Text('확인 ${s.doneCount}/${s.lineCount}', style: kFaint),
            ],
          ),
        ),
        WonText(s.planned, unit: false, style: big),
        SizedBox(
            width: 50,
            child: Text(pctOf(s.planned, whole),
                textAlign: TextAlign.right, style: kFaint)),
        const SizedBox(width: 24),
      ]),
    );
  }
}

class _FlowRow extends ConsumerWidget {
  final FlowGroup g;

  /// 가장 큰 묶음(막대 길이의 기준)과 전체(% 의 기준).
  final double top, whole;
  final bool wide, open;
  final VoidCallback? onTap;
  final ValueChanged<MoneyPool> onPool;
  final SpentSetter onSpent;
  const _FlowRow(this.g,
      {required this.top,
      required this.whole,
      required this.wide,
      required this.open,
      required this.onTap,
      required this.onPool,
      required this.onSpent});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final label = MoneyKind.groupLabel(g.name);
    final name = Text(label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
            fontSize: AppFont.body, fontWeight: FontWeight.w700));
    final amount = WonText(g.total,
        unit: false,
        style: const TextStyle(
            fontSize: AppFont.body, fontWeight: FontWeight.w800));
    final pct = SizedBox(
        width: 50,
        child: Text(pctOf(g.total, whole),
            textAlign: TextAlign.right, style: kFaint));
    final arrow = SizedBox(
      width: 24,
      child: onTap == null
          ? null
          : Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
              size: 18, color: AppColors.textFaint),
    );
    final bar = Tooltip(
      message: [
        '$label ${ref.won(g.total)}',
        for (final e in g.by.entries) '${e.key.label} ${ref.won(e.value)}',
      ].join('\n'),
      child: _Bar(g.by, top: top),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: wide ? 7 : 8),
            child: wide
                ? Row(children: [
                    SizedBox(width: 92, child: name),
                    Expanded(child: bar),
                    SizedBox(
                        width: 76,
                        child: Align(
                            alignment: Alignment.centerRight, child: amount)),
                    pct,
                    arrow,
                  ])
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(children: [
                        Expanded(child: name),
                        amount,
                        pct,
                        arrow,
                      ]),
                      const Gap(6),
                      bar,
                    ],
                  ),
          ),
        ),
        if (open)
          Padding(
            padding: EdgeInsets.fromLTRB(wide ? 92 : 0, 0, 0, 8),
            child: Column(children: [
              for (final l in g.lines)
                InkWell(
                  onTap: () => onPool(l.item.pool),
                  borderRadius: BorderRadius.circular(8),
                  child: Row(children: [
                    PoolDot(l.item.pool),
                    const Gap(8),
                    Expanded(
                      child: Wrap(
                        spacing: 9,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(noDot(l.item.name),
                              style: const TextStyle(
                                  fontSize: AppFont.label,
                                  fontWeight: FontWeight.w600)),
                          if ((l.item.place ?? '').isNotEmpty)
                            Text(noDot(l.item.place!), style: kFaint),
                          if (l.goal case final goal?)
                            LabeledWon('목표', goal, unit: false),
                          if (SentNote.on(l)) SentNote(l),
                        ],
                      ),
                    ),
                    const Gap(8),
                    WonText(l.planned,
                        unit: false,
                        style: const TextStyle(
                            fontSize: AppFont.label,
                            fontWeight: FontWeight.w700)),
                    // 위 % 와 화살표 자리 — 금액이 묶음 금액과 세로로 맞는다.
                    SizedBox(
                        width: 74,
                        child: Align(
                            alignment: Alignment.centerRight,
                            child: SpentCheck(l, onSpent: onSpent))),
                  ]),
                ),
            ]),
          ),
      ],
    );
  }
}

/// 주머니 색으로 쌓은 가로 막대. 바닥(왼쪽)은 각지고 끝만 둥글다.
class _Bar extends StatelessWidget {
  final Map<MoneyPool, double> by;
  final double top;
  const _Bar(this.by, {required this.top});

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final parts = [
          for (final p in MoneyPool.values)
            if ((by[p] ?? 0) > 0) (p, by[p]!),
        ];
        final total = parts.fold(0.0, (s, e) => s + e.$2);
        if (total <= 0 || top <= 0) return const SizedBox(height: 14);
        final gaps = 2.0 * (parts.length - 1);
        // 아주 작은 조각도 2px 는 보이게 하느라 넘칠 수 있어 조금 남긴다.
        final w = math.max(0.0, (c.maxWidth - 6) * total / top - gaps);
        return Row(children: [
          for (final (n, (pool, v)) in parts.indexed) ...[
            if (n > 0) const SizedBox(width: 2),
            Container(
              height: 14,
              width: math.max(2, w * v / total),
              decoration: BoxDecoration(
                color: pool.color,
                borderRadius: n == parts.length - 1
                    ? const BorderRadius.horizontal(right: Radius.circular(4))
                    : null,
              ),
            ),
          ],
        ]);
      });
}

/// 시트의 노란 칸 — 들어온 돈의 10%는 무조건 비상금.
class _EmergencyLine extends ConsumerWidget {
  final MoneyMonth m;
  const _EmergencyLine(this.m);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final short = m.income * kEmergencyShare - m.emergency;
    final ok = short < 1;
    return Container(
      padding: const EdgeInsets.only(top: 12),
      decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.border))),
      child: Wrap(
        spacing: 12,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(ok ? Icons.verified_rounded : Icons.error_outline_rounded,
                size: 16, color: ok ? AppColors.primary : AppColors.gold),
            const Gap(6),
            const Text('비상금 10%',
                style: TextStyle(
                    fontSize: AppFont.label, fontWeight: FontWeight.w800)),
          ]),
          LabeledWon('지금', m.emergency),
          Text(pctOf(m.emergency, m.income), style: kSub),
          if (!ok)
            Text('${ref.won(short)} 모자람',
                style: const TextStyle(
                    color: AppColors.gold,
                    fontSize: AppFont.label,
                    fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════
// 할부와 빚 — 언제까지, 얼마 남았나
// ══════════════════════════════════════════════════════════════

const _rowName = TextStyle(fontSize: AppFont.body, fontWeight: FontWeight.w700);

/// 할부와 빚 카드의 제목 줄 — 한쪽에만 «+»가 있어도 높이가 같게.
Widget _cardHead(String title, Widget? trailing) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 34),
    child: SectionHeader(title, trailing: trailing));

class _InstallmentsCard extends ConsumerWidget {
  final MoneyMonth m;
  final SpentSetter onSpent;
  const _InstallmentsCard(this.m, this.onSpent);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = m.installments;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _cardHead(
              '할부',
              list.isEmpty
                  ? null
                  : LabeledWon(
                      '한 달에', list.fold(0.0, (s, l) => s + l.planned))),
          const Gap(4),
          if (list.isEmpty)
            const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('나가는 할부가 없습니다', style: kSub)),
          for (final l in list) _InstallmentRow(l, m.month, onSpent),
        ],
      ),
    );
  }
}

/// 할부 한 줄 — 이 달 것을 확인하면 그만큼 낸 것으로 친다.
class _InstallmentRow extends ConsumerWidget {
  final PoolLine l;
  final DateTime month;
  final SpentSetter onSpent;
  const _InstallmentRow(this.l, this.month, this.onSpent);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final i = l.item;
    final round = i.roundIn(month);
    final paidNow = round != null && l.done;
    final paid = round == null ? 0 : round - (paidNow ? 0 : 1);
    return InkWell(
      onTap: () => editItem(context, ref, i.pool, item: i),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  PoolDot(i.pool),
                  const Gap(8),
                  Expanded(
                      child: Text(noDot(i.name),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _rowName)),
                  const Gap(8),
                  WonText(l.planned, unit: false, style: _rowName),
                ]),
                const Gap(7),
                ProgressBar(
                    value: paid / i.months!, color: i.pool.color, height: 5),
                const Gap(6),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 12,
                  runSpacing: 2,
                  children: [
                    Text('${monthLabel(i.endMonth!)}까지', style: kSub),
                    if (round != null)
                      Text('$round/${i.months}회', style: kSub),
                    LabeledWon('남은 돈',
                        i.remainingAmount(month) - (paidNow ? i.amount : 0)),
                  ],
                ),
              ],
            ),
          ),
          const Gap(4),
          SpentCheck(l, onSpent: onSpent),
        ]),
      ),
    );
  }
}

class _DebtsCard extends ConsumerWidget {
  const _DebtsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final debts = debtsOf(ref.watch(assetsProvider).value ?? const []);
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _cardHead(
              '빚',
              Row(mainAxisSize: MainAxisSize.min, children: [
                if (debts.isNotEmpty) ...[
                  LabeledWon('모두', debts.fold(0.0, (s, d) => s + d.amount),
                      color: AppColors.rose),
                  const Gap(4),
                ],
                IconButton(
                  tooltip: '빚 추가',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => showAssetEditor(context, category: '부채'),
                  icon: const Icon(Icons.add_rounded,
                      size: 19, color: AppColors.rose),
                ),
              ])),
          const Gap(4),
          if (debts.isEmpty)
            const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('빚이 없습니다', style: kSub)),
          for (final d in debts)
            InkWell(
              onTap: () => showAssetEditor(context, asset: d),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      Expanded(
                          child: Text(noDot(d.name),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _rowName)),
                      const Gap(8),
                      WonText(d.amount, unit: false, style: _rowName),
                    ]),
                    const Gap(6),
                    Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (d.dueOn case final due?) ...[
                          Pill(Dates.dday(due), color: _dueColor(due)),
                          Text('${Dates.ymd(due)}까지', style: kSub),
                        ] else
                          const Pill('기한 넣기', color: AppColors.gold),
                        if ((d.payMonthly ?? 0) > 0)
                          LabeledWon('한 달에', d.payMonthly!),
                        if (d.rate case final r?)
                          Text('금리 ${_num(r)}%', style: kSub),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  static String _num(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';

  /// 한 달 안(또는 지남)이면 빨강, 석 달 안이면 노랑.
  static Color _dueColor(DateTime due) {
    final days = due.difference(DateTime.now()).inDays;
    return days <= 30
        ? AppColors.rose
        : days <= 90
            ? AppColors.gold
            : AppColors.textSecondary;
  }
}
