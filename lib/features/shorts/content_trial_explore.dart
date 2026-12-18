import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/data/data_providers.dart';
import '../../core/data/swr_client.dart';
import '../../core/format/formatters.dart';
import '../../core/supabase/supabase_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/module_page.dart';
import '../../models/models.dart';

/// 콘텐츠 › 체험단 › 체험단 탐색.
///
/// 2026-12-10 사용자: «체험단 탐색 누르면 할 수 있는거 뿌려주고 선택선택해서 하게».
/// «다시 찾기» → upload_commands(explore) → 맥(trial_board.py)이 쇼핑몰 7곳 + 클립 사이트를 읽어 trial_finds 를 채운다.
/// 고르고 «신청» → upload_commands(apply, `사이트:id`) 한 줄씩 → 맥이 신청하고 칸 상태를 바꾼다.
/// 2026-12-15 사용자: «체험단 신청완료는 안 보이게», «안 보고싶은거 숨기기 버튼도». 신청완료는 빼고,
/// 숨긴 칸은 state '숨김'(실패·멈춤이던 칸은 '숨김:실패'처럼 원래 상태를 붙인다) — «숨김» 칩에서 되돌리면 원래 상태로.
/// 맥 탐색은 state 를 덮지 않아 다시 찾아도 숨어 있다.
/// 같은 날 «신청중도 빼줘 그리고 상태 선택할수있게» → 상태 칩. 기본 «신청 가능»(새로·멈춤·실패)만 보인다.
/// 같은 날 «카카오선물하기는 어차피 하루에 한 번 씩 돌면서 신청하는데 굳이 나올필요없겠다» → [_dailySites] 는 안 보인다.
/// 밤 10시 아이폰 자동(무신사·29CM)도 앱에서 못 고르니 같이 뺀다(«ㅇㅇ 빼줘»).
class TrialExploreView extends ConsumerStatefulWidget {
  final VoidCallback onBack;
  const TrialExploreView({super.key, required this.onBack});

  @override
  ConsumerState<TrialExploreView> createState() => _TrialExploreViewState();
}

/// 12/18 «배송형이 디폴트가 아니라 전체가 디폴트여야 하고 제일 앞으로».
const _kinds = ['전체', '배송형', '방문형', '구매형'];

/// 하루 한 번 저절로 신청하는 사이트(카카오 선물하기, 밤 10시 아이폰 자동) — 탐색 목록에 안 띄운다.
const _dailySites = {'kakao', 'musinsa', '29cm'};

/// 방문형은 서울만, 술집은 뺀다 — 12/16 «방문형에 술집 그리고 서울 제외 다 빼줘», 12/18 «체험단 방문형 서울만 나오도록».
/// 탐색하는 맥(trial_board.py)에서도 거르지만, 그 맥이 옛 코드로 돌면 서울 밖이 그대로 들어와서(12/16 519건) 앱에서도 거른다.
/// 서울오빠는 지역을 «강남», «왕십리/성수»처럼 동네 이름으로만 준다 — trial_board.py SEOUL_AREAS 와 같다.
const _seoulAreas = {
  '강남', '역삼', '선릉', '선정릉', '삼성', '청담', '신사', '압구정', '논현', '대치', '도곡', '개포', '서초', '교대',
  '방배', '반포', '양재', '사당', '이수', '당산', '영등포', '여의도', '문래', '목동', '신도림', '구로', '가산', '대림',
  '신림', '봉천', '서울대입구', '낙성대', '노량진', '동작', '흑석', '상도', '용산', '이태원', '한남', '해방촌', '삼각지',
  '마포', '공덕', '망원', '합정', '상수', '홍대', '연남', '신촌', '이대', '서대문', '연희', '은평', '불광', '연신내',
  '종로', '광화문', '익선', '서촌', '북촌', '혜화', '대학로', '을지로', '명동', '충무로', '동대문', 'DDP', '황학동',
  '신당', '왕십리', '성동', '성수', '한양대', '건대', '광진', '구의', '자양', '군자', '중랑', '상봉', '면목', '회기',
  '청량리', '성북', '성신여대', '안암', '수유', '미아', '강북', '도봉', '창동', '노원', '공릉', '상계', '잠실',
  '잠실새내', '송파', '방이', '문정', '가락', '석촌', '강동', '천호', '길동', '둔촌', '고덕', '암사', '마곡', '발산',
  '강서', '화곡', '등촌', '금천', '독산', '관악',
};
const _otherProvinces = [
  '경기', '인천', '부산', '대구', '대전', '광주', '울산', '세종', '강원', '충북', '충남', '충청',
  '전북', '전남', '전라', '경북', '경남', '경상', '제주',
];
final _barWords = RegExp(
    r'술집|주점|포차|호프|이자카야|혼술|와인|맥주|펍|하이볼|칵테일|위스키|사케|쏘주|노가리|막걸리|전통주|야시장|오뎅바|\b(?:bar|pub)\b',
    caseSensitive: false);

