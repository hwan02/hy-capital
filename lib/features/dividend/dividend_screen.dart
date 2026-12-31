import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/data/data_providers.dart';
import '../../core/data/fx_provider.dart';
import '../../core/edit/builtin_crud.dart';
import '../../core/edit/builtin_specs.dart';
import '../../core/edit/field_spec.dart';
import '../../core/edit/record_form.dart';
import '../../core/format/formatters.dart';
import '../../core/supabase/supabase_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/module_page.dart';
import '../../models/models.dart';

/// 주당 연 분배금 — 최근 1년 합(dividendTtm). 마지막 한 번 × 12 는 분기말에
/// 크게 주는 월배당(코플배)에서 배당률이 5.7%↔12.3%로 튄다. 합이 없으면(옛 함수) × 12.
double? annualDividend(Map info) {
  final last = (info['dividend'] as num?)?.toDouble();
  final ttm = (info['dividendTtm'] as num?)?.toDouble();
  if (ttm != null && ttm > 0) return ttm;
  return last == null ? null : last * 12;
}

/// 저장 직전에 티커로 이름(종목 이름을 비워 뒀을 때)·현재가(market_value)·연배당률(annual_yield)을 받아 채운다 —
/// 현재가·배당률은 «시세·배당 새로고침»과 같은 계산. 못 받으면 그대로(수정이면 있던 값), 이름은 티커로.
Future<Map<String, dynamic>> withDividendQuote(
    SupabaseClient sb, Map<String, dynamic> values) async {
  final sym = (values['symbol'] as String? ?? '').trim();
  if (sym.isEmpty) return values;
  final noName = (values['ticker'] as String? ?? '').trim().isEmpty;
  final out = {...values, if (noName) 'ticker': sym};
  try {
    final res = await sb.functions.invoke('stock-price', body: {'symbols': [sym]});
    final info = (res.data as Map)[sym];
    if (info is! Map) return out;
    final name = (info['name'] as String? ?? '').trim();
    if (noName && name.isNotEmpty) out['ticker'] = name;
    final price = (info['price'] as num?)?.toDouble();
    if (price == null || price <= 0) return out;
    final yearly = annualDividend(info);
    return {
      ...out,
      'market_value': price,
      if (yearly != null) 'annual_yield': yearly / price * 100,
    };
  } catch (_) {
    return out;
  }
}

class DividendScreen extends ConsumerWidget {
  const DividendScreen({super.key});

  Map<String, dynamic> _toMap(DividendHolding d) => {
        'ticker': d.ticker,
        'market': d.market,
        'symbol': d.symbol,
        'shares': d.shares,
        'purchase_amount': d.purchasePrice,
        'market_value': d.price,
        'annual_yield': d.annualYield,
        'owner': d.owner,
        'account': d.account,
      };

