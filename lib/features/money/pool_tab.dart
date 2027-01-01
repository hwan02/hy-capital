// 돈 관리 — 주머니 하나의 탭. 내 월급·부부공동·사업이 같은 모양이다.
//
// 위: 들어온 돈과 나눈 돈. 아래: 사용자가 쓰던 시트 그대로 «묶음 | 항목 | 비중 | 금액 |
// 어디로 | 확인». 폰에서는 같은 줄을 두 줄로 접는다(가로 스크롤은 안 쓴다).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';

import '../../core/data/data_providers.dart';
import '../../core/edit/builtin_crud.dart';
import '../../core/format/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../models/models.dart';
import 'money_edit.dart';
import 'money_look.dart';
import 'money_math.dart';

/// 그 달 그 항목의 «확인». null = 확인 취소.
typedef SpentSetter = void Function(BudgetItem item, double? spent);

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
          if (p.upcoming.isNotEmpty ||
              p.finished.isNotEmpty ||
              p.paused.isNotEmpty) ...[
            const Gap(14),
            _AsideCard(p),
          ],
        ],
      );
}

// ══════════════════════════════════════════════════════════════
// 들어온 돈
// ══════════════════════════════════════════════════════════════

class _IncomeCard extends ConsumerWidget {
  final PoolMonth p;
  const _IncomeCard(this.p);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final paidOn = p.row?.paidOn;
    final moved = p.received.values.fold(0.0, (s, v) => s + v);
    // 사업 주머니 — 에비·콘텐츠 메뉴에 적힌 이 달 실제 수익을 옆에 댄다.
    final earned = p.pool != MoneyPool.biz
        ? const <String, double>{}
        : ref.watch(moduleIncomeByMonthProvider).value?[
                p.month.toIso8601String().substring(0, 10)] ??
            const {};
    final from = [
      for (final e in p.received.entries)
        if (e.value > 0) LabeledWon('${e.key.label}에서', e.value),
      if (moved > 0 && p.income - moved >= 1)
        LabeledWon('그 밖에', p.income - moved),
      if ((earned['에비'] ?? 0) != 0)
        LabeledWon('에비가 번 돈', earned['에비']!),
      if ((earned['숏폼'] ?? 0) != 0)
        LabeledWon('숏폼이 번 돈', earned['숏폼']!),
    ];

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
          const Gap(4),
          IconButton(
            tooltip: '들어온 돈 적기',
            visualDensity: VisualDensity.compact,
            onPressed: () => editIncome(context, ref, p),
            icon: const Icon(Icons.edit_rounded,
                size: 17, color: AppColors.textFaint),
          ),
        ]),
        if (paidOn != null) ...[
          const Gap(2),
          Text('${Dates.md(paidOn)}에 들어옴', style: kFaint),
        ],
        if (from.isNotEmpty) ...[
          const Gap(8),
          Wrap(spacing: 14, runSpacing: 4, children: from),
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
const _checkW = 42.0;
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
                    for (final g in p.groups)
                      _GroupBlock(p, g, look: look, onSpent: onSpent),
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
        SizedBox(width: _checkW, child: t('확인', TextAlign.center)),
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
  final SpentSetter onSpent;
  const _GroupBlock(this.p, this.g, {required this.look, required this.onSpent});

  @override
  Widget build(BuildContext context) {
    final wide = look != _Look.narrow;
    final to = g.movesTo;
    final name = Row(mainAxisSize: MainAxisSize.min, children: [
      if (to != null) ...[PoolDot(to), const Gap(7)],
      Flexible(
        child: Text(to == null ? g.name : '${g.name}으로',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                fontSize: AppFont.body, fontWeight: FontWeight.w800)),
      ),
      const Gap(8),
      Text(pctOf(g.planned, p.income), style: kFaint),
    ]);
    const sum = TextStyle(
        fontSize: AppFont.section, fontWeight: FontWeight.w800, height: 1.3);
    final lines = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final l in g.lines) ...[
          _LineRow(p, g, l, look: look, onSpent: onSpent),
          for (final i in l.installments) _InsideRow(i, p.month, look: look),
        ],
      ],
    );
    return Container(
      padding: EdgeInsets.fromLTRB(0, wide ? 4 : 12, 0, wide ? 4 : 6),
      decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.border))),
      child: wide
          ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: _groupW,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(0, 10, 12, 10),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [name, WonText(g.planned, unit: false, style: sum)]),
                ),
              ),
              Expanded(child: lines),
            ])
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Expanded(child: name),
                  WonText(g.planned, unit: false, style: sum),
                  // 항목 금액과 세로로 맞춘다.
                  const SizedBox(width: _checkW + _menuW),
                ]),
                const Gap(2),
                lines,
              ],
            ),
    );
  }
}

