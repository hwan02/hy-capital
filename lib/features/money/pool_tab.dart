// 돈 관리 — 주머니 하나의 탭. 내 월급·부부공동·사업이 같은 모양이다.
//
// 위: 들어온 돈과 나눈 돈(사업은 에비 순이익이 들어온 돈이고, 목표 금액이 따로 있다).
// 가운데: 사용자가 쓰던 시트 그대로 «묶음 | 항목 | 비중 | 금액 | 어디로 | 확인»을 고정비,
// 변동비, 저축과 투자로 나눈 표. 폰에서는 같은 줄을 두 줄로 접는다(가로 스크롤은 안 쓴다).
// 아래: 합계에 없는 것 — 끝난 할부와 쉬는 항목.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';

import '../../core/edit/builtin_crud.dart';
import '../../core/format/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../models/models.dart';
import 'money_edit.dart';
import 'money_look.dart';
import 'money_math.dart';

class PoolTab extends StatelessWidget {
  final PoolMonth p;
  final SpentSetter onSpent;
  const PoolTab(this.p, {super.key, required this.onSpent});

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _IncomeCard(p),
          const Gap(14),
          _SplitCard(p, onSpent),
          const Gap(14),
          _AsideCard(p),
        ],
      );
}

// ══════════════════════════════════════════════════════════════
// 들어온 돈
// ══════════════════════════════════════════════════════════════

/// 금액 옆 연필.
class _Pencil extends StatelessWidget {
  final String tooltip;
  final VoidCallback onTap;
  const _Pencil(this.tooltip, this.onTap);

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: tooltip,
        visualDensity: VisualDensity.compact,
        onPressed: onTap,
        icon: const Icon(Icons.edit_rounded,
            size: 17, color: AppColors.textFaint),
      );
}

class _IncomeCard extends ConsumerWidget {
  final PoolMonth p;
  const _IncomeCard(this.p);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final biz = p.pool == MoneyPool.biz;
    final paidOn = p.row?.paidOn;
    final head = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(mainAxisSize: MainAxisSize.min, children: [
          const Text('들어온 돈', style: kSub),
          if (p.guessed) ...[
            const Gap(8),
            const Pill('예상', color: AppColors.gold),
          ],
        ]),
        const Gap(2),
        Row(mainAxisSize: MainAxisSize.min, children: [
          WonText(p.income,
              style: const TextStyle(
                  fontSize: AppFont.hero,
                  fontWeight: FontWeight.w900,
                  height: 1.15)),
          // 사업은 에비에서 저절로 온다 — 손으로 적는 것은 아래 목표뿐이다.
          if (!biz) ...[
            const Gap(4),
            _Pencil('들어온 돈 적기', () => editIncome(context, ref, p)),
          ],
        ]),
        if (biz) ...[
          const Gap(6),
          _Earned(p.earned),
          const Gap(10),
          _Goal(p),
        ] else if (paidOn != null) ...[
          const Gap(2),
          Text('${Dates.md(paidOn)}에 들어옴', style: kFaint),
        ],
      ],
    );

    final stats = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: _Stat('나눈 돈', p.planned)),
          Expanded(
            child: p.left < 0
                ? _Stat('더 나눈 돈', -p.left, color: AppColors.rose)
                : _Stat('안 나눈 돈', p.left,
                    color: p.left > 0 ? AppColors.gold : null),
          ),
          Expanded(child: _Stat('보낸 돈', p.sent)),
        ]),
        const Gap(12),
        ProgressBar(
            value: p.lineCount == 0 ? 0 : p.doneCount / p.lineCount,
            color: p.pool.color,
            height: 6),
        const Gap(6),
        Text('확인 ${p.doneCount}/${p.lineCount}', style: kFaint),
      ],
    );

    return GlassCard(
      child: LayoutBuilder(
        builder: (context, c) => c.maxWidth < 640
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [head, const Gap(18), stats])
            : Row(children: [
                Expanded(flex: 5, child: head),
                const Gap(24),
                Expanded(flex: 6, child: stats),
              ]),
      ),
    );
  }
}

/// 사업이 번 돈이 어디서 왔나.
class _Earned extends StatelessWidget {
  final Map<String, double>? from;
  const _Earned(this.from);