  /// 실시간 시세·배당 새로고침 — Edge Function(stock-price) 호출 →
  /// 각 종목 현재가·연배당률·이번 달 주당 배당을 갱신.
  Future<void> _refreshPrices(
      BuildContext context, WidgetRef ref, List<DividendHolding> holdings) async {
    final sb = ref.read(supabaseProvider);
    final rate = ref.read(usdKrwProvider).asData?.value ?? 1400;
    final withSym =
        holdings.where((d) => (d.symbol ?? '').trim().isNotEmpty).toList();
    void snack(String m) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
      }
    }

    if (withSym.isEmpty) {
      snack('종목에 티커/코드를 먼저 입력하세요');
      return;
    }
    try {
      final res = await sb.functions.invoke('stock-price',
          body: {'symbols': withSym.map((d) => d.symbol!.trim()).toList()});
      final data = (res.data as Map).cast<String, dynamic>();
      final uid = sb.auth.currentUser!.id;
      var updated = 0;
      for (final d in withSym) {
        final info = data[d.symbol!.trim()];
        if (info is! Map) continue;
        final price = (info['price'] as num?)?.toDouble();
        final div = (info['dividend'] as num?)?.toDouble();
        final upd = <String, dynamic>{};
        if (price != null && price > 0) {
          upd['market_value'] = price;
          final yearly = annualDividend(info);
          if (yearly != null) upd['annual_yield'] = yearly / price * 100;
        }
        if (upd.isNotEmpty) {
          await sb.from('dividend_holdings').update(upd).eq('id', d.id);
          updated++;
        }
        // 월별 실적에는 «받은» 분배금만 넣는다. 전엔 가장 최근 분배금을
        // 무조건 이번 달 칸에 넣어서, 분배락 뒤에 산 종목도 그 달에 받은
        // 것처럼 찍혔다(코플배 11/24 매수 → 10월분이 11월에 1.2만).
        final exDate = DateTime.tryParse('${info['dividendDate'] ?? ''}');
        final bought = d.createdAt;
        final eligible = exDate != null &&
            (bought == null ||
                DateTime(bought.year, bought.month, bought.day)
                    .isBefore(exDate));
        if (div != null && eligible) {
          // 지급은 분배락 며칠 뒤다(국장 월배당: 월말 기준일 → 다음 달 2일쯤).
          // 현금흐름은 «들어온 달»로 적는다.
          final pay = exDate.add(const Duration(days: 5));
          final m0 = DateTime(pay.year, pay.month)
              .toIso8601String()
              .substring(0, 10);
          await sb.from('monthly_entries').upsert({
            'user_id': uid,
            'category': 'dividend',
            'ref_id': d.id,
            'ref_name': d.ticker,
            'month': m0,
            'amount': div,
            // 원화 총액도 남긴다 — 종목을 지워도 이 달 배당은 남아야 한다.
            'krw': d.krw(div * d.shares, rate).round(),
          }, onConflict: 'user_id,category,ref_id,month');
        }
      }
      ref.invalidate(dividendProvider);
      ref.invalidate(monthlyEntriesProvider('dividend'));
      ref.invalidate(moduleIncomeThisMonthProvider);
      snack('시세 배당 갱신 완료 ($updated종목)');
    } catch (e) {
      snack('시세 조회 실패 — Edge Function 배포 여부 확인 ($e)');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(dividendProvider);
    final rate = ref.watch(usdKrwProvider).asData?.value ?? 1400;
    final entries = ref.watch(monthlyEntriesProvider('dividend')).asData?.value ?? [];
    final now = DateTime.now();

    double actualThisMonthKrw(List<DividendHolding> holdings) {
      var sum = 0.0;
      final byId = {for (final d in holdings) d.id: d};
      for (final e in entries) {
        if (e.month.year != now.year || e.month.month != now.month) continue;
        final d = byId[e.refId];
        sum += e.krw ?? (d == null ? 0 : d.krw(e.amount * d.shares, rate));
      }
      return sum;
    }

    return ModulePage(
      title: '배당금',
      icon: Icons.savings_rounded,
      color: AppColors.primary,
      children: [
        async.when(
          loading: AsyncStatus.loading,
          error: AsyncStatus.error,
          data: (holdings) {
            if (holdings.isEmpty) {
              // 종목을 다 팔아도 지난 배당 기록은 보여준다.
              return Column(
                children: [
                  const EmptyState(icon: Icons.savings, message: '보유 종목이 없습니다'),
                  const Gap(8),
                  FilledButton.icon(
                    onPressed: () => editBuiltinRecord(context, ref, dividendSpec,
                        prepare: (v) => withDividendQuote(ref.read(supabaseProvider), v)),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('종목 추가'),
                  ),
                  if (entries.isNotEmpty) ...[
                    const Gap(20),
                    _DividendMonthly(holdings: holdings, entries: entries, rate: rate),
                  ],
                  const Gap(20),
                  const _YieldTable(portfolioYield: 0),
                ],
              );
            }
            // KRW 총액 (미장은 ×환율)
            double sumKrw(double Function(DividendHolding) f) =>
                holdings.fold(0.0, (s, d) => s + d.krw(f(d), rate));
            final value = sumKrw((d) => d.marketValue);
            final monthly = sumKrw((d) => d.monthlyDividend);
            final annual = sumKrw((d) => d.annualDividend);
            final yieldPct = value <= 0 ? 0.0 : annual / value * 100;
            final actual = actualThisMonthKrw(holdings);

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _TotalHero(holdings: holdings, rate: rate),
                const Gap(14),
                Row(
                  children: [
                    Expanded(
                      child: Text('환율 USD ${_comma(rate)}원',
                          style: const TextStyle(
                              color: AppColors.textFaint, fontSize: AppFont.label)),
                    ),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary.withValues(alpha: 0.16),
                        foregroundColor: AppColors.primary,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                      ),
                      onPressed: () => _refreshPrices(context, ref, holdings),
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: const Text('시세 배당 새로고침'),
                    ),
                  ],
                ),
                const Gap(8),
                ResponsiveGrid(
                  minTileWidth: 160,
                  ratio: 1.25,
                  children: [
                    StatTile(label: '월 배당(추정)', value: '${Won.compact(monthly)}원',
                        icon: Icons.calendar_month_rounded, color: AppColors.primary),
                    StatTile(label: '연 배당(추정)', value: '${Won.compact(annual)}원',
                        icon: Icons.event_repeat_rounded, color: AppColors.sky),
                    StatTile(label: '평균 배당률', value: Pct.of(yieldPct, digits: 1),
                        icon: Icons.percent_rounded, color: AppColors.primary),
                    StatTile(label: '이번 달 배당금', value: '${Won.compact(actual)}원',
                        icon: Icons.paid_rounded, color: AppColors.gold),
                  ],
                ),
                const Gap(20),
                _PortfolioPie(holdings: holdings, rate: rate),
                const Gap(20),
                _OwnerBoard(
                  holdings: holdings,
                  rate: rate,
                  onAdd: (owner, account) => editBuiltinRecord(context, ref, dividendSpec,
                      initial: {'owner': owner, 'account': account, 'market': '국장'},
                      prepare: (v) => withDividendQuote(ref.read(supabaseProvider), v)),
                  // 복사는 시세를 못 받아도 원래 종목의 현재가·배당률로 들어간다.
                  onCopy: (d, owner, account) => editBuiltinRecord(context, ref, dividendSpec,
                      initial: {..._toMap(d), 'owner': owner, 'account': account},
                      fixed: {'market_value': d.price, 'annual_yield': d.annualYield},
                      prepare: (v) => withDividendQuote(ref.read(supabaseProvider), v)),
                  onEdit: (d) => editBuiltinRecord(context, ref, dividendSpec,
                      initial: _toMap(d), id: d.id,
                      prepare: (v) => withDividendQuote(ref.read(supabaseProvider), v)),
                  onDelete: (d) => deleteBuiltinRecord(
                      context, ref, dividendSpec, d.id, name: d.ticker),
                ),
                const Gap(4),
                _DividendMonthly(holdings: holdings, entries: entries, rate: rate),
                const Gap(20),
                _YieldTable(portfolioYield: yieldPct),
              ],
            );
          },
        ),
      ],
    );
  }

  static String _comma(double v) {
    final s = v.round().toString();
    return s.replaceAllMapped(
        RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
  }
}

