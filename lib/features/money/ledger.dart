import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';

import '../../core/data/data_providers.dart';
import '../../core/edit/builtin_crud.dart';
import '../../core/edit/field_spec.dart';
import '../../core/edit/record_form.dart';
import '../../core/format/formatters.dart';
import '../../core/supabase/supabase_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../models/models.dart';
import '../../core/edit/plain_controller.dart';
import 'money_look.dart';

/// 거래 내역 — 옛 «자금 흐름» 화면(날짜별 들어온 돈/투자한 돈 장부)이 통째로 들어왔다.
/// 접어 두고, 펴면 도넛·미납·월별 막대·목록이 나온다. 달은 화면 위에서 고른 달을 따른다.
class LedgerSection extends ConsumerStatefulWidget {
  final DateTime month;
  final ValueChanged<DateTime> onPickMonth;
  const LedgerSection(
      {super.key, required this.month, required this.onPickMonth});

  @override
  ConsumerState<LedgerSection> createState() => _LedgerState();
}

class _LedgerState extends ConsumerState<LedgerSection> {
  bool _open = false;
  bool _all = false; // 전체 달

  /// 보고 있는 달. null = 전체
  DateTime? get _month => _all ? null : widget.month;
  String _query = '';
  // 검색칸도 한글을 친다 — 조합 중 밑줄이 안 나게 PlainController 를 쓴다.
  final _searchCtl = PlainController();
  bool _unpaidOnly = false; // 아직 안 낸 지출만 보기

  static const _palette = [
    AppColors.primary, AppColors.sky, AppColors.gold, AppColors.rose,
    AppColors.violet, Color(0xFFB4844E), Color(0xFF34D399), Color(0xFFFB923C),
    Color(0xFFE879F9), Color(0xFF2DD4BF),
  ];

  static const _fields = [
    FieldSpec(key: 'entry_date', label: '날짜', type: FieldType.date, required: true),
    FieldSpec(key: 'direction', label: '유형', type: FieldType.select, required: true,
        // 저장 값은 그대로(모델이 '들어오는 돈'으로 수입/지출을 가른다), 화면 글자만 바꾼다.
        options: ['들어오는 돈', '나가는 돈'],
        optionLabels: {'들어오는 돈': '들어온 돈', '나가는 돈': '투자한 돈'}),
    FieldSpec(key: 'label', label: '항목명', type: FieldType.text, required: true),
    FieldSpec(key: 'amount', label: '금액', type: FieldType.money, required: true),
    FieldSpec(key: 'memo', label: '메모', type: FieldType.text),
  ];

  bool _inScope(FlowEntry e) =>
      _month == null || (e.date.year == _month!.year && e.date.month == _month!.month);

  /// 새 거래의 기본 날짜 = 오늘. 지난달 탭을 보고 있을 때만 그 달 1일
  /// (오늘로 넣으면 보고 있던 달에서 사라져 보이니까).
  DateTime _defaultEntryDate() {
    final now = DateTime.now();
    final m = _month;
    if (m == null || (m.year == now.year && m.month == now.month)) {
      return DateTime(now.year, now.month, now.day);
    }
    return m;
  }

  Future<void> _addOrEdit({FlowEntry? entry}) async {
    final values = await showRecordForm(
      context,
      title: entry == null ? '거래 추가' : '거래 수정',
      fields: _fields,
      accent: AppColors.gold,
      initial: entry == null
          ? {
              'entry_date': _defaultEntryDate().toIso8601String().substring(0, 10),
              'direction': '들어오는 돈',
            }
          : {
              'entry_date': entry.date.toIso8601String().substring(0, 10),
              'direction': entry.direction,
              'label': entry.label,
              'amount': entry.amount,
              'memo': entry.memo,
            },
    );
    if (values == null) return;
    final sb = ref.read(supabaseProvider);
    final clean = Map<String, dynamic>.from(values)
      ..removeWhere((k, v) => v == null);
    if (entry == null) {
      clean['user_id'] = sb.auth.currentUser!.id;
      await sb.from('flow_entries').insert(clean);
    } else {
      await sb.from('flow_entries').update(clean).eq('id', entry.id);
    }
    ref.invalidate(flowEntriesProvider);
  }