  @override
  Widget build(BuildContext context) {
    final e = from;
    if (e == null) {
      return Text('에비 순이익을 불러오지 못했습니다',
          style: kSub.copyWith(color: AppColors.rose));
    }
    return Wrap(spacing: 14, runSpacing: 4, children: [
      LabeledWon('에비 순이익', e['에비'] ?? 0),
      if ((e['숏폼'] ?? 0) != 0) LabeledWon('숏폼', e['숏폼']!),
    ]);
  }
}

/// 사업 목표 금액과 거기까지 얼마나 왔나.
class _Goal extends ConsumerWidget {
  final PoolMonth p;
  const _Goal(this.p);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goal = p.goal ?? 0;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 340),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            if (goal > 0) ...[
              LabeledWon('목표 금액', goal),
              const Gap(8),
              Text(pctOf(p.income, goal), style: kFaint),
            ] else
              const Text('목표 금액', style: kSub),
            const Gap(2),
            _Pencil('목표 금액 적기', () => editIncome(context, ref, p)),
          ]),
          ProgressBar(
              value: goal <= 0 ? 0 : p.income / goal,
              color: p.pool.color,
              height: 6),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final String label;
  final num value;
  final Color? color;
  const _Stat(this.label, this.value, {this.color});

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: kSub),
          const Gap(2),
          WonText(value,
              style: TextStyle(
                  fontSize: AppFont.title,
                  fontWeight: FontWeight.w800,
                  color: color ?? AppColors.textPrimary)),
        ],
      );
}

// ══════════════════════════════════════════════════════════════
// 나누기 표
// ══════════════════════════════════════════════════════════════

// 칸 너비 — 머리줄과 모든 줄이 같은 값을 써야 세로로 맞는다.
const _groupW = 172.0;
const _pctW = 56.0;
const _amountW = 84.0;
const _menuW = 36.0;

/// 표 모양 — 넓게, 넓지만 «어디로»를 하나도 안 적어서 그 칸을 뺀 것, 폰.
enum _Look { wide, noPlace, narrow }

class _SplitCard extends ConsumerWidget {
  final PoolMonth p;
  final SpentSetter onSpent;
  const _SplitCard(this.p, this.onSpent);

  @override
  Widget build(BuildContext context, WidgetRef ref) => GlassCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeader('나누기',
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  AddButton(
                      color: p.pool.color,
                      label: '항목',
                      onTap: () =>
                          editItem(context, ref, p.pool, month: p.month)),
                  const Gap(8),
                  AddButton(
                      color: p.pool.color,
                      label: '할부',
                      onTap: () => editInstallment(context, ref, p.pool)),
                ])),
            const Gap(12),
            if (p.groups.isEmpty)
              EmptyState(icon: p.pool.icon, message: '나눌 항목을 추가하세요')
            else
              LayoutBuilder(builder: (context, c) {
                final look = c.maxWidth < 640
                    ? _Look.narrow
                    : p.lines.any((l) => (l.item.place ?? '').isNotEmpty)
                        ? _Look.wide
                        : _Look.noPlace;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (look != _Look.narrow) _HeadRow(look),
                    for (final (n, s) in p.sections.indexed) ...[
                      if (n > 0) const Gap(14),
                      _SectionRow(p, s, look: look),
                      for (final (n, g) in s.groups.indexed)
                        _GroupBlock(p, g,
                            look: look, first: n == 0, onSpent: onSpent),
                    ],
                  ],
                );
              }),
          ],
        ),
      );
}

class _HeadRow extends StatelessWidget {
  final _Look look;
  const _HeadRow(this.look);

  @override
  Widget build(BuildContext context) {
    Widget t(String s, [TextAlign a = TextAlign.left]) =>
        Text(s, textAlign: a, style: kFaint);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(children: [
        SizedBox(width: _groupW, child: t('묶음')),
        Expanded(flex: 5, child: t('항목')),
        SizedBox(width: _pctW, child: t('비중', TextAlign.right)),
        SizedBox(width: _amountW, child: t('금액', TextAlign.right)),
        if (look == _Look.wide) ...[
          const Gap(22),
          Expanded(flex: 4, child: t('어디로')),
        ] else
          const Gap(14),
        SizedBox(width: kCheckW, child: t('확인', TextAlign.center)),
        const SizedBox(width: _menuW),
      ]),
    );
  }
}