// ── 포트폴리오 원형(도넛) ─────────────────────────────────────
class _PortfolioPie extends StatelessWidget {
  final List<DividendHolding> holdings;
  final double rate;
  const _PortfolioPie({required this.holdings, required this.rate});

  static const _palette = [
    AppColors.primary, AppColors.sky, AppColors.gold, AppColors.rose,
    AppColors.violet, Color(0xFFB4844E), Color(0xFF34D399), Color(0xFFFB923C),
    Color(0xFFE879F9), Color(0xFF2DD4BF),
  ];

  @override
  Widget build(BuildContext context) {
    // 같은 종목은 계좌가 달라도 한 칸으로 합친다(12/17 «똑같은거면 하나로 합쳐야지»), 몇 주인지도(«각 몇주인지»).
    final entries = _byStock(holdings, rate);
    final total = entries.fold(0.0, (s, e) => s + e.value);
    if (total <= 0) return const SizedBox.shrink();

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader('포트폴리오 구성'),
          const Gap(16),
          LayoutBuilder(builder: (context, c) {
            final chart = SizedBox(
              height: 180,
              width: 180,
              child: PieChart(
                PieChartData(
                  sectionsSpace: 2,
                  centerSpaceRadius: 48,
                  sections: [
                    for (var i = 0; i < entries.length; i++)
                      PieChartSectionData(
                        value: entries[i].value,
                        color: _palette[i % _palette.length],
                        radius: 44,
                        showTitle: entries[i].value / total >= 0.06,
                        title:
                            '${(entries[i].value / total * 100).toStringAsFixed(0)}%',
                        titleStyle: const TextStyle(
                            color: Colors.white,
                            fontSize: AppFont.label,
                            fontWeight: FontWeight.w800),
                        titlePositionPercentageOffset: 0.58,
                      ),
                  ],
                ),
              ),
            );
            final legend = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < entries.length; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Row(
                      children: [
                        Container(
                          width: 12, height: 12,
                          decoration: BoxDecoration(
                            color: _palette[i % _palette.length],
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                        const Gap(10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(entries[i].name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700, fontSize: AppFont.label)),
                              const Gap(2),
                              Text(_count(entries[i].shares),
                                  style: const TextStyle(
                                      color: AppColors.textSecondary, fontSize: AppFont.caption)),
                            ],
                          ),
                        ),
                        const Gap(12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text('${Won.compact(entries[i].value)}원',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: AppFont.body)),
                            const Gap(2),
                            Text('${(entries[i].value / total * 100).toStringAsFixed(0)}%',
                                style: const TextStyle(
                                    color: AppColors.textFaint, fontSize: AppFont.caption)),
                          ],
                        ),
                      ],
                    ),
                  ),
              ],
            );
            if (c.maxWidth < 520) {
              return Column(children: [chart, const Gap(16), legend]);
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                chart,
                const Gap(28),
                Expanded(child: legend),
              ],
            );
          }),
        ],
      ),
    );
  }
}

/// 같은 종목 한 묶음(계좌가 달라도) — 포트폴리오 범례·사람 칸의 «몇 주» 칩.
class _Stock {
  final String name; // 처음 본 종목 이름
  final String short; // 칩에 쓸 짧은 이름
  double shares = 0;
  double value = 0; // 원화 평가액
  _Stock(this.name, this.short);
}

/// 티커(없으면 이름)로 묶어 평가액 큰 순.
List<_Stock> _byStock(Iterable<DividendHolding> hs, double rate) {
  final m = <String, _Stock>{};
  for (final d in hs) {
    final k = (d.symbol ?? '').trim().isEmpty ? d.ticker : d.symbol!.trim();
    final s = m.putIfAbsent(k, () => _Stock(d.ticker, _short(d)));
    s.shares += d.shares;
    s.value += d.krw(d.marketValue, rate);
  }
  return m.values.toList()..sort((a, b) => b.value.compareTo(a.value));
}

/// 짧은 이름 — 이름 끝 괄호 속 별칭(«…(코플배)» → 코플배), 없으면 미장은 티커(AGNC), 아니면 이름.
String _short(DividendHolding d) {
  final alias = RegExp(r'\(([^)]+)\)\s*$').firstMatch(d.ticker);
  if (alias != null) return alias.group(1)!;
  final sym = (d.symbol ?? '').trim();
  return d.isUsd && sym.isNotEmpty ? sym : d.ticker;
}

/// 393 → «393주», 1234 → «1,234주».
String _count(double n) =>
    '${n.round().toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},')}주';

// 공용은 뺐다(12/17 «공용 ISA를 굳이 할 필요없겠다 … 공용은 없애줘»). 다른 사람으로 들어간 종목이 남아 있으면
// 그 사람 칸이 따로 붙는다(_OwnerBoard).
const _owners = ['와이프', '남편'];
const _ownerColor = {
  '공용': AppColors.gold,
  '와이프': AppColors.rose,
  '남편': AppColors.sky,
};
// 둘 다 일반 · 연금 · ISA · IRP(12/17 «연금 IRP는 각각 칸을 나누어줘» → «IRP를 제일 밑으로»
// → «남편에 ISA 넣고»). 목록에 없는 계좌의 종목은 칸이 따로 붙는다.
const _ownerAccounts = {
  '와이프': ['일반', '연금', 'ISA', 'IRP'],
  '남편': ['일반', '연금', 'ISA', 'IRP'],
};

