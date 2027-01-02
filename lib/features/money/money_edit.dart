// 돈 관리 — 넣기·고치기·쉬기·삭제. 폼 모양은 builtin_specs.dart 의 money*Spec.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import '../../core/data/data_providers.dart';
import '../../core/edit/builtin_crud.dart';
import '../../core/edit/builtin_specs.dart';
import '../../core/edit/crud.dart';
import '../../core/edit/field_spec.dart';
import '../../core/edit/record_form.dart';
import '../../core/supabase/supabase_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../models/models.dart';
import 'money_look.dart';
import 'money_math.dart';

String _ymd(DateTime d) => d.toIso8601String().substring(0, 10);

DateTime _thisMonth() {
  final now = DateTime.now();
  return DateTime(now.year, now.month);
}

/// 70.0 → 70. 폼 칸에 «70.0»으로 뜨지 않게.
num? _plain(double? v) =>
    v == null ? null : (v == v.roundToDouble() ? v.toInt() : v);

/// 공용 폼은 빈 칸을 아예 안 보낸다(NOT NULL 칸은 DB 기본값). 고칠 때 비운 칸은
/// null 로 보내야 지워진다.
Map<String, dynamic> _withNulls(
        Map<String, dynamic> v, Iterable<String> keys) =>
    {for (final k in keys) k: null, ...v};

/// 며칠·몇 개월은 정수 칸이다.
void _toInt(Map<String, dynamic> v, String key, int min, int max) {
  final n = v[key];
  if (n is num) v[key] = n.round().clamp(min, max);
}

/// 그 달 들어온 돈 — 사업은 목표 금액. 이 달 줄이 없으면 새로 만들고, 지난 값을 미리
/// 채워 둔다.
Future<void> editIncome(BuildContext context, WidgetRef ref, PoolMonth p) {
  final row = p.row;
  final pool = p.pool;
  final biz = pool == MoneyPool.biz;
  final before = p.goal ?? p.income;
  return editBuiltinRecord(
    context,
    ref,
    moneyIncomeSpec(
        title: '${p.month.month}월 ${biz ? '목표' : pool.label}',
        accent: pool.color,
        pool: pool),
    id: row?.id,
    initial: {
      'net': (row?.net ?? 0) > 0 ? row!.net : (before > 0 ? before : null),
      'gross': row?.gross,
      'paid_on': row?.paidOn == null ? null : _ymd(row!.paidOn!),
      'memo': row?.memo,
    },
    fixed: row != null
        ? const {}
        : {
            'month': _ymd(p.month),
            'pool': pool.name,
          },
    prepare: (v) async => row == null
        ? v
        : _withNulls(v, [
            if (pool == MoneyPool.me) 'gross',
            if (!biz) 'paid_on',
            'memo',
          ]),
  );
}

/// 새 항목은 그 주머니의 맨 끝에.
int _nextOrder(WidgetRef ref, MoneyPool pool) =>
    (ref.read(budgetItemsProvider).value ?? const [])
        .where((i) => i.pool == pool)
        .fold(0, (n, i) => i.sortOrder > n ? i.sortOrder : n) +
    10;

/// 고친 항목 저장. «확인»만 누른 줄은 정한 돈을 그대로 보냈다는 뜻이라, 금액을 고치면
/// 보낸 돈도 따라간다(2027-01-02 확인한 뒤 금액을 고쳤더니 합계가 어긋났다). 지난 달
/// 기록과 직접 적은 금액은 그대로 둔다. % 항목은 번 돈이 늘면 더 보내야 하니 안 따라간다.
Future<void> _saveItem(
    WidgetRef ref, BudgetItem item, Map<String, dynamic> v) async {
  try {
    await ref.saveRow('budget_items', v, id: item.id);
    if (v['percent'] != null || v['amount'] == null) return;
    await ref
        .read(supabaseProvider)
        .from('budget_spends')
        .update({'spent': v['amount']})
        .eq('item_id', item.id)
        .gte('month', _ymd(_thisMonth()))
        .isFilter('memo', null);
  } finally {
    invalidateMoney(ref);
  }
}