/// 지역 글이 서울인지 — «서울 마포구», «왕십리/성수»는 서울, «경기 고양», «부산 가락»(동네 이름이 겹쳐도)은 아니다.
bool isSeoulRegion(String? region) {
  final r = (region ?? '').trim();
  if (r.startsWith('서울')) return true;
  if (_otherProvinces.any(r.startsWith)) return false;
  return r.split(RegExp(r'[\s/]+')).any(_seoulAreas.contains);
}

/// 탐색 목록에 띄울 칸인지 — 방문형은 서울이고 술집이 아닐 때만.
bool keepTrialFind(TrialFind f) =>
    f.kind != '방문형' ||
    (isSeoulRegion(f.region) && !_barWords.hasMatch('${f.title} ${f.offer ?? ''}'));

const _states = ['신청 가능', '새로', '멈춤', '실패', '신청 중', '신청완료', '건너뜀', '숨김'];

bool _inState(String st, String pick) => switch (pick) {
      '신청 가능' => const {'새로', '멈춤', '실패'}.contains(st),
      '신청 중' => st == '신청 요청' || st == '신청 중',
      '숨김' => st.startsWith('숨김'),
      _ => st == pick,
    };

const _howLabel = {
  'auto': '맥이 바로 신청',
  'claude': 'Claude가 화면으로 신청',
  'iphone': '밤 10시 아이폰 자동',
};

const _stateColor = {
  '신청 요청': AppColors.gold,
  '신청 중': AppColors.gold,
  '신청완료': AppColors.primary,
  '건너뜀': AppColors.textSecondary,
  '멈춤': AppColors.rose,
  '실패': AppColors.rose,
};