  /// 나가는 돈 — 실제로 냈는지 표시. 적어둔 것과 나간 것은 다르다.
  Future<void> _togglePaid(FlowEntry e) async {
    final now = !e.paid;
    try {
      await ref.read(supabaseProvider).from('flow_entries').update({
        'paid': now,
        'paid_at': now ? DateTime.now().toIso8601String() : null,
      }).eq('id', e.id);
    } catch (err) {
      // 체크가 조용히 안 먹으면 원인을 알 길이 없다 — 반드시 알린다.
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('저장 실패 — $err')),
      );
      return;
    }
    ref.invalidate(flowEntriesProvider);
  }

  Future<void> _delete(FlowEntry e) async {
    if (!await confirmDelete(context, name: '${e.label} ${Won.compact(e.amount)}원')) {
      return;
    }
    await ref.read(supabaseProvider).from('flow_entries').delete().eq('id', e.id);
    ref.invalidate(flowEntriesProvider);
  }

  @override
  void dispose() {
    _searchCtl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(flowEntriesProvider);
    final month = widget.month;
    final here = (async.value ?? const <FlowEntry>[]).where((e) =>
        e.date.year == month.year && e.date.month == month.month);
    final unpaid = here.where((e) => e.unpaid).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GlassCard(
          padding: EdgeInsets.zero,
          child: InkWell(
            onTap: () => setState(() => _open = !_open),
            borderRadius: BorderRadius.circular(Insets.radius),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: Insets.card, vertical: 16),
              child: Row(children: [
                const Text('거래 내역',
                    style: TextStyle(
                        fontSize: AppFont.title, fontWeight: FontWeight.w700)),
                const Gap(10),
                Text('${here.length}건', style: kSub),
                if (unpaid > 0) ...[
                  const Gap(10),
                  Pill('미납 $unpaid건', color: AppColors.rose),
                ],
                const Spacer(),
                Icon(
                    _open
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    color: AppColors.textFaint),
              ]),
            ),
          ),
        ),
        if (_open) ...[
          const Gap(14),
          _body(async),
        ],
      ],
    );
  }

  Widget _body(AsyncValue<List<FlowEntry>> async) => async.when(
          loading: AsyncStatus.loading,
          error: AsyncStatus.error,
          data: (all) {
            // 사업 엔진 수익(에어비앤비·배당·숏폼·토지)은 각 모듈에 월별로
            // 따로 쌓인다. 고른 달(전체면 모든 달) 것을 붙인다.
            final moduleByMonth =
                ref.watch(moduleIncomeByMonthProvider).value ?? const {};
            // 에비 부가세 — 투자한 돈으로 따로 보인다.
            final airbnbOut =
                ref.watch(airbnbOutflowByMonthProvider).value ?? const {};

            // 기록이 있는 달 수 — 두 달 이상일 때만 월별 막대가 뜻이 있다.
            final months = <String>{
              for (final e in all)
                DateTime(e.date.year, e.date.month).toIso8601String().substring(0, 10),
              for (final k in moduleByMonth.keys)
                if (moduleByMonth[k]!.values.any((v) => v != 0)) k,
              for (final k in airbnbOut.keys) k,
            };

            final scope = all.where(_inScope).toList();
            // 자동 연동 라벨의 수동 입력은 숨김(자동값으로 대체) → 중복 방지.
            final manualIncome = scope
                .where((e) => e.isIn && !kAutoIncomeLabels.contains(e.label))
                .toList();
            final expense = scope.where((e) => !e.isIn).toList();

            // 들어온 돈 = 수동(비모듈) + 자동(고른 달의 모듈 수익, 0 제외).
            final autoIncome = <String, double>{};
            moduleByMonth.forEach((k, m) {
              final d = DateTime.parse(k);
              if (_month == null ||
                  (d.year == _month!.year && d.month == _month!.month)) {
                m.forEach((l, v) => autoIncome[l] = (autoIncome[l] ?? 0) + v);
              }
            });
            // 투자한 돈 자동분 — 고른 달(전체면 모든 달)의 에비 부가세.
            final autoOut = <String, double>{};
            airbnbOut.forEach((k, m) {
              final d = DateTime.parse(k);
              if (_month == null ||
                  (d.year == _month!.year && d.month == _month!.month)) {
                m.forEach((l, v) => autoOut[l] = (autoOut[l] ?? 0) + v);
              }
            });
            // 이 돈은 에비 순수익에서 이미 빠져 있다. 투자한 돈에 따로
            // 보여주는 만큼 들어온 돈의 에비에 되돌려야 순흐름이 맞는다.
            final airbnbBack = autoOut.values.fold(0.0, (s, v) => s + v);
            if (airbnbBack > 0) {
              autoIncome['에비'] = (autoIncome['에비'] ?? 0) + airbnbBack;
            }
            final incomeBy = <String, double>{};
            for (final e in manualIncome) {
              incomeBy[e.label] = (incomeBy[e.label] ?? 0) + e.amount;
            }
            autoIncome.forEach((k, v) {
              if (v > 0) incomeBy[k] = (incomeBy[k] ?? 0) + v;
            });
            final totalIn = incomeBy.values.fold(0.0, (s, v) => s + v);
            // 투자한 돈 = 수동 기록 + 자동(에비 부가세).
            // 같은 이름으로 손으로 넣은 것은 자동값으로 대체(중복 방지).
            final outBy = <String, double>{};
            for (final e in expense) {
              if (autoOut.containsKey(e.label)) continue;
              outBy[e.label] = (outBy[e.label] ?? 0) + e.amount;
            }
            autoOut.forEach((k, v) => outBy[k] = (outBy[k] ?? 0) + v);
            final totalOut = outBy.values.fold(0.0, (s, v) => s + v);

            List<_Slice> colorize(Map<String, double> by) {
              final out = <_Slice>[
                for (final entry in by.entries)
                  _Slice(entry.key, entry.value, Colors.white)
              ]..sort((a, b) => b.value.compareTo(a.value));
              for (var i = 0; i < out.length; i++) {
                out[i] =
                    _Slice(out[i].label, out[i].value, _palette[i % _palette.length]);
              }
              return out;
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(spacing: 6, runSpacing: 6, children: [
                  ChoicePill(
                    label: '${widget.month.month}월',
                    selected: !_all,
                    color: kMoneyColor,
                    onTap: () => setState(() => _all = false),
                  ),
                  ChoicePill(
                    label: '전체',
                    selected: _all,
                    color: kMoneyColor,
                    onTap: () => setState(() => _all = true),
                  ),
                ]),
                const Gap(14),
                // 도넛 2개 (크기 동일 · 순흐름은 제목 옆에)
                LayoutBuilder(builder: (context, c) {
                  final narrow = c.maxWidth < 720;
                  _DonutCard inD(bool st) => _DonutCard(
                      title: '들어온 돈',
                      slices: colorize(incomeBy),
                      total: totalIn,
                      color: AppColors.gold,
                      emptyMsg: '유입 없음',
                      stacked: st);
                  _DonutCard outD(bool st) => _DonutCard(
                      title: '투자한 돈',
                      slices: colorize(outBy),
                      total: totalOut,
                      color: AppColors.sky,
                      emptyMsg: '투자 없음',
                      stacked: st);
                  if (narrow) {
                    // 좁은 화면: 카드 세로로 쌓기 (도넛 위·범례 아래).
                    return Column(children: [inD(true), const Gap(16), outD(true)]);
                  }
                  // 넓은 화면: 두 카드를 같은 높이(더 큰 쪽)로 맞춘다.
                  // 카드 안엔 LayoutBuilder 가 없으므로 IntrinsicHeight 안전.
                  return IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: inD(false)),
                        const Gap(16),
                        Expanded(child: outD(false)),
                      ],
                    ),
                  );
                }),
                // 아직 안 낸 지출 — 있을 때만.
                Builder(builder: (context) {
                  final unpaid = expense.where((e) => !e.paid).toList();
                  // 필터가 켜져 있으면 0건이어도 남긴다 — 끌 곳이 없어진다.
                  if (unpaid.isEmpty && !_unpaidOnly) return const Gap(16);
                  final sum = unpaid.fold(0.0, (s, e) => s + e.amount);
                  return Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: _UnpaidBar(
                      count: unpaid.length,
                      amount: sum,
                      only: _unpaidOnly,
                      onToggle: () => setState(() => _unpaidOnly = !_unpaidOnly),
                    ),
                  );
                }),
                const Gap(16),
                // 월별 순흐름 막대 (전체일 때 · 클릭 가능)
                if (months.length > 1 && _month == null) ...[
                  _MonthlyFlowBars(
                    entries: all,
                    moduleByMonth: moduleByMonth,
                    onTap: (m) {
                      setState(() => _all = false);
                      widget.onPickMonth(m);
                    },
                  ),
                  const Gap(16),
                ],
                // 거래 내역
                GlassCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SectionHeader('${[...manualIncome, ...expense].length}건',
                          trailing: FilledButton.icon(
                            style: FilledButton.styleFrom(
                                backgroundColor: AppColors.gold,
                                foregroundColor: const Color(0xFF1B1400),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 10)),
                            onPressed: () => _addOrEdit(),
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('거래 추가'),
                          )),
                      const Gap(12),
                      TextField(
                        controller: _searchCtl,
                        onChanged: (v) => setState(() => _query = v),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: '항목이나 메모로 검색',
                          prefixIcon: const Icon(Icons.search_rounded, size: 20),
                          suffixIcon: _query.isEmpty
                              ? null
                              : IconButton(
                                  icon: const Icon(Icons.close_rounded, size: 18),
                                  onPressed: () {
                                    _searchCtl.clear();
                                    setState(() => _query = '');
                                  },
                                ),
                        ),
                      ),
                      const Gap(4),
                      Builder(builder: (context) {
                        final q = _query.trim().toLowerCase();
                        // 날짜만으로 정렬하면 같은 날 항목끼리 순서가 매번
                        // 달라진다(Dart sort 는 안정 정렬이 아니다).
                        // 금액·id 까지 내려가 순서를 못박는다.
                        var ledger = [...manualIncome, ...expense]
                          ..sort((a, b) {
                            final d = b.date.compareTo(a.date);
                            if (d != 0) return d;
                            final m = b.amount.compareTo(a.amount);
                            return m != 0 ? m : a.id.compareTo(b.id);
                          });
                        if (_unpaidOnly) {
                          ledger = ledger.where((e) => e.unpaid).toList();
                        }
                        final shown = q.isEmpty
                            ? ledger
                            : ledger
                                .where((e) =>
                                    e.label.toLowerCase().contains(q) ||
                                    (e.memo ?? '').toLowerCase().contains(q))
                                .toList();
                        if (shown.isEmpty) {
                          return EmptyState(
                              icon: Icons.receipt_long_rounded,
                              message: _unpaidOnly
                                  ? '안 낸 지출이 없습니다'
                                  : _query.isEmpty
                                      ? '거래를 추가하세요'
                                      : "'$_query' 검색 결과 없음");
                        }
                        return Column(
                          children: [
                            for (final e in shown)
                              _EntryRow(
                                entry: e,
                                onEdit: () => _addOrEdit(entry: e),
                                onDelete: () => _delete(e),
                                onTogglePaid: () => _togglePaid(e),
                              ),
                          ],
                        );
                      }),
                    ],
                  ),
                ),
              ],
            );
          },
        );
}