/// 갈래 줄 — 고정비, 변동비, 저축과 투자, 그리고 다른 주머니로 보내는 돈.
class _SectionRow extends StatelessWidget {
  final PoolMonth p;
  final PoolSection s;
  final _Look look;
  const _SectionRow(this.p, this.s, {required this.look});

  @override
  Widget build(BuildContext context) {
    const big =
        TextStyle(fontSize: AppFont.section, fontWeight: FontWeight.w800);
    final name = Row(children: [
      if (s.movesTo case final to?) ...[PoolDot(to), const Gap(7)],
      Flexible(
          child: Text(s.name,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: big)),
      const Gap(8),
      Text(pctOf(s.planned, p.income), style: kFaint),
    ]);
    final sum = WonText(s.planned, unit: false, style: big);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: const BoxDecoration(
          border: Border.symmetric(
              horizontal: BorderSide(color: AppColors.border))),
      child: Row(children: [
        if (look == _Look.narrow) ...[
          Expanded(child: name),
          sum,
        ] else ...[
          SizedBox(width: _groupW, child: name),
          const Expanded(flex: 5, child: SizedBox()),
          const SizedBox(width: _pctW),
          SizedBox(
              width: _amountW,
              child: Align(alignment: Alignment.centerRight, child: sum)),
          if (look == _Look.wide) ...[
            const Gap(22),
            const Expanded(flex: 4, child: SizedBox()),
          ] else
            const Gap(14),
        ],
        SizedBox(
            width: kCheckW,
            child: Text('${s.doneCount}/${s.lineCount}',
                textAlign: TextAlign.center,
                style: kFaint.copyWith(
                    color: s.doneCount == s.lineCount
                        ? p.pool.color
                        : AppColors.textSecondary,
                    fontWeight: FontWeight.w700))),
        const SizedBox(width: _menuW),
      ]),
    );
  }
}

/// 묶음 하나 — 넓으면 왼쪽에 묶음 칸, 좁으면 위에 묶음 줄.
class _GroupBlock extends StatelessWidget {
  final PoolMonth p;
  final PoolGroup g;
  final _Look look;

  /// 갈래의 첫 묶음 — 갈래 줄에 이미 밑줄이 있다.
  final bool first;
  final SpentSetter onSpent;
  const _GroupBlock(this.p, this.g,
      {required this.look, required this.first, required this.onSpent});

  @override
  Widget build(BuildContext context) {
    final wide = look != _Look.narrow;
    // 보내는 돈은 갈래 줄이 곧 묶음 이름이다.
    final named = g.movesTo == null;
    final name = Row(mainAxisSize: MainAxisSize.min, children: [
      Flexible(
        child: Text(MoneyKind.groupLabel(g.name),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            // 폰에서는 바로 밑 항목 이름과 헷갈리지 않게 작고 흐리게.
            style: wide
                ? const TextStyle(
                    fontSize: AppFont.body, fontWeight: FontWeight.w700)
                : kSub.copyWith(fontWeight: FontWeight.w700)),
      ),
      const Gap(8),
      Text(pctOf(g.planned, p.income), style: kFaint),
    ]);
    // 한 줄짜리 묶음은 합계가 그 줄 금액과 같다.
    final sum = g.lines.length < 2
        ? null
        : WonText(g.planned,
            unit: false, style: kSub.copyWith(fontWeight: FontWeight.w700));
    final lines = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final l in g.lines)
          _LineRow(p, g, l, look: look, onSpent: onSpent),
      ],
    );
    return Container(
      padding: EdgeInsets.fromLTRB(0, wide || !named ? 4 : 10, 0, 4),
      decoration: first
          ? null
          : const BoxDecoration(
              border: Border(top: BorderSide(color: AppColors.border))),
      child: wide
          ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: _groupW,
                child: !named
                    ? null
                    : Padding(
                        padding: const EdgeInsets.fromLTRB(0, 11, 12, 8),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              name,
                              if (sum != null) ...[const Gap(1), sum],
                            ]),
                      ),
              ),
              Expanded(child: lines),
            ])
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (named)
                  Row(children: [
                    Expanded(child: name),
                    ?sum,
                    // 항목 금액과 세로로 맞춘다.
                    const SizedBox(width: kCheckW + _menuW),
                  ]),
                lines,
              ],
            ),
    );
  }
}