class _TrialExploreViewState extends ConsumerState<TrialExploreView> {
  final Set<String> _picked = {};
  String _kind = '전체';
  String? _site; // null = 전체
  bool _sending = false;
  bool _autoAsked = false;
  String _state = '신청 가능';
  final Map<String, String> _moved = {}; // 숨기기·되돌리기 누른 칸 — 다시 읽을 때까지 먼저 반영
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    // 진행 중인 탐색·신청이 있으면 5초마다 다시 읽는다
    _poll = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted) return;
      final scan = ref.read(trialScanProvider).asData?.value;
      final finds = ref.read(trialFindsProvider).asData?.value ?? const [];
      final scanning = scan != null && const {'대기', '실행 중'}.contains(scan['status']);
      if (scanning || finds.any((f) => f.busy)) {
        SwrClient.expire(const ['trial_finds']); // 맥이 고치는 표 — 앱 전체 다시 읽기 없이
        ref.invalidate(trialScanProvider);
        ref.invalidate(trialFindsProvider);
      }
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  bool _scanning(Map<String, dynamic>? scan) =>
      scan != null && const {'대기', '실행 중'}.contains(scan['status']);

  Future<void> _scan() async {
    final sb = ref.read(supabaseProvider);
    try {
      await sb
          .from('upload_commands')
          .insert({'channel_key': '체험단', 'action': 'explore', 'ref': 'all'});
    } catch (e) {
      _toast('탐색 요청을 못 보냈어요: $e');
    }
    ref.invalidate(trialScanProvider);
  }

  Future<void> _apply(List<TrialFind> picks) async {
    if (picks.isEmpty) return;
    final claude = picks.where((f) => f.how == 'claude').length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('${picks.length}개 신청할까요?'),
        content: Text([
          for (final f in picks.take(8)) '· [${f.siteName}] ${f.title}',
          if (picks.length > 8) '… 외 ${picks.length - 8}개',
          '',
          '맥이 «체험단» 브라우저 프로필로 하나씩 신청해요.',
          if (claude > 0) '클립 사이트 $claude개는 Claude가 화면을 보며 신청해요(몇 분씩 걸려요).',
          '이름·주소를 새로 넣어야 하거나 광고 동의가 필수면 «멈춤»으로 남겨요.',
        ].join('\n')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('신청')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _sending = true);
    final sb = ref.read(supabaseProvider);
    try {
      await sb.from('upload_commands').insert([
        for (final f in picks)
          {
            'channel_key': '체험단',
            'action': 'apply',
            'ref': f.ref,
            'title': f.title,
          }
      ]);
      await sb
          .from('trial_finds')
          .update({'state': '신청 요청', 'result': null})
          .inFilter('id', picks.map((f) => f.id).toList());
      _picked.clear();
      _toast('${picks.length}개 신청을 맥에 보냈어요. 1분 안에 시작해요.');
    } catch (e) {
      _toast('신청 요청을 못 보냈어요: $e');
    }
    if (mounted) setState(() => _sending = false);
    ref.invalidate(trialFindsProvider);
  }

  Future<void> _setHidden(List<TrialFind> fs, bool hide) async {
    if (fs.isEmpty) return;
    String to(TrialFind f) {
      final cur = _moved[f.id] ?? f.state;
      if (hide) return cur == '새로' ? '숨김' : '숨김:$cur';
      return cur.startsWith('숨김:') ? cur.substring(3) : '새로';
    }
    final ids = fs.map((f) => f.id).toList();
    final byState = <String, List<String>>{};
    for (final f in fs) {
      (byState[to(f)] ??= []).add(f.id);
    }
    setState(() {
      for (final e in byState.entries) {
        for (final id in e.value) {
          _moved[id] = e.key;
          _picked.remove(id);
        }
      }
    });
    try {
      final sb = ref.read(supabaseProvider);
      for (final e in byState.entries) {
        await sb.from('trial_finds').update({'state': e.key}).inFilter('id', e.value);
      }
      ref.invalidate(trialFindsProvider);
      await ref.read(trialFindsProvider.future);
    } catch (e) {
      _toast(hide ? '숨기지 못했어요: $e' : '되돌리지 못했어요: $e');
    }
    if (mounted) setState(() => ids.forEach(_moved.remove));
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  @override
  Widget build(BuildContext context) {
    final scanAsync = ref.watch(trialScanProvider);
    final scan = scanAsync.asData?.value;
    final scanning = _scanning(scan);
    return ref.watch(trialFindsProvider).when(
          loading: AsyncStatus.loading,
          error: AsyncStatus.error,
          data: (rows) {
            final all =
                rows.where((f) => !_dailySites.contains(f.site) && keepTrialFind(f)).toList();
            // 처음 열었는데 목록이 없거나 오래됐으면(1시간) 저절로 한 번 찾는다
            final last = all
                .map((f) => f.scanAt)
                .whereType<DateTime>()
                .fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
            if (!_autoAsked && !scanAsync.isLoading) {
              _autoAsked = true;
              if (!scanning &&
                  (last == null || DateTime.now().difference(last.toLocal()).inMinutes > 60)) {
                WidgetsBinding.instance.addPostFrameCallback((_) => _scan());
              }
            }
            String st(TrialFind f) => _moved[f.id] ?? f.state;
            final counts = {
              for (final s in _states) s: all.where((f) => _inState(st(f), s)).length
            };
            final state = _state = counts[_state]! > 0 ? _state : '신청 가능'; // 고른 상태가 비면 기본으로
            final showHidden = state == '숨김';
            final base = all.where((f) => _inState(st(f), state)).toList();
            // 고른 종류가 비면 전체로 — 12/16 «800개 있다고 하는데 나오는게 없는데»(배송형 0)
            if (_kind != '전체' && !base.any((f) => f.kind == _kind)) _kind = '전체';
            final byKind = _kind == '전체'
                ? base
                : base.where((f) => (f.kind ?? '') == _kind).toList();
            final sites = <String, int>{};
            for (final f in byKind) {
              sites[f.siteName] = (sites[f.siteName] ?? 0) + 1;
            }
            final list = _site == null
                ? byKind
                : byKind.where((f) => f.siteName == _site).toList();
            final picks = all.where((f) => _picked.contains(f.id) && f.selectable).toList();
            final selectable = list.where((f) => f.selectable).toList();

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  TextButton.icon(
                    onPressed: widget.onBack,
                    icon: const Icon(Icons.arrow_back_rounded, size: 16),
                    label: const Text('내 체험단'),
                  ),
                  const Spacer(),
                  OutlinedButton.icon(
                    onPressed: scanning ? null : _scan,
                    icon: scanning
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.travel_explore_rounded, size: 16),
                    label: Text(scanning ? '찾는 중…' : '다시 찾기'),
                  ),
                ]),
                const Gap(6),
                _ScanLine(scan: scan, last: last, total: all.length),
                const Gap(14),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final s in _states)
                    if (s == '신청 가능' || counts[s]! > 0)
                      ChoicePill(
                        label: '$s ${counts[s]}',
                        color: AppColors.primary,
                        selected: state == s,
                        onTap: () => setState(() {
                          _state = s;
                          _site = null;
                        }),
                      ),
                ]),
                const Gap(8),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final k in _kinds)
                    ChoicePill(
                      label: k == '전체'
                          ? '전체 ${base.length}'
                          : '$k ${base.where((f) => f.kind == k).length}',
                      color: AppColors.gold,
                      selected: _kind == k,
                      onTap: () => setState(() {
                        _kind = k;
                        _site = null;
                      }),
                    ),
                ]),
                const Gap(8),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  ChoicePill(
                      label: '모든 사이트',
                      color: AppColors.sky,
                      selected: _site == null,
                      onTap: () => setState(() => _site = null)),
                  for (final e in (sites.entries.toList()
                    ..sort((a, b) => b.value.compareTo(a.value))))
                    ChoicePill(
                        label: '${e.key} ${e.value}',
                        color: AppColors.sky,
                        selected: _site == e.key,
                        onTap: () => setState(() => _site = e.key)),
                ]),
                const Gap(12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: showHidden
                      ? [
                          TextButton(
                              onPressed: () => _setHidden(list, false),
                              child: const Text('보이는 것 모두 되돌리기')),
                        ]
                      : [
                          FilledButton.icon(
                            onPressed: picks.isEmpty || _sending ? null : () => _apply(picks),
                            icon: const Icon(Icons.send_rounded, size: 16),
                            label: Text(picks.isEmpty ? '골라서 신청' : '${picks.length}개 신청'),
                          ),
                          if (selectable.isNotEmpty)
                            TextButton(
                              onPressed: () => setState(() {
                                final allOn = selectable.every((f) => _picked.contains(f.id));
                                for (final f in selectable) {
                                  allOn ? _picked.remove(f.id) : _picked.add(f.id);
                                }
                              }),
                              child: Text(selectable.every((f) => _picked.contains(f.id))
                                  ? '보이는 것 모두 빼기'
                                  : '보이는 것 모두 고르기'),
                            ),
                          if (_picked.isNotEmpty)
                            TextButton(
                                onPressed: () => setState(_picked.clear),
                                child: const Text('고른 것 비우기')),
                          if (picks.isNotEmpty)
                            TextButton.icon(
                              onPressed: () => _setHidden(picks, true),
                              icon: const Icon(Icons.visibility_off_rounded, size: 16),
                              label: Text('${picks.length}개 숨기기'),
                            ),
                        ],
                ),
                const Gap(12),
                if (list.isEmpty)
                  EmptyState(
                      icon: Icons.inbox_rounded,
                      message: scanning
                          ? '사이트를 읽는 중이에요(5~10분).\n다 읽으면 여기에 떠요.'
                          : all.isEmpty
                              ? '아직 찾은 게 없어요.\n«다시 찾기»를 눌러 주세요.'
                              : '이 조건에 맞는 체험단이 없어요.')
                else
                  ResponsiveGrid(minTileWidth: 320, children: [
                    for (final f in list)
                      _FindCard(
                        f,
                        picked: _picked.contains(f.id),
                        hidden: showHidden,
                        onHide: f.busy ? null : () => _setHidden([f], !showHidden),
                        onTap: !showHidden && f.selectable
                            ? () => setState(() => _picked.contains(f.id)
                                ? _picked.remove(f.id)
                                : _picked.add(f.id))
                            : null,
                      ),
                  ]),
              ],
            );
          },
        );
  }
}