class _Slice {
  final String label;
  final double value;
  final Color color;
  _Slice(this.label, this.value, this.color);
}

class _DonutCard extends ConsumerWidget {
  final String title;
  final List<_Slice> slices;
  final double total;
  final Color color;
  final String emptyMsg;
  final bool stacked; // 좁은 화면: 도넛 위·범례 아래

  const _DonutCard({
    required this.title,
    required this.slices,
    required this.total,
    required this.color,
    this.emptyMsg = '데이터 없음',
    this.stacked = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final donut = SizedBox(
      height: 150,
      width: 150,
      child: Stack(
        alignment: Alignment.center,
        children: [
          PieChart(PieChartData(
            sectionsSpace: 2,
            centerSpaceRadius: 44,
            sections: [
              for (final s in slices)
                PieChartSectionData(
                  value: s.value,
                  color: s.color,
                  radius: 32,
                  showTitle: false,
                ),
            ],
          )),
          WonText(total,
              style: const TextStyle(fontSize: AppFont.section, fontWeight: FontWeight.w900)),
        ],
      ),
    );
    final legend = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final s in slices)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Container(
                  width: 12, height: 12,
                  decoration: BoxDecoration(
                      color: s.color, borderRadius: BorderRadius.circular(3)),
                ),
                const Gap(10),
                Flexible(
                  child: Text(noDot(s.label),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: AppFont.body, fontWeight: FontWeight.w600)),
                ),
                const Gap(10),
                Text('${(s.value / total * 100).toStringAsFixed(0)}%',
                    style: TextStyle(
                        color: color, fontSize: AppFont.body, fontWeight: FontWeight.w800)),
                const Gap(10),
                WonText(s.value,
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: AppFont.body)),
              ],
            ),
          ),
      ],
    );

    Widget body;
    if (total <= 0) {
      body = SizedBox(
        height: 160,
        child: EmptyState(icon: Icons.donut_large_rounded, message: emptyMsg),
      );
    } else if (stacked) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [Center(child: donut), const Gap(16), legend],
      );
    } else {
      body = Row(children: [donut, const Gap(18), Expanded(child: legend)]);
    }

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(title,
                  style: const TextStyle(fontSize: AppFont.section, fontWeight: FontWeight.w800)),
              const Spacer(),
              WonText(total,
                  style: TextStyle(
                      fontSize: AppFont.section, fontWeight: FontWeight.w900, color: color)),
            ],
          ),
          const Gap(18),
          // 넓은 화면: 카드가 더 큰 쪽 높이로 늘어나므로, 남는 공간에서 도넛/범례를 세로 가운데로.
          // 모바일(stacked): 카드 높이가 내용에 맞으므로 Expanded 없이 그대로.
          if (stacked) body else Expanded(child: Center(child: body)),
        ],
      ),
    );
  }
}

