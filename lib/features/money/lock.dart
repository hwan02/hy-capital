// 돈 관리 잠금 — 비밀번호(숫자)를 걸면 이 메뉴 전체를 연다/닫는다.
//
// RLS 가 막는 건 «남의 계정»이고, 잠금이 막는 건 «로그인된 화면을 옆에서 보는 것»이다.
// 그래서 해제는 세션 한정(새로고침하면 다시 잠긴다)이고, 원문은 어디에도 안 남긴다 —
// sha256(salt + pin) 만 salary_lock 표(0047)에 둔다.
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';

import '../../core/data/data_providers.dart';
import '../../core/edit/plain_controller.dart';
import '../../core/supabase/supabase_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import 'money_look.dart';

String _hashPin(String pin, String salt) =>
    sha256.convert(utf8.encode('$salt|$pin')).toString();

String _newSalt() {
  final r = Random.secure();
  return base64Url.encode(List<int>.generate(16, (_) => r.nextInt(256)));
}

const _onGold = Color(0xFF1B1400);

/// 비밀번호를 넣는 칸.
class MoneyLockGate extends ConsumerStatefulWidget {
  final String hash;
  final String salt;
  const MoneyLockGate({super.key, required this.hash, required this.salt});

  @override
  ConsumerState<MoneyLockGate> createState() => _MoneyLockGateState();
}

class _MoneyLockGateState extends ConsumerState<MoneyLockGate> {
  final _c = PlainController();
  String? _err;
  int _tries = 0;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _try() {
    if (_hashPin(_c.text.trim(), widget.salt) == widget.hash) {
      ref.read(moneyUnlockedProvider.notifier).set(true);
      return;
    }
    setState(() {
      _tries++;
      _err = '비밀번호가 다릅니다 ($_tries번째)';
      _c.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 40),
      child: Center(
        child: SizedBox(
          width: 360,
          child: GlassCard(
            child: Column(
              children: [
                Container(
                  height: 56,
                  width: 56,
                  decoration: BoxDecoration(
                    color: kMoneyColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child:
                      const Icon(Icons.lock_rounded, color: kMoneyColor, size: 28),
                ),
                const Gap(16),
                const Text('잠긴 화면입니다',
                    style: TextStyle(
                        fontSize: AppFont.section, fontWeight: FontWeight.w900)),
                const Gap(20),
                TextField(
                  controller: _c,
                  autofocus: true,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  textAlign: TextAlign.center,
                  onSubmitted: (_) => _try(),
                  style: const TextStyle(
                      fontSize: AppFont.display,
                      letterSpacing: 8,
                      fontWeight: FontWeight.w800),
                  decoration: const InputDecoration(hintText: '비밀번호'),
                ),
                if (_err != null) ...[
                  const Gap(10),
                  Text(_err!,
                      style: const TextStyle(
                          color: AppColors.rose,
                          fontSize: AppFont.body,
                          fontWeight: FontWeight.w700)),
                ],
                const Gap(16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: kMoneyColor,
                        foregroundColor: _onGold,
                        padding: const EdgeInsets.symmetric(vertical: 14)),
                    onPressed: _try,
                    child: const Text('열기'),
                  ),
                ),
                const Gap(12),
                const Text('잊었으면 Supabase 의 salary_lock 행을 지우세요',
                    textAlign: TextAlign.center, style: kFaint),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 머리 오른쪽 — 금액 가리기 눈과 잠금 메뉴.
class MoneyHeaderActions extends ConsumerWidget {
  const MoneyHeaderActions({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final masked = ref.watch(moneyMaskedProvider);
    final hasLock = ref.watch(moneyLockProvider).value != null;
    final lockColor = hasLock ? kMoneyColor : AppColors.textSecondary;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      IconButton(
        tooltip: masked ? '금액 보기' : '금액 가리기',
        onPressed: () => ref.read(moneyMaskedProvider.notifier).toggle(),
        icon: Icon(
            masked ? Icons.visibility_off_rounded : Icons.visibility_rounded,
            size: 20,
            color: masked ? kMoneyColor : AppColors.textFaint),
      ),
      // 아이콘만 두니 어디서 비밀번호를 거는지 못 찾았다 — 글자를 붙인다.
      // (PopupMenuButton 은 icon 과 child 를 동시에 못 준다)
      PopupMenuButton<String>(
        tooltip: '잠금',
        color: AppColors.surfaceAlt,
        onSelected: (v) {
          switch (v) {
            case 'set':
              _setPin(context, ref);
            case 'clear':
              _clearPin(context, ref);
            case 'lock':
              ref.read(moneyUnlockedProvider.notifier).set(false);
          }
        },
        itemBuilder: (_) => [
          PopupMenuItem(
              value: 'set', child: Text(hasLock ? '비밀번호 바꾸기' : '비밀번호 걸기')),
          if (hasLock) ...[
            const PopupMenuItem(value: 'lock', child: Text('지금 잠그기')),
            const PopupMenuItem(value: 'clear', child: Text('잠금 없애기')),
          ],
        ],
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.border),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(hasLock ? Icons.lock_rounded : Icons.lock_open_rounded,
                size: 14, color: lockColor),
            const Gap(5),
            Text('잠금',
                style: TextStyle(
                    fontSize: AppFont.label,
                    fontWeight: FontWeight.w700,
                    color: lockColor)),
          ]),
        ),
      ),
    ]);
  }
}

void _say(BuildContext context, String text, {bool bad = false}) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(text), backgroundColor: bad ? AppColors.rose : null),
  );
}