// ── 최종 합산 자산 ───────────────────────────────────────────
class _TotalHero extends StatelessWidget {
  final List<DividendHolding> holdings;
  final double rate;
  const _TotalHero({required this.holdings, required this.rate});

  @override
  Widget build(BuildContext context) {
    double value(Iterable<DividendHolding> hs) =>
        hs.fold(0.0, (s, d) => s + d.krw(d.marketValue, rate));
    final total = value(holdings);
    return GlassCard(
      accent: AppColors.gold,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('최종 합산 자산',
              style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: AppFont.label,
                  fontWeight: FontWeight.w600)),
          const Gap(6),
          Text('${Won.compact(total)}원',
              style: const TextStyle(
                  fontSize: AppFont.hero, fontWeight: FontWeight.w800)),
          const Gap(14),
          Row(children: [
            for (final o in _owners) ...[
              if (o != _owners.first) const Gap(10),
              Expanded(child: _OwnerTotal(owner: o, holdings: holdings.where((d) => d.owner == o), rate: rate)),
            ],
          ]),
        ],
      ),
    );
  }
}

/// 맨 위 합산 카드 안의 사람 한 칸 — 평가액과 월 배당.
class _OwnerTotal extends StatelessWidget {
  final String owner;
  final Iterable<DividendHolding> holdings;
  final double rate;
  const _OwnerTotal({required this.owner, required this.holdings, required this.rate});

  @override
  Widget build(BuildContext context) {
    final color = _ownerColor[owner] ?? AppColors.gold;
    final value = holdings.fold(0.0, (s, d) => s + d.krw(d.marketValue, rate));
    final monthly = holdings.fold(0.0, (s, d) => s + d.krw(d.monthlyDividend, rate));
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border(left: BorderSide(color: color, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(owner,
              style: TextStyle(color: color, fontSize: AppFont.label, fontWeight: FontWeight.w700)),
          const Gap(4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text('${Won.compact(value)}원',
                style: const TextStyle(fontSize: AppFont.title, fontWeight: FontWeight.w800)),
          ),
          const Gap(2),
          Text('월 ${Won.compact(monthly)}원',
              style: const TextStyle(color: AppColors.textSecondary, fontSize: AppFont.caption)),
        ],
      ),
    );
  }
}

// ── 와이프 · 남편 ─────────────────────────────────────────
// 종목 왼쪽 손잡이를 끌어 다른 사람·계좌 칸에 놓으면 옮길지 복사할지 묻는다(2026-12-17 주인: «공용 와이프 남편
// 배당금 쪽에 드래그앤 드랍으로 옮길수있게» → «드래그앤 드롭하면 복사할껀지 옮길건지 물어봐줘», 같은 ETF를 다른
// 계좌에서도 샀다). 옮기면 바로 그 칸에 보이고 저장이 실패하면 되돌린다. 복사는 그 칸으로 채운 추가 폼을 연다.
class _OwnerBoard extends ConsumerStatefulWidget {
  final List<DividendHolding> holdings;
  final double rate;
  final void Function(String owner, String account) onAdd;
  final void Function(DividendHolding d, String owner, String account) onCopy;
  final void Function(DividendHolding) onEdit;
  final void Function(DividendHolding) onDelete;
  const _OwnerBoard({
    required this.holdings,
    required this.rate,
    required this.onAdd,
    required this.onCopy,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  ConsumerState<_OwnerBoard> createState() => _OwnerBoardState();
}

class _OwnerBoardState extends ConsumerState<_OwnerBoard> {
  final _moved = <String, (String, String)>{}; // 종목 id → (사람, 계좌). 서버 값이 따라오면 지운다.

  @override
  void didUpdateWidget(covariant _OwnerBoard old) {
    super.didUpdateWidget(old);
    for (final d in widget.holdings) {
      if (_moved[d.id] == (d.owner, d.account)) _moved.remove(d.id);
    }
  }

  Future<void> _drop(DividendHolding d, String owner, String account) async {
    final pick = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('옮길까요, 복사할까요?'),
        content: Text('${d.ticker} → $owner $account'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('취소')),
          OutlinedButton(onPressed: () => Navigator.pop(ctx, 'copy'), child: const Text('복사')),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'move'), child: const Text('옮기기')),
        ],
      ),
    );
    if (!mounted) return;
    if (pick == 'move') await _move(d, owner, account);
    if (pick == 'copy') widget.onCopy(d, owner, account);
  }

  Future<void> _move(DividendHolding d, String owner, String account) async {
    setState(() => _moved[d.id] = (owner, account));
    try {
      await ref
          .read(supabaseProvider)
          .from('dividend_holdings')
          .update({'owner': owner, 'account': account}).eq('id', d.id);
      ref.invalidate(dividendProvider);
    } catch (e) {
      if (!mounted) return;
      setState(() => _moved.remove(d.id));
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('${d.ticker} 옮기기 실패: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final holdings = [
      for (final d in widget.holdings)
        if (_moved[d.id] case (final o, final a)) d.movedTo(o, a) else d,
    ];
    final owners = [
      ..._owners,
      for (final o in holdings.map((d) => d.owner).toSet())
        if (!_owners.contains(o)) o,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final owner in owners)
          _OwnerSection(
            owner: owner,
            rate: widget.rate,
            holdings: holdings.where((d) => d.owner == owner).toList(),
            onAdd: (account) => widget.onAdd(owner, account),
            onEdit: widget.onEdit,
            onDelete: widget.onDelete,
            onDrop: (d, account) => _drop(d, owner, account),
          ),
      ],
    );
  }
}