class _ScanLine extends StatelessWidget {
  final Map<String, dynamic>? scan;
  final DateTime? last;
  final int total;
  const _ScanLine({required this.scan, required this.last, required this.total});

  @override
  Widget build(BuildContext context) {
    final st = scan?['status'] as String?;
    String text;
    Color color = AppColors.textFaint;
    if (st == '대기') {
      text = '맥에 탐색을 보냈어요. 1분 안에 시작해요.';
      color = AppColors.gold;
    } else if (st == '실행 중') {
      text = '쇼핑몰 7곳과 클립 사이트를 읽는 중이에요(5~10분).';
      color = AppColors.gold;
    } else if (st == '실패') {
      text = '탐색이 멈췄어요: ${(scan?['result'] as String? ?? '').split('\n').first}';
      color = AppColors.rose;
    } else if (last != null) {
      final l = last!.toLocal();
      text = '${Dates.md(l)} ${l.hour}:${l.minute.toString().padLeft(2, '0')} 찾음 · $total건';
      final r = scan?['result'] as String?;
      if (r != null && r.contains('못 읽음')) {
        text += '\n${r.substring(r.indexOf('못 읽음'))}';
      }
    } else {
      text = '아직 찾은 적이 없어요.';
    }
    return Text(text,
        style: TextStyle(color: color, fontSize: AppFont.caption, height: 1.45));
  }
}