/// 시트 한 줄.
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
    // 정한 돈과 다르게 보냈으면 그 값도 보인다.
    final other = l.done && (l.spent! - l.planned).abs() >= 1;
    return _Cells(
      look: look,
      name: Text(noDot(i.name),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
              fontSize: AppFont.body, fontWeight: FontWeight.w600)),
      notes: [
        if (i.isInstallment) ..._term(i, p.month),
        if (i.payDay != null) Text('매달 ${i.payDay}일', style: kFaint),
        // 할부 메모는 회차마다의 금액처럼 길어서 누르면 뜨는 창에서만 본다.
        if (!i.isInstallment && (i.memo ?? '').isNotEmpty)
          Text(noDot(i.memo!),
              maxLines: 1, overflow: TextOverflow.ellipsis, style: kFaint),
        if (other)
          WonText(l.spent!,
              prefix: '보낸 돈 ',
              style: kFaint.copyWith(
                  color: AppColors.gold, fontWeight: FontWeight.w700)),
      ],
      pct: pctOf(l.planned, g.planned),
      amount: WonText(l.planned,
          unit: false,
          style: const TextStyle(
              fontSize: AppFont.body, fontWeight: FontWeight.w700)),
      place: i.place,
      check: _Check(
        done: l.done,
        color: p.pool.color,
        onTap: () => onSpent(i, l.done ? null : l.planned),
      ),
      menu: _ItemMenu(i, line: l, onSpent: onSpent),
      onTap: () => editItem(context, ref, i.pool, item: i),
    );
  }
}

/// 항목 안에서 나가는 할부 — 합계엔 안 들어가서 흐리게, 한 칸 들여서.
class _InsideRow extends ConsumerWidget {
  final BudgetItem i;
  final DateTime month;
  final _Look look;
  const _InsideRow(this.i, this.month, {required this.look});

  @override
  Widget build(BuildContext context, WidgetRef ref) => _Cells(
        look: look,
        inside: true,
        name: Text(noDot(i.name),
            maxLines: 1, overflow: TextOverflow.ellipsis, style: kSub),
        notes: _term(i, month),
        pct: '',
        amount: WonText(i.amount, unit: false, style: kSub),
        menu: _ItemMenu(i),
        onTap: () => editItem(context, ref, i.pool, item: i),
      );
}

/// 할부 몇 번째, 언제까지.
List<Widget> _term(BudgetItem i, DateTime month) => [
      if (i.roundIn(month) case final n?)
        Text('$n/${i.months}회', style: kFaint),
      Text('${monthLabel(i.endMonth!)}까지', style: kFaint),
    ];

/// 표의 한 줄 — 칸 자리만 잡는다. 폰에서는 비중이 이름 옆, «어디로»가 이름 밑.
class _Cells extends StatelessWidget {
  final _Look look;
  final bool inside;
  final Widget name;
  final List<Widget> notes;
  final String pct;
  final Widget amount;
  final String? place;
  final Widget? check;
  final Widget menu;
  final VoidCallback onTap;
  const _Cells({
    required this.look,
    required this.name,
    required this.notes,
    required this.pct,
    required this.amount,
    required this.menu,
    required this.onTap,
    this.inside = false,
    this.place,
    this.check,
  });