class _OwnerSection extends StatelessWidget {
  final String owner;
  final double rate;
  final List<DividendHolding> holdings;
  final void Function(String account) onAdd;
  final void Function(DividendHolding) onEdit;
  final void Function(DividendHolding) onDelete;
  final void Function(DividendHolding d, String account) onDrop;
  const _OwnerSection({
    required this.owner,
    required this.rate,
    required this.holdings,
    required this.onAdd,
    required this.onEdit,
    required this.onDelete,
    required this.onDrop,
  });

  @override
  Widget build(BuildContext context) {
    final color = _ownerColor[owner] ?? AppColors.gold;
    final listed = _ownerAccounts[owner] ?? const <String>[];
    final accounts = [
      ...listed,
      // 목록에 없는 계좌로 들어간 종목도 빠뜨리지 않는다.
      for (final a in holdings.map((d) => d.account).toSet())
        if (!listed.contains(a)) a,
    ];
    double value(Iterable<DividendHolding> hs) =>
        hs.fold(0.0, (s, d) => s + d.krw(d.marketValue, rate));
    double monthly(Iterable<DividendHolding> hs) =>
        hs.fold(0.0, (s, d) => s + d.krw(d.monthlyDividend, rate));

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: GlassCard(
        accent: color,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 오른쪽엔 종목마다 몇 주(12/17 «와이프랑 남편에도 오른쪽에 각각 몇주인지»).
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(owner,
                          style: TextStyle(
                              color: color, fontSize: AppFont.title, fontWeight: FontWeight.w800)),
                      const Gap(4),
                      Wrap(
                        spacing: 10,
                        crossAxisAlignment: WrapCrossAlignment.end,
                        children: [
                          Text('${Won.compact(value(holdings))}원',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800, fontSize: AppFont.section)),
                          Text('월 ${Won.compact(monthly(holdings))}원',
                              style: const TextStyle(
                                  color: AppColors.textSecondary, fontSize: AppFont.label)),
                        ],
                      ),
                    ],
                  ),
                ),
                const Gap(12),
                Flexible(
                  // Wrap 은 내용만큼만 넓어서 Align 으로 오른쪽 끝에 붙인다.
                  child: Align(
                    alignment: Alignment.topRight,
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final st in _byStock(holdings, rate))
                          _ShareChip(name: st.short, shares: st.shares, color: color),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const Gap(6),
            for (final account in accounts) ...[
              const Gap(8),
              // 계좌 칸 하나가 놓는 자리 — 끌고 올라오면 테두리가 켜진다(빈 칸에도 놓을 수 있다).
              DragTarget<DividendHolding>(
                onWillAcceptWithDetails: (e) =>
                    e.data.owner != owner || e.data.account != account,
                onAcceptWithDetails: (e) => onDrop(e.data, account),
                builder: (context, cand, _) {
                  final hs = holdings.where((d) => d.account == account).toList();
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    padding: EdgeInsets.fromLTRB(10, 6, 4, hs.isEmpty ? 6 : 10),
                    decoration: BoxDecoration(
                      color: cand.isNotEmpty
                          ? color.withValues(alpha: 0.12)
                          : AppColors.surfaceAlt.withValues(alpha: hs.isEmpty ? 0.3 : 0.6),
                      border: Border.all(
                          color: cand.isNotEmpty
                              ? color.withValues(alpha: 0.7)
                              : AppColors.border.withValues(alpha: 0.6)),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Pill(account, color: color),
                            const Gap(10),
                            Expanded(
                              child: Wrap(spacing: 10, children: [
                                if (hs.isNotEmpty) ...[
                                  Text('${Won.compact(value(hs))}원',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w700, fontSize: AppFont.label)),
                                  Text('월 ${Won.compact(monthly(hs))}원',
                                      style: const TextStyle(
                                          color: AppColors.textSecondary, fontSize: AppFont.label)),
                                ],
                              ]),
                            ),
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                  foregroundColor: color, visualDensity: VisualDensity.compact),
                              onPressed: () => onAdd(account),
                              icon: const Icon(Icons.add_rounded, size: 16),
                              label: const Text('추가'),
                            ),
                          ],
                        ),
                        for (final d in hs) ...[
                          const Gap(8),
                          _HoldingRow(
                              d: d,
                              rate: rate,
                              color: color,
                              onEdit: () => onEdit(d),
                              onDelete: () => onDelete(d)),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HoldingRow extends StatelessWidget {
  final DividendHolding d;
  final double rate;
  final Color color; // 사람 색 — 끄는 동안 따라오는 이름표 테두리
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  const _HoldingRow(
      {required this.d,
      required this.rate,
      required this.color,
      required this.onEdit,
      required this.onDelete});

  @override
  Widget build(BuildContext context) {
    final marketColor = d.isUsd ? AppColors.primary : AppColors.sky;
    return Row(
      children: [
        _DragHandle(d: d, color: color),
        CircleAvatar(
          radius: 16,
          backgroundColor: marketColor.withValues(alpha: 0.15),
          child: Text(d.ticker.characters.first,
              style: TextStyle(color: marketColor, fontWeight: FontWeight.w800)),
        ),
        const Gap(12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(d.ticker,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: AppFont.body)),
              const Gap(3),
              // 중간점으로 잇지 않고 띄운다(12/17 «중간점? 그건 절대 쓰지마»).
              Wrap(spacing: 12, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text(_count(d.shares),
                    style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: AppFont.label)),
                Text(d.isUsd ? '미장 \$' : '국장',
                    style: const TextStyle(color: AppColors.textFaint, fontSize: AppFont.caption)),
                Text('평가 ${Won.compact(d.krw(d.marketValue, rate))}원',
                    style: const TextStyle(color: AppColors.textSecondary, fontSize: AppFont.label)),
                Text('손익 ${Pct.signed(d.returnPct)}',
                    style: TextStyle(
                        color: d.returnPct < 0 ? AppColors.rose : AppColors.primary,
                        fontSize: AppFont.label)),
                Text('배당률 ${Pct.of(d.annualYield, digits: 1)}',
                    style: const TextStyle(color: AppColors.textSecondary, fontSize: AppFont.label)),
              ]),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text('${Won.compact(d.krw(d.monthlyDividend, rate))}원',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: AppFont.body)),
            const Text('월(추정)',
                style: TextStyle(color: AppColors.textFaint, fontSize: AppFont.caption)),
          ],
        ),
        RecordMenu(onEdit: onEdit, onDelete: onDelete),
      ],
    );
  }
}