class _FindCard extends StatelessWidget {
  final TrialFind f;
  final bool picked;
  final bool hidden; // «숨김» 칩에서 보는 칸
  final VoidCallback? onHide;
  final VoidCallback? onTap;
  const _FindCard(this.f, {required this.picked, this.hidden = false, this.onHide, this.onTap});

  @override
  Widget build(BuildContext context) {
    final left = f.daysLeft;
    final stColor = _stateColor[f.state];
    final accent = picked ? AppColors.primary : (stColor ?? AppColors.border);
    final facts = [
      if (f.deadline != null)
        '신청 마감 ${Dates.md(f.deadline!)}${left == null ? '' : left <= 0 ? ' (오늘)' : ' (D-$left)'}',
      if (f.quota != null)
        f.applicants != null ? '신청 ${f.applicants}/${f.quota}명' : '${f.quota}명 모집',
      if ((f.region ?? '').isNotEmpty) f.region!,
    ];
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: GlassCard(
        accent: accent,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                child: Wrap(spacing: 6, runSpacing: 6, children: [
                  Pill(f.siteName, color: AppColors.sky),
                  if ((f.kind ?? '').isNotEmpty)
                    Pill(f.kind!,
                        color: f.kind == '구매형' ? AppColors.rose : AppColors.textSecondary),
                  if ((f.channel ?? '').isNotEmpty)
                    Pill(f.channel!, color: AppColors.violet),
                  if (f.state != '새로' && !f.state.startsWith('숨김'))
                    Pill(f.state, color: stColor ?? AppColors.textSecondary),
                ]),
              ),
              if (f.selectable && !hidden)
                Icon(
                    picked
                        ? Icons.check_box_rounded
                        : Icons.check_box_outline_blank_rounded,
                    color: picked ? AppColors.primary : AppColors.textFaint),
            ]),
            const Gap(8),
            Text(f.title,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: AppFont.body, fontWeight: FontWeight.w800)),
            if ((f.offer ?? '').isNotEmpty || f.price != null) ...[
              const Gap(4),
              Text(
                  [
                    if ((f.offer ?? '').isNotEmpty) f.offer!,
                    if (f.price != null && f.price! > 0) '${Won.compact(f.price!.toDouble())}원',
                  ].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: AppColors.textSecondary, fontSize: AppFont.caption, height: 1.45)),
            ],
            if (facts.isNotEmpty) ...[
              const Gap(6),
              Text(facts.join(' · '),
                  style: TextStyle(
                      fontSize: AppFont.label,
                      fontWeight: FontWeight.w600,
                      color: left != null && left <= 0 ? AppColors.rose : null)),
            ],
            if ((f.note ?? '').isNotEmpty) ...[
              const Gap(6),
              Text(f.note!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: AppColors.gold, fontSize: AppFont.caption, height: 1.45)),
            ],
            if ((f.result ?? '').isNotEmpty && f.state != '새로') ...[
              const Gap(6),
              Text(f.result!,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      color: stColor ?? AppColors.textFaint,
                      fontSize: AppFont.caption,
                      height: 1.45)),
            ],
            const Gap(6),
            Row(children: [
              Text(_howLabel[f.how] ?? '',
                  style: const TextStyle(color: AppColors.textFaint, fontSize: AppFont.micro)),
              const Spacer(),
              if (onHide != null)
                TextButton.icon(
                  style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      visualDensity: VisualDensity.compact,
                      foregroundColor: AppColors.textSecondary),
                  onPressed: onHide,
                  icon: Icon(hidden ? Icons.visibility_rounded : Icons.visibility_off_rounded,
                      size: 14),
                  label: Text(hidden ? '되돌리기' : '숨기기'),
                ),
              if ((f.url ?? '').isNotEmpty)
                TextButton.icon(
                  style: TextButton.styleFrom(
                      padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                  onPressed: () => launchUrl(Uri.parse(f.url!),
                      mode: LaunchMode.externalApplication, webOnlyWindowName: '_blank'),
                  icon: const Icon(Icons.open_in_new_rounded, size: 14),
                  label: const Text('보기'),
                ),
            ]),
          ],
        ),
      ),
    );
  }
}
