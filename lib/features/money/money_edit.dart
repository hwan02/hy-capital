// 돈 관리 — 넣기·고치기·쉬기·삭제. 폼 모양은 builtin_specs.dart 의 money*Spec.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import '../../core/data/data_providers.dart';
import '../../core/edit/builtin_crud.dart';
import '../../core/edit/builtin_specs.dart';
import '../../core/edit/field_spec.dart';
import '../../core/edit/record_form.dart';
import '../../core/supabase/supabase_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../models/models.dart';
import 'money_look.dart';
import 'money_math.dart';

String _ymd(DateTime d) => d.toIso8601String().substring(0, 10);

/// 0107 을 돌렸나. 안 돌렸으면 새 칸(pool·place·percent·parent_id)을 보내지 않는다.
bool _full(WidgetRef ref) => ref.read(moneyPoolsReadyProvider).value ?? false;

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

/// 그 달 들어온 돈. 이 달 줄이 없으면 새로 만들고, 지난 값을 미리 채워 둔다.
Future<void> editIncome(BuildContext context, WidgetRef ref, PoolMonth p) {
  final row = p.row;
  final salary = p.pool == MoneyPool.me;
  return editBuiltinRecord(
    context,
    ref,
    moneyIncomeSpec(
        title: '${p.month.month}월 ${p.pool.label}',
        accent: p.pool.color,
        salary: salary),
    id: row?.id,
    initial: {
      'net': (row?.net ?? 0) > 0 ? row!.net : (p.income > 0 ? p.income : null),
      'gross': row?.gross,
      'paid_on': row?.paidOn == null ? null : _ymd(row!.paidOn!),
      'memo': row?.memo,
    },
    fixed: row != null
        ? const {}
        : {
            'month': _ymd(p.month),
            // 내 월급은 기본값이라 안 보낸다 — 0107 전에도 저장된다.
            if (!salary) 'pool': p.pool.name,
          },
    prepare: (v) async => row == null
        ? v
        : _withNulls(v, [if (salary) 'gross', 'paid_on', 'memo']),
  );
}

List<BudgetItem> _items(WidgetRef ref, MoneyPool pool) =>
    (ref.read(budgetItemsProvider).value ?? const [])
        .where((i) => i.pool == pool)
        .toList();

/// 새 항목은 그 주머니의 맨 끝에.
int _nextOrder(List<BudgetItem> mine) => mine.isEmpty
    ? 10
    : mine.map((i) => i.sortOrder).reduce((a, b) => a > b ? a : b) + 10;

/// [month] — 보고 있는 달. 새 항목은 그 달부터 나간다(그 전 달 내역엔 안 끼어든다).
Future<void> editItem(BuildContext context, WidgetRef ref, MoneyPool pool,
    {BudgetItem? item, DateTime? month}) {
  if (item != null && item.isInstallment) {
    return editInstallment(context, ref, pool, item: item);
  }
  final now = DateTime.now();
  final full = _full(ref);
  final mine = _items(ref, pool);
  final others = [
    if (full)
      for (final p in MoneyPool.values)
        if (p != pool) p.label,
  ];
  final used = {
    if (item != null) item.category,
    for (final i in mine)
      if (!i.isInstallment) i.category,
  };
  final groups = {
    ...used.where((g) => !others.contains(g)),
    ...kMoneyGroups,
    ...others,
  }.toList();
  return editBuiltinRecord(
    context,
    ref,
    moneyItemSpec(
      accent: pool.color,
      groups: groups,
      groupLabels: {for (final o in others) o: '$o으로 보내기'},
      full: full,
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
            'sort_order': _nextOrder(mine),
            // 앞날을 보며 넣어도 이번 달부터 — 넣자마자 «시작 전»으로 숨지 않게.
            'start_month': _ymd(month != null && month.isBefore(now)
                ? DateTime(month.year, month.month)
                : DateTime(now.year, now.month)),
            if (full) 'pool': pool.name,
          },
    prepare: (v) async {
      _toInt(v, 'pay_day', 1, 31);
      if (item == null) return v;
      return _withNulls(
          v, [if (full) ...['percent', 'place'], 'pay_day', 'memo']);
    },
  );
}

Future<void> editInstallment(
    BuildContext context, WidgetRef ref, MoneyPool pool,
    {BudgetItem? item}) {
  final full = _full(ref);
  final mine = _items(ref, pool);
  final hosts = [
    if (full)
      for (final i in mine)
        if (!i.isInstallment && (i.active || i.id == item?.parentId)) i,
  ];
  final now = DateTime.now();
  return editBuiltinRecord(
    context,
    ref,
    moneyInstallmentSpec(
      accent: pool.color,
      parents: hosts.isEmpty ? const [] : ['', for (final h in hosts) h.id],
      parentLabels: {'': '따로 나감', for (final h in hosts) h.id: h.name},
    ),
    id: item?.id,
    initial: item == null
        ? {'start_month': _ymd(DateTime(now.year, now.month)), 'parent_id': ''}
        : {
            'name': item.name,
            'amount': item.amount,
            'start_month': _ymd(item.startMonth!),
            'months': item.months,
            'total': item.total,
            'parent_id': item.parentId ?? '',
            'pay_day': item.payDay,
            'memo': item.memo,
          },
    fixed: item != null
        ? const {}
        : {
            'category': kInstallmentGroup,
            'sort_order': _nextOrder(mine),
            if (full) 'pool': pool.name,
          },
    prepare: (v) async {
      _toInt(v, 'pay_day', 1, 31);
      _toInt(v, 'months', 1, 600);
      // 회차는 달 단위라 첫 달은 늘 1일로 못박는다.
      v['start_month'] = '${(v['start_month'] as String).substring(0, 7)}-01';
      if (v['parent_id'] == '') v['parent_id'] = null;
      if (item == null) return v..removeWhere((_, x) => x == null);
      return _withNulls(v, ['total', 'pay_day', 'memo']);
    },
  );
}

/// 보낸 돈이 정한 돈과 다를 때 직접 적는다. 적으면 확인까지 된 것.
Future<double?> askSpent(BuildContext context, PoolLine line, Color accent) async {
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
Future<void> saveSpent(SupabaseClient sb, BudgetItem item, DateTime month,
    double? spent) async {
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
  }, onConflict: 'user_id,item_id,month');
}

Future<void> setItemActive(
    BuildContext context, WidgetRef ref, BudgetItem item, bool active) async {
  try {
    await ref
        .read(supabaseProvider)
        .from('budget_items')
        .update({'active': active}).eq('id', item.id);
  } catch (e) {
    if (context.mounted) showSaveError(context, e);
    return;
  }
  invalidateMoney(ref);
}

Future<void> deleteItem(BuildContext context, WidgetRef ref, BudgetItem item) =>
    deleteBuiltinRecord(
        context, ref, moneyItemSpec(accent: item.pool.color, groups: const []),
        item.id,
        name: item.name);

void showSaveError(BuildContext context, Object e) =>
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('저장 실패: $e'), backgroundColor: AppColors.rose));