/// 사람 칸 제목 오른쪽 «코플배 393주» 칩.
class _ShareChip extends StatelessWidget {
  final String name;
  final double shares;
  final Color color;
  const _ShareChip({required this.name, required this.shares, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(name,
            style: const TextStyle(
                color: AppColors.textPrimary, fontSize: AppFont.label, fontWeight: FontWeight.w600)),
        const Gap(6),
        Text(_count(shares),
            style: TextStyle(color: color, fontSize: AppFont.label, fontWeight: FontWeight.w800)),
      ]),
    );
  }
}

/// 끌어서 옮기는 손잡이. 줄 전체를 끌게 하면 폰에서 스크롤과 싸운다(책 화면과 같게). 끄는 동안 종목 이름이 따라온다.
class _DragHandle extends StatelessWidget {
  final DividendHolding d;
  final Color color;
  const _DragHandle({required this.d, required this.color});

  @override
  Widget build(BuildContext context) {
    final handle = Padding(
      padding: const EdgeInsets.fromLTRB(0, 8, 6, 8),
      child: Icon(Icons.drag_indicator_rounded,
          size: 20, color: AppColors.textFaint.withValues(alpha: 0.8)),
    );
    return MouseRegion(
      cursor: SystemMouseCursors.grab,
      child: Draggable<DividendHolding>(
        data: d,
        dragAnchorStrategy: pointerDragAnchorStrategy,
        feedback: Material(
          color: Colors.transparent,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 280),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: color),
              boxShadow: [
                BoxShadow(
                    color: Colors.black.withValues(alpha: 0.45),
                    blurRadius: 12,
                    offset: const Offset(0, 4)),
              ],
            ),
            child: Text(d.ticker,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: AppFont.label,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary)),
          ),
        ),
        childWhenDragging: Opacity(opacity: 0.3, child: handle),
        child: handle,
      ),
    );
  }
}

/// 월별 추적 — 아무 달이나 종목별 '주당 분배금' 입력 → ×수량(×환율) = 실제 배당.
/// ‹ › 로 한 칸씩 앞뒤 달을 본다(2026-12-17 주인: «좌우클릭하면 왼쪽 꺼 보게 하거나 오른쪽꺼 보게»).
/// 가로 스크롤은 쓰지 않는다 — 스와이프가 브라우저 뒤로가기로 먹힌다.
class _DividendMonthly extends ConsumerStatefulWidget {
  final List<DividendHolding> holdings;
  final List<MonthlyEntry> entries;
  final double rate;
  const _DividendMonthly(
      {required this.holdings, required this.entries, required this.rate});

  @override
  ConsumerState<_DividendMonthly> createState() => _DividendMonthlyState();
}

class _DividendMonthlyState extends ConsumerState<_DividendMonthly> {
  int _shift = 0; // ‹ › 로 옮긴 달 수(음수 = 앞 달)

  Future<void> _input() async {
    final holdings = widget.holdings, entries = widget.entries, rate = widget.rate;
    // 1) 기록할 월 선택 (월 전용)
    final picked = await pickMonth(context);
    if (picked == null) return;
    final month = DateTime(picked.year, picked.month);
    final monthStr = month.toIso8601String().substring(0, 10);
    // 2) 종목별 주당 분배금 입력
    final fields = [
      for (final d in holdings)
        FieldSpec(
            key: d.id,
            label: '${d.ticker} 주당 분배금${d.isUsd ? ' (\$)' : ''}',
            type: FieldType.number),
    ];
    final initial = <String, dynamic>{};
    for (final d in holdings) {
      for (final e in entries) {
        if (e.refId == d.id &&
            e.month.year == month.year &&
            e.month.month == month.month) {
          initial[d.id] = e.amount;
        }
      }
    }
    if (!mounted) return;
    final values = await showRecordForm(context,
        title: '${Dates.ym(month)} 주당 분배금 (비우면 지움)',
        fields: fields,
        initial: initial,
        accent: AppColors.primary);
    if (values == null) return;
    final sb = ref.read(supabaseProvider);
    final uid = sb.auth.currentUser!.id;
    final rows = <Map<String, dynamic>>[];
    for (final d in holdings) {
      final v = values[d.id];
      if (v == null) {
        // 있던 칸을 비웠으면 그 달 기록을 지운다 — 잘못 찍힌 달을 고칠 길.
        if (initial.containsKey(d.id)) {
          await sb
              .from('monthly_entries')
              .delete()
              .eq('user_id', uid)
              .eq('category', 'dividend')
              .eq('ref_id', d.id)
              .eq('month', monthStr);
        }
        continue;
      }
      rows.add({
        'user_id': uid,
        'category': 'dividend',
        'ref_id': d.id,
        'ref_name': d.ticker,
        'month': monthStr,
        'amount': v,
        'krw': d.krw((v as num).toDouble() * d.shares, rate).round(),
      });
    }
    if (rows.isNotEmpty) {
      await sb.from('monthly_entries').upsert(rows,
          onConflict: 'user_id,category,ref_id,month');
    }
    ref.invalidate(monthlyEntriesProvider('dividend'));
  }