  @override
  Widget build(BuildContext context) {
    final wide = look != _Look.narrow;
    final where = noDot(place ?? '');
    final below = [
      if (!wide && where.isNotEmpty) Text(where, style: kSub),
      ...notes,
    ];
    final what = Row(children: [
      if (inside) ...[
        const Icon(Icons.subdirectory_arrow_right_rounded,
            size: 15, color: AppColors.textFaint),
        const Gap(5),
      ],
      Expanded(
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
    ]);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: inside ? 34 : 42),
        child: Row(children: [
          Expanded(flex: 5, child: what),
          if (wide)
            SizedBox(
                width: _pctW,
                child: Text(pct, textAlign: TextAlign.right, style: kFaint)),
          SizedBox(
              width: wide ? _amountW : null,
              child: Align(
                  alignment: Alignment.centerRight,
                  widthFactor: wide ? null : 1,
                  child: amount)),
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
          SizedBox(width: _checkW, child: check),
          SizedBox(width: _menuW, child: menu),
        ]),
      ),
    );
  }
}

/// 시트의 «확인» 칸.
class _Check extends StatelessWidget {
  final bool done;
  final Color color;
  final VoidCallback onTap;
  const _Check({required this.done, required this.color, required this.onTap});

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: done ? '확인 취소' : '확인',
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: _checkW, height: 40),
        onPressed: onTap,
        icon: Icon(
            done
                ? Icons.check_circle_rounded
                : Icons.radio_button_unchecked_rounded,
            size: 21,
            color: done ? color : AppColors.textFaint),
      );
}

/// 항목 메뉴 — [child] 를 주면 그 모양(칩)으로, 없으면 ⋯ 단추로.
class _ItemMenu extends ConsumerWidget {
  final BudgetItem item;

  /// 이 달 줄. 있을 때만 «보낸 돈 적기»가 나온다.
  final PoolLine? line;
  final SpentSetter? onSpent;
  final Widget? child;
  const _ItemMenu(this.item, {this.line, this.onSpent, this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = child;
    return PopupMenuButton<String>(
      tooltip: c == null ? '더 보기' : '',
      color: AppColors.surfaceAlt,
      padding: EdgeInsets.zero,
      icon: c == null
          ? const Icon(Icons.more_horiz_rounded,
              color: AppColors.textFaint, size: 19)
          : null,
      onSelected: (v) async {
        switch (v) {
          case 'spent':
            final s = await askSpent(context, line!, item.pool.color);
            if (s != null) onSpent!(item, s);
          case 'edit':
            await editItem(context, ref, item.pool, item: item);
          case 'active':
            await setItemActive(context, ref, item, !item.active);
          case 'delete':
            await deleteItem(context, ref, item);
        }
      },
      itemBuilder: (_) => [
        if (line != null)
          const PopupMenuItem(value: 'spent', child: Text('보낸 돈 적기')),
        const PopupMenuItem(value: 'edit', child: Text('수정')),
        PopupMenuItem(
            value: 'active', child: Text(item.active ? '쉬기' : '다시 켜기')),
        const PopupMenuItem(value: 'delete', child: Text('삭제')),
      ],
      child: c,
    );
  }
}

// ══════════════════════════════════════════════════════════════
// 합계에 없는 것 — 시작 전 · 끝난 할부 · 쉬는 항목
// ══════════════════════════════════════════════════════════════

class _AsideCard extends StatelessWidget {
  final PoolMonth p;
  const _AsideCard(this.p);

  @override
  Widget build(BuildContext context) {
    Widget row(String title, List<BudgetItem> list,
            Widget Function(BudgetItem) note) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: kSub),
            const Gap(8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final i in list)
                _ItemMenu(i,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                        border: Border.all(color: AppColors.border),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Wrap(
                          spacing: 7,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(noDot(i.name),
                                style: const TextStyle(
                                    fontSize: AppFont.label,
                                    fontWeight: FontWeight.w700)),
                            note(i),
                          ]),
                    )),
            ]),
          ],
        );
    final rows = [
      if (p.upcoming.isNotEmpty)
        row('시작 전', p.upcoming,
            (i) => Text('${monthLabel(i.startMonth!)}부터', style: kFaint)),
      if (p.finished.isNotEmpty)
        row('끝난 할부', p.finished,
            (i) => Text('${monthLabel(i.endMonth!)}까지', style: kFaint)),
      if (p.paused.isNotEmpty)
        row('쉬는 항목', p.paused, (i) => WonText(i.amount, style: kFaint)),
    ];
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (n, r) in rows.indexed) ...[
            if (n > 0) const Gap(16),
            r,
          ],
        ],
      ),
    );
  }
}