/// 월별 순흐름 막대 (클릭 → 해당 월).
class _MonthlyFlowBars extends StatelessWidget {
  final List<FlowEntry> entries;
  final Map<String, Map<String, double>> moduleByMonth;
  final void Function(DateTime) onTap;
  const _MonthlyFlowBars(
      {required this.entries, required this.moduleByMonth, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final byMonth = <String, double>{};
    for (final e in entries) {
      final k = DateTime(e.date.year, e.date.month).toIso8601String().substring(0, 10);
      // 모듈 라벨의 수동 입력은 위 도넛처럼 자동값으로 대체한다.
      if (e.isIn && kAutoIncomeLabels.contains(e.label)) continue;
      byMonth[k] = (byMonth[k] ?? 0) + e.signed;
    }
    moduleByMonth.forEach((k, m) {
      final v = m.values.fold(0.0, (s, x) => s + x);
      if (v != 0) byMonth[k] = (byMonth[k] ?? 0) + v;
    });
    final keys = byMonth.keys.toList()..sort();
    final recent = keys.length > 10 ? keys.sublist(keys.length - 10) : keys;
    final maxAbs =
        recent.map((k) => byMonth[k]!.abs()).fold(1.0, (a, b) => a > b ? a : b);
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader('월별 순흐름'),
          const Gap(18),
          SizedBox(
            height: 150,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final k in recent)
                  Expanded(
                    child: InkWell(
                      onTap: () => onTap(DateTime.parse(k)),
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            WonText(byMonth[k]!,
                                unit: false,
                                prefix: byMonth[k]! >= 0 ? '+' : '',
                                style: const TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: AppFont.caption,
                                    fontWeight: FontWeight.w700)),
                            const Gap(6),
                            Container(
                              height: (byMonth[k]!.abs() / maxAbs * 96).clamp(8, 96),
                              decoration: BoxDecoration(
                                color: byMonth[k]! >= 0
                                    ? AppColors.primary
                                    : AppColors.rose,
                                borderRadius: BorderRadius.circular(6),
                              ),
                            ),
                            const Gap(8),
                            Text(Dates.ym(DateTime.parse(k)),
                                style: const TextStyle(
                                    color: AppColors.textFaint, fontSize: AppFont.caption)),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 아직 안 낸 지출 요약. 「미납만 보기」로 목록을 좁힌다.
class _UnpaidBar extends StatelessWidget {
  final int count;
  final double amount;
  final bool only;
  final VoidCallback onToggle;
  const _UnpaidBar({
    required this.count,
    required this.amount,
    required this.only,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      accent: AppColors.rose,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: AppColors.rose.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(9),
            ),
            child: const Icon(Icons.schedule_send_rounded,
                size: 17, color: AppColors.rose),
          ),
          const Gap(11),
          const Expanded(
            child: Text('아직 안 낸 지출',
                style: TextStyle(
                    fontSize: AppFont.body,
                    fontWeight: FontWeight.w800,
                    color: AppColors.rose)),
          ),
          Text('$count건',
              style: const TextStyle(
                  fontSize: AppFont.body, fontWeight: FontWeight.w700)),
          const Gap(8),
          WonText(amount,
              style: const TextStyle(
                  fontSize: AppFont.body, fontWeight: FontWeight.w900)),
          const Gap(10),
          TextButton(
            onPressed: onToggle,
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              foregroundColor: only ? AppColors.rose : AppColors.textSecondary,
            ),
            child: Text(only ? '전체 보기' : '미납만',
                style: const TextStyle(
                    fontSize: AppFont.label, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}

class _EntryRow extends StatelessWidget {
  final FlowEntry entry;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  /// 나가는 돈에만 쓴다 — 입금 완료 토글.
  final VoidCallback onTogglePaid;

  const _EntryRow({
    required this.entry,
    required this.onEdit,
    required this.onDelete,
    required this.onTogglePaid,
  });

  @override
  Widget build(BuildContext context) {
    final isIn = entry.isIn;
    final color = isIn ? AppColors.gold : AppColors.sky;
    // 낸 것은 한 톤 죽인다 — 남은 것(미납)이 눈에 먼저 들어와야 한다.
    final done = !isIn && entry.paid;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 56,
            child: Text(Dates.md(entry.date),
                style: const TextStyle(
                    color: AppColors.textSecondary, fontSize: AppFont.label)),
          ),
          const Gap(8),
          if (isIn) ...[
            Container(
              width: 8, height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const Gap(10),
          ] else
            // 나가는 돈 — 실제로 냈는지 체크
            Tooltip(
              message: entry.paid ? '입금 완료 (눌러서 취소)' : '입금했으면 체크',
              child: SizedBox(
                width: 34,
                height: 34,
                child: Checkbox(
                  value: entry.paid,
                  onChanged: (_) => onTogglePaid(),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  activeColor: AppColors.primary,
                  side: const BorderSide(color: AppColors.border, width: 1.6),
                ),
              ),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(noDot(entry.label),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: AppFont.body,
                        color: done
                            ? AppColors.textSecondary
                            : AppColors.textPrimary)),
                if (entry.memo?.isNotEmpty == true) ...[
                  const Gap(2),
                  Text(noDot(entry.memo!),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: AppColors.textFaint, fontSize: AppFont.caption)),
                ],
              ],
            ),
          ),
          if (entry.unpaid) ...[
            const Pill('미납', color: AppColors.rose),
            const Gap(8),
          ],
          WonText(entry.amount,
              prefix: isIn ? '+' : '-',
              style: TextStyle(
                  color: isIn
                      ? AppColors.primary
                      : (done ? AppColors.textFaint : AppColors.rose),
                  fontWeight: FontWeight.w800,
                  fontSize: AppFont.body)),
          RecordMenu(onEdit: onEdit, onDelete: onDelete),
        ],
      ),
    );
  }
}