  @override
  Widget build(BuildContext context) {
    final holdings = widget.holdings, entries = widget.entries, rate = widget.rate;
    final sharesById = {for (final d in holdings) d.id: d.shares};
    final usdById = {for (final d in holdings) d.id: d.isUsd};
    final byMonth = <String, double>{};
    for (final e in entries) {
      final krw = e.krw ??
          e.amount *
              (sharesById[e.refId] ?? 0) *
              ((usdById[e.refId] ?? false) ? rate : 1);
      final key = Dates.ym(e.month);
      byMonth[key] = (byMonth[key] ?? 0) + krw;
    }
    // 종목을 다시 넣은 달(지금 종목 중 가장 이른 등록일)부터 보여 준다.
    // 그 전 기록은 지운 종목 것이라 지금 포트폴리오와 안 맞는다(2026-12-17 주인:
    // «빠져있었던건 패스하고 다시 입력했을 때부터»). 지난달까지·이번 달은 실적,
    // 다음 달부터는 지금 종목의 월 배당(추정)을 흐리게 «예상»으로 그린다.
    final now = DateTime.now();
    final thisMonth = DateTime(now.year, now.month);
    final starts = [
      for (final d in holdings)
        if (d.createdAt != null) DateTime(d.createdAt!.year, d.createdAt!.month)
    ]..sort();
    // 볼 수 있는 달 전부 — 종목을 다시 넣기 전 기록(지운 종목 것)은 기록이 있는 달만(빈 달은 건너뛴다).
    final timeline = <({String label, double value, bool estimate})>[];
    var thisIdx = -1;
    if (starts.isEmpty) {
      for (final k in byMonth.keys.toList()..sort()) {
        timeline.add((label: k, value: byMonth[k]!, estimate: false));
      }
    } else {
      final est = holdings.fold(0.0, (s, d) => s + d.krw(d.monthlyDividend, rate));
      final last = DateTime(thisMonth.year, thisMonth.month + 12);
      for (final k in byMonth.keys.toList()..sort()) {
        if (k.compareTo(Dates.ym(starts.first)) < 0) {
          timeline.add((label: k, value: byMonth[k]!, estimate: false));
        }
      }
      for (var m = starts.first; !m.isAfter(last); m = DateTime(m.year, m.month + 1)) {
        final k = Dates.ym(m);
        if (m == thisMonth) thisIdx = timeline.length;
        timeline.add(!m.isAfter(thisMonth) || byMonth.containsKey(k)
            ? (label: k, value: byMonth[k] ?? 0, estimate: false)
            : (label: k, value: est, estimate: true));
      }
    }

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: SectionHeader('배당 월별 추적'),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  side: BorderSide(color: AppColors.primary.withValues(alpha: 0.5)),
                ),
                // 종목이 없으면 입력할 게 없다(지난 기록만 보여준다).
                onPressed: holdings.isEmpty ? null : _input,
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('월 입력'),
              ),
            ],
          ),
          const Gap(16),
          if (timeline.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text('“월 입력”으로 원하는 달의 주당 분배금을 기록하세요',
                  style: TextStyle(color: AppColors.textFaint)),
            )
          else
            Builder(builder: (context) {
              // 한 번에 7칸 — 처음엔 지난 3칸 · 이번 달 · 다음 3달 예상(12/17 «과거3개 미래 3개가 보여지는거 디폴트로»).
              final n = timeline.length < 7 ? timeline.length : 7;
              final home = thisIdx < 0 ? timeline.length - n : thisIdx - 3;
              final maxStart = timeline.length - n;
              final start = (home + _shift).clamp(0, maxStart);
              final bars = timeline.sublist(start, start + n);
              final maxV = bars.fold(1.0, (a, b) => b.value > a ? b.value : a);
              Widget arrow(IconData icon, int to) => IconButton(
                    onPressed: to < 0 || to > maxStart
                        ? null
                        : () => setState(() => _shift = to - home),
                    icon: Icon(icon, size: 22),
                    color: AppColors.textSecondary,
                    disabledColor: AppColors.textFaint.withValues(alpha: 0.3),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 28, minHeight: 40),
                  );
              return SizedBox(
                height: 132,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Align(
                        alignment: Alignment.center,
                        child: arrow(Icons.chevron_left_rounded, start - 1)),
                    for (final b in bars)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 5),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text('${Won.compact(b.value)}원',
                                    style: TextStyle(
                                        color: b.estimate
                                            ? AppColors.textFaint
                                            : AppColors.textPrimary,
                                        fontSize: AppFont.label,
                                        fontWeight: FontWeight.w800)),
                              ),
                              const Gap(6),
                              Container(
                                height: (b.value / maxV * 62).clamp(4, 62),
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: b.estimate
                                        ? [
                                            AppColors.primary.withValues(alpha: 0.28),
                                            const Color(0xFF15803D).withValues(alpha: 0.28),
                                          ]
                                        : const [AppColors.primary, Color(0xFF15803D)],
                                  ),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                              ),
                              const Gap(7),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(b.estimate ? '${b.label} 예상' : b.label,
                                    style: TextStyle(
                                        color: b.estimate
                                            ? AppColors.textFaint
                                            : AppColors.textSecondary,
                                        fontSize: AppFont.caption,
                                        fontWeight: FontWeight.w600)),
                              ),
                            ],
                          ),
                        ),
                      ),
                    Align(
                        alignment: Alignment.center,
                        child: arrow(Icons.chevron_right_rounded, start + 1)),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}