Future<void> _setPin(BuildContext context, WidgetRef ref) async {
  final pin = await showDialog<String>(
      context: context, builder: (_) => const _PinDialog());
  if (pin == null || !context.mounted) return;

  final sb = ref.read(supabaseProvider);
  final salt = _newSalt();
  try {
    await sb.from('salary_lock').upsert({
      'user_id': sb.auth.currentUser!.id,
      'salt': salt,
      'pin_hash': _hashPin(pin, salt),
    }, onConflict: 'user_id');
  } catch (e) {
    if (context.mounted) _say(context, '저장 실패: $e', bad: true);
    return;
  }
  // 방금 건 사람은 이미 화면 안에 있다 — 바로 쫓아내지 않는다.
  ref.read(moneyUnlockedProvider.notifier).set(true);
  ref.invalidate(moneyLockProvider);
  if (context.mounted) _say(context, '잠갔습니다. 새로고침하면 비밀번호를 묻습니다.');
}

/// 새 비밀번호를 두 번 받아 돌려준다. 틀리면 창 안에서 바로 말한다.
class _PinDialog extends StatefulWidget {
  const _PinDialog();

  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  final _a = PlainController(), _b = PlainController();
  String? _errA, _errB;

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  void _ok() {
    final pin = _a.text.trim();
    setState(() {
      _errA = pin.length < 4 ? '4자리 이상 넣어주세요' : null;
      _errB = pin == _b.text.trim() ? null : '두 번 넣은 값이 다릅니다';
    });
    if (_errA == null && _errB == null) Navigator.pop(context, pin);
  }

  Widget _field(PlainController c, String label, String? err,
          {bool focus = false}) =>
      TextField(
        controller: c,
        obscureText: true,
        autofocus: focus,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        onSubmitted: (_) => focus ? FocusScope.of(context).nextFocus() : _ok(),
        decoration: InputDecoration(labelText: label, errorText: err),
      );

  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: AppColors.surface,
        title:
            const Text('비밀번호 설정', style: TextStyle(fontSize: AppFont.section)),
        content: SizedBox(
          width: 340,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Gap(4),
            _field(_a, '새 비밀번호 (숫자 4자리 이상)', _errA, focus: true),
            const Gap(12),
            _field(_b, '한 번 더', _errB),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('취소')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: kMoneyColor, foregroundColor: _onGold),
            onPressed: _ok,
            child: const Text('설정'),
          ),
        ],
      );
}

Future<void> _clearPin(BuildContext context, WidgetRef ref) async {
  final sb = ref.read(supabaseProvider);
  try {
    await sb.from('salary_lock').delete().eq('user_id', sb.auth.currentUser!.id);
  } catch (e) {
    if (context.mounted) _say(context, '저장 실패: $e', bad: true);
    return;
  }
  ref.invalidate(moneyLockProvider);
}