/// [month] — 보고 있는 달. 새 항목은 그 달부터 나간다(그 전 달 내역엔 안 끼어든다).
/// [resting] — «쉬는 항목»으로 바로 넣는다.
Future<void> editItem(BuildContext context, WidgetRef ref, MoneyPool pool,
    {BudgetItem? item, DateTime? month, bool resting = false}) {
  if (item != null && item.isInstallment) {
    return editInstallment(context, ref, pool, item: item);
  }
  final now = _thisMonth();
  final others = [
    for (final p in MoneyPool.values)
      if (p != pool) p.label,
  ];
  // 묶음은 갈래 순서대로. 내가 지어 쓰던 묶음도 제 갈래 안에 낀다.
  final mine = {
    if (item != null) item.category,
    for (final i in ref.read(budgetItemsProvider).value ?? const <BudgetItem>[])
      if (i.pool == pool && !i.isInstallment) i.category,
  }..removeAll(others);
  final groups = {
    for (final k in MoneyKind.values) ...{
      ...k.groups.where((g) => g != k.rest),
      ...mine.where((g) => g != k.rest && MoneyKind.ofGroup(g) == k),
      k.rest,
    },
    ...others,
  }.toList();
  return editBuiltinRecord(
    context,
    ref,
    moneyItemSpec(
      title: resting ? '쉬는 항목' : '항목',
      accent: pool.color,
      groups: groups,
      groupLabels: {
        for (final g in groups)
          g: others.contains(g)
              ? '$g으로 보내기'
              : '${MoneyKind.groupLabel(g)} (${MoneyKind.ofGroup(g).label})',
      },
    ),
    id: item?.id,
    initial: item == null
        ? {'category': '생활비'}
        : {
            'name': item.name,
            'category': item.category,
            'amount': item.percent == null ? item.amount : null,
            'percent': _plain(item.percent),
            'place': item.place,
            'pay_day': item.payDay,
            'memo': item.memo,
          },
    fixed: item != null
        ? const {}
        : {
            'sort_order': _nextOrder(ref, pool),
            // 앞날을 보며 넣어도 이번 달부터 — 넣자마자 «시작 전»으로 숨지 않게.
            'start_month': _ymd(month != null && month.isBefore(now)
                ? DateTime(month.year, month.month)
                : now),
            'pool': pool.name,
            if (resting) 'active': false,
          },
    prepare: (v) async {
      _toInt(v, 'pay_day', 1, 31);
      if (item == null) return v;
      return _withNulls(v, ['percent', 'place', 'pay_day', 'memo']);
    },
    save: item == null ? null : (v) => _saveItem(ref, item, v),
  );
}

/// [again] — 끝난 할부를 이번 달부터 새로(끝난 기록은 그대로 남는다).
/// [finished] — 이미 끝난 할부를 적어 둔다. 첫 달을 미리 채우지 않는다.
Future<void> editInstallment(
    BuildContext context, WidgetRef ref, MoneyPool pool,
    {BudgetItem? item, BudgetItem? again, bool finished = false}) {
  final from = item ?? again;
  return editBuiltinRecord(
    context,
    ref,
    moneyInstallmentSpec(
        title: finished ? '끝난 할부' : '할부', accent: pool.color),
    id: item?.id,
    initial: {
      if (from != null) ...{
        'name': from.name,
        'amount': from.amount,
        'months': from.months,
        'pay_day': from.payDay,
      },
      if (item != null) ...{
        'start_month': _ymd(item.startMonth!),
        'total': item.total,
        'memo': item.memo,
      } else if (!finished)
        'start_month': _ymd(_thisMonth()),
    },
    fixed: item != null
        ? const {}
        : {
            'category': kInstallmentGroup,
            'sort_order': _nextOrder(ref, pool),
            'pool': pool.name,
          },
    prepare: (v) async {
      _toInt(v, 'pay_day', 1, 31);
      _toInt(v, 'months', 1, 600);
      // 회차는 달 단위라 첫 달은 늘 1일로 못박는다.
      v['start_month'] = '${(v['start_month'] as String).substring(0, 7)}-01';
      if (item == null) return v;
      return _withNulls(v, ['total', 'pay_day', 'memo']);
    },
    save: item == null ? null : (v) => _saveItem(ref, item, v),
  );
}