/// 투자금별 예상 배당 — 2천만·5천만·1억~10억. 세후는 배당소득세 15.4%를 뺀 값.
/// 연 배당(세전)이 2천만 원을 넘으면 금융소득종합과세 대상이다.
class _YieldTable extends StatefulWidget {
  final double portfolioYield; // 내 포트폴리오 평균 배당률(%), 없으면 0
  const _YieldTable({required this.portfolioYield});

  @override
  State<_YieldTable> createState() => _YieldTableState();
}

class _YieldTableState extends State<_YieldTable> {
  static const _taxRate = 0.154;
  static const _comprehensiveLimit = 20000000.0;
  static const _defaultYield = 5.0;
  static const _presets = [3.0, 5.0, 7.0, 10.0];
  static final _amounts = [
    20000000.0,
    50000000.0,
    for (var i = 1; i <= 10; i++) i * 100000000.0,
  ];

  double? _custom; // 사용자가 고른 배당률(%)

  bool get _hasPortfolio => widget.portfolioYield > 0;
  double get _yield =>
      _custom ?? (_hasPortfolio ? widget.portfolioYield : _defaultYield);

  String _fmt(double v) => v.toStringAsFixed(v == v.roundToDouble() ? 0 : 1);

  Future<void> _enter() async {
    final values = await showRecordForm(context,
        title: '배당률 직접 입력',
        fields: const [
          FieldSpec(key: 'y', label: '연 배당률', type: FieldType.percent, required: true),
        ],
        initial: {'y': _yield},
        accent: AppColors.primary);
    final v = (values?['y'] as num?)?.toDouble();
    if (v != null && v > 0) setState(() => _custom = v);
  }

  @override
  Widget build(BuildContext context) {
    final y = _yield;
    final source = _custom != null
        ? '직접 선택'
        : (_hasPortfolio ? '내 포트폴리오 평균' : '기본값');
    const head = TextStyle(
        color: AppColors.textFaint, fontSize: AppFont.caption, fontWeight: FontWeight.w600);

    Widget cell(String t, {TextStyle? style, int flex = 1}) => Expanded(
          flex: flex,
          child: Text(t,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style),
        );

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader('투자금별 예상 배당'),
          const Gap(12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (_hasPortfolio)
                ChoicePill(
                  label: '내 평균 ${Pct.of(widget.portfolioYield, digits: 1)}',
                  selected: _custom == null,
                  color: AppColors.primary,
                  onTap: () => setState(() => _custom = null),
                ),
              for (final p in _presets)
                ChoicePill(
                  label: '${_fmt(p)}%',
                  selected: _custom == p || (!_hasPortfolio && _custom == null && p == _defaultYield),
                  color: AppColors.primary,
                  onTap: () => setState(() => _custom = p),
                ),
              ChoicePill(
                label: _custom != null && !_presets.contains(_custom)
                    ? '직접 ${_fmt(_custom!)}%'
                    : '직접',
                icon: Icons.edit_rounded,
                selected: _custom != null && !_presets.contains(_custom),
                color: AppColors.primary,
                onTap: _enter,
              ),
            ],
          ),
          const Gap(10),
          Wrap(spacing: 14, runSpacing: 4, children: [
            Text('배당률 ${Pct.of(y, digits: 1)} ($source)',
                style: const TextStyle(color: AppColors.textSecondary, fontSize: AppFont.label)),
            const Text('배당소득세 15.4%',
                style: TextStyle(color: AppColors.textSecondary, fontSize: AppFont.label)),
          ]),
          const Gap(14),
          Row(children: [
            const Expanded(flex: 5, child: Text('투자금', style: head)),
            cell('연(세전)', style: head, flex: 4),
            cell('연(세후)', style: head, flex: 4),
            cell('월(세후)', style: head, flex: 4),
          ]),
          const Divider(height: 16, color: AppColors.border),
          for (final a in _amounts)
            Builder(builder: (context) {
              final gross = a * y / 100;
              final net = gross * (1 - _taxRate);
              final over = gross > _comprehensiveLimit;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(children: [
                  Expanded(
                    flex: 5,
                    // 폰 폭에선 «10억원 종합과세»가 칸을 살짝 넘는다 — 넘치면 줄여 넣는다.
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text('${Won.compact(a)}원',
                            style: const TextStyle(
                                fontWeight: FontWeight.w700, fontSize: AppFont.body)),
                        if (over) ...[
                          const Gap(6),
                          const Pill('종합과세', color: AppColors.rose),
                        ],
                      ]),
                    ),
                  ),
                  cell('${Won.compact(gross)}원',
                      flex: 4,
                      style: TextStyle(
                          color: over ? AppColors.rose : AppColors.textSecondary,
                          fontSize: AppFont.label)),
                  cell('${Won.compact(net)}원',
                      flex: 4,
                      style: const TextStyle(
                          color: AppColors.textSecondary, fontSize: AppFont.label)),
                  cell('${Won.compact(net / 12)}원',
                      flex: 4,
                      style: const TextStyle(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w800,
                          fontSize: AppFont.body)),
                ]),
              );
            }),
        ],
      ),
    );
  }
}