/// 시트 한 줄. 폰에서는 비중이 이름 옆, «어디로»가 이름 밑.
class _LineRow extends ConsumerWidget {
  final PoolMonth p;
  final PoolGroup g;
  final PoolLine l;
  final _Look look;
  final SpentSetter onSpent;
  const _LineRow(this.p, this.g, this.l,
      {required this.look, required this.onSpent});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final i = l.item;
    final wide = look != _Look.narrow;
    final where = noDot(i.place ?? '');
    final pct = pctOf(l.planned, g.planned);
    final name = Text(noDot(i.name),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
            fontSize: AppFont.body, fontWeight: FontWeight.w600));
    final below = [
      if (!wide && where.isNotEmpty) Text(where, style: kSub),
      if (i.isInstallment) ...[
        if (i.roundIn(p.month) case final n?)
          Text('$n/${i.months}회', style: kFaint),
        Text('${monthLabel(i.endMonth!)}까지', style: kFaint),
      ],
      if (i.payDay != null) Text('매달 ${i.payDay}일', style: kFaint),
      // 할부 메모는 회차마다의 금액처럼 길어서 누르면 뜨는 창에서만 본다.
      if (!i.isInstallment && (i.memo ?? '').isNotEmpty)
        Text(noDot(i.memo!),
            maxLines: 1, overflow: TextOverflow.ellipsis, style: kFaint),
      if (SentNote.on(l)) SentNote(l),
    ];
    return InkWell(
      onTap: () => editItem(context, ref, i.pool, item: i),
      borderRadius: BorderRadius.circular(8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 42),
        child: Row(children: [
          Expanded(
            flex: 5,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (wide || pct.isEmpty || pct == '100%')
                  name
                else
                  Row(children: [
                    Flexible(child: name),
                    const Gap(8),
                    Text(pct, style: kFaint),
                  ]),
                if (below.isNotEmpty)
                  Wrap(spacing: 9, runSpacing: 1, children: below),
              ],
            ),
          ),
          if (wide)
            SizedBox(
                width: _pctW,
                child: Text(pct, textAlign: TextAlign.right, style: kFaint)),
          SizedBox(
              width: wide ? _amountW : null,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  WonText(l.planned,
                      unit: false,
                      style: const TextStyle(
                          fontSize: AppFont.body,
                          fontWeight: FontWeight.w700)),
                  if (l.goal case final goal?)
                    LabeledWon('목표', goal, unit: false),
                ],
              )),
          if (look == _Look.wide) ...[
            const Gap(22),
            Expanded(
                flex: 4,
                child: Text(where,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: kSub)),
          ] else if (wide)
            const Gap(14),
          SpentCheck(l, onSpent: onSpent),
          SizedBox(width: _menuW, child: _ItemMenu(l, onSpent: onSpent)),
        ]),
      ),
    );
  }
}

class _ItemMenu extends ConsumerWidget {
  final PoolLine l;
  final SpentSetter onSpent;
  const _ItemMenu(this.l, {required this.onSpent});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = l.item;
    return PopupMenuButton<Object>(
      tooltip: '더 보기',
      color: AppColors.surfaceAlt,
      padding: EdgeInsets.zero,
      icon: const Icon(Icons.more_horiz_rounded,
          color: AppColors.textFaint, size: 19),
      onSelected: (v) async {
        switch (v) {
          case 'spent':
            final s = await askSpent(context, l, item.pool.color);
            if (s != null) onSpent(item, s, byHand: true);
          case 'edit':
            await editItem(context, ref, item.pool, item: item);
          case MoneyKind to:
            await moveItem(context, ref, item, to);
          case 'rest':
            await restItem(context, ref, item);
          case 'delete':
            await deleteItem(context, ref, item);
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'spent', child: Text('보낸 돈 적기')),
        const PopupMenuItem(value: 'edit', child: Text('수정')),
        // 할부는 늘 고정비, 다른 주머니로 보내는 돈은 갈래가 없다.
        if (!item.isInstallment && item.kind != null)
          for (final k in MoneyKind.values)
            if (k != item.kind)
              PopupMenuItem(value: k, child: Text('${k.label}로 옮기기')),
        const PopupMenuItem(value: 'rest', child: Text('쉬기')),
        const PopupMenuItem(value: 'delete', child: Text('삭제')),
      ],
    );
  }
}