/// 보낸 돈이 정한 돈과 다를 때 직접 적는다. 적으면 확인까지 된 것.
Future<double?> askSpent(
    BuildContext context, PoolLine line, Color accent) async {
  final v = await showRecordForm(
    context,
    title: line.item.name,
    accent: accent,
    fields: const [
      FieldSpec(
          key: 'spent',
          label: '실제로 보낸 돈',
          type: FieldType.money,
          required: true),
    ],
    initial: {'spent': line.spent ?? line.planned},
  );
  return (v?['spent'] as num?)?.toDouble();
}

/// 그 달 그 항목의 확인. [spent] 가 null 이면 확인을 지운다.
/// 화면을 떠나도 저장은 끝나야 해서 ref 대신 [sb] 를 받는다.
Future<void> saveSpent(
    SupabaseClient sb, BudgetItem item, DateTime month, double? spent,
    {bool byHand = false}) async {
  if (spent == null) {
    await sb
        .from('budget_spends')
        .delete()
        .eq('item_id', item.id)
        .eq('month', _ymd(month));
    return;
  }
  await sb.from('budget_spends').upsert({
    'user_id': sb.auth.currentUser!.id,
    'item_id': item.id,
    'month': _ymd(month),
    'spent': spent,
    'memo': byHand ? BudgetSpend.byHandMemo : null,
  }, onConflict: 'user_id,item_id,month');
}

/// 표 안에서 바로 바꾸는 것들 — 실패하면 알리고, 화면을 다시 읽는다.
Future<void> _change(BuildContext context, WidgetRef ref,
    Future<void> Function(SupabaseClient sb) run,
    [String what = '저장']) async {
  try {
    await run(ref.read(supabaseProvider));
  } catch (e) {
    if (context.mounted) showSaveError(context, e, what);
  }
  invalidateMoney(ref);
}

/// 쉬기. 쉬는 항목은 보낸 돈에도 없어야 해서 이 달 확인도 같이 지운다(2027-01-02
/// «쉬기를 눌렀는데 그것도 보낸돈에 포함되는거 같은데»). 지난 달 기록은 남는다.
Future<void> restItem(BuildContext context, WidgetRef ref, BudgetItem item) =>
    _change(context, ref, (sb) async {
      await sb
          .from('budget_items')
          .update({'active': false}).eq('id', item.id);
      await sb
          .from('budget_spends')
          .delete()
          .eq('item_id', item.id)
          .gte('month', _ymd(_thisMonth()));
    });

Future<void> wakeItem(BuildContext context, WidgetRef ref, BudgetItem item) =>
    _change(
        context,
        ref,
        (sb) =>
            sb.from('budget_items').update({'active': true}).eq('id', item.id));

/// 고정비, 변동비, 저축과 투자 사이로 옮기기 — 옮긴 갈래의 «기타» 묶음으로 간다.
Future<void> moveItem(
        BuildContext context, WidgetRef ref, BudgetItem item, MoneyKind to) =>
    _change(
        context,
        ref,
        (sb) => sb
            .from('budget_items')
            .update({'category': to.rest}).eq('id', item.id));

Future<void> deleteItem(
    BuildContext context, WidgetRef ref, BudgetItem item) async {
  final months = (ref.read(budgetSpendsProvider).value ?? const [])
      .where((s) => s.itemId == item.id)
      .length;
  try {
    await deleteBuiltinRecord(
        context,
        ref,
        moneyItemSpec(accent: item.pool.color, groups: const []),
        item.id,
        name: noDot(item.name),
        note: months == 0 ? null : '확인한 기록 $months달치도 같이 지워집니다.');
  } catch (e) {
    if (context.mounted) showSaveError(context, e, '삭제');
  }
}

void showSaveError(BuildContext context, Object e, [String what = '저장']) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('$what 실패: $e'), backgroundColor: AppColors.rose));