// ══════════════════════════════════════════════════════════════
// 합계에 없는 것 — 시작 전 · 끝난 할부 · 쉬는 항목
// ══════════════════════════════════════════════════════════════

class _AsideCard extends ConsumerWidget {
  final PoolMonth p;
  const _AsideCard(this.p);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pool = p.pool;
    final lists = [
      if (p.upcoming.isNotEmpty)
        _AsideList('시작 전', p.upcoming,
            when: (i) => '${monthLabel(i.startMonth!)}부터'),
      _AsideList('끝난 할부', p.finished,
          when: (i) => '${monthLabel(i.endMonth!)}까지',
          onAdd: () => editInstallment(context, ref, pool, finished: true),
          back: '다시 넣기',
          onBack: (i) => editInstallment(context, ref, pool, again: i)),
      _AsideList('쉬는 항목', p.paused,
          onAdd: () => editItem(context, ref, pool, resting: true),
          back: '다시 켜기',
          onBack: (i) => wakeItem(context, ref, i)),
    ];
    return GlassCard(
      child: LayoutBuilder(
        builder: (context, c) => c.maxWidth < 720
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (n, l) in lists.indexed) ...[
                    if (n > 0) const Gap(18),
                    l,
                  ],
                ])
            : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final (n, l) in lists.indexed) ...[
                  if (n > 0) const Gap(32),
                  Expanded(child: l),
                ],
              ]),
      ),
    );
  }
}

/// 목록 하나 — 줄을 누르면 고치고, 줄 끝에서 되살리거나 지운다.
class _AsideList extends ConsumerWidget {
  final String title;
  final List<BudgetItem> items;
  final String Function(BudgetItem)? when;
  final VoidCallback? onAdd;
  final String? back;
  final ValueChanged<BudgetItem>? onBack;
  const _AsideList(this.title, this.items,
      {this.when, this.onAdd, this.back, this.onBack});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 36,
            child: Row(children: [
              Expanded(
                  child: Text(title,
                      style: const TextStyle(
                          fontSize: AppFont.body,
                          fontWeight: FontWeight.w800))),
              if (onAdd != null)
                Tooltip(
                    message: '$title 추가',
                    child: _TextAction('추가', onAdd!, icon: Icons.add_rounded)),
            ]),
          ),
          if (items.isEmpty) const Text('없음', style: kFaint),
          for (final i in items)
            InkWell(
              onTap: () => editItem(context, ref, i.pool, item: i),
              borderRadius: BorderRadius.circular(8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 46),
                child: Row(children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(noDot(i.name),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: AppFont.body,
                                fontWeight: FontWeight.w600)),
                        Wrap(spacing: 9, children: [
                          if (i.percent case final v?)
                            Text(pctOf(v, 100), style: kFaint)
                          else
                            WonText(i.amount, style: kFaint),
                          if (when != null) Text(when!(i), style: kFaint),
                        ]),
                      ],
                    ),
                  ),
                  if (back != null) _TextAction(back!, () => onBack!(i)),
                  _TextAction('삭제', () => deleteItem(context, ref, i),
                      color: AppColors.rose),
                ]),
              ),
            ),
        ],
      );
}

/// 줄 끝의 작은 글자 단추.
class _TextAction extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final Color color;
  const _TextAction(this.label, this.onTap,
      {this.icon, this.color = AppColors.textPrimary});

  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
            foregroundColor: color,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            minimumSize: const Size(0, 36),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 16), const Gap(3)],
          Text(label,
              style: const TextStyle(
                  fontSize: AppFont.label, fontWeight: FontWeight.w700)),
        ]),
      );
}
