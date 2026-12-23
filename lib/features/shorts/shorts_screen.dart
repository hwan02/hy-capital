import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:gap/gap.dart';

import '../../core/data/data_providers.dart';
import '../../core/data/swr_client.dart';
import '../../core/supabase/fresh_token.dart';
import '../../core/supabase/supabase_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/module_page.dart';
import 'content_blog.dart';
import 'content_campaigns.dart';
import 'content_coupang.dart';
import 'shorts_trend.dart';
import 'shorts_ypp.dart';

/// 콘텐츠 메뉴 색 하나 — 사이드 메뉴(modules.dart)·머리·세 탭이 같은 네이버 초록(12/09 «통일되게»).
const _contentC = Color(0xFF03C75A);

/// 탭마다 새로고침 요청 — 맥은 그 탭 원본만 다시 읽고(scripts/upload_board.py run_quick), 앱도 그 탭 표만 다시 읽는다.
/// 체험단은 시트 다시 읽기(requestCampaignSync). 2026-12-16 사용자: «컨텐츠 새로고침 누르면 전체가 다 새로고침되는거 같은데 해당 탭이 아니라??»
const _refreshKinds = ['quick:shorts', 'campaigns', 'quick:blog', 'quick:coupang'];

/// «콘텐츠» 메뉴(옛 Shorts) — Shorts · 체험단 · 블로그 · 쿠팡파트너스(12/10) 탭. 처음 열면 Shorts.
///
/// 2026-12-09 사용자: «shorts탭에 체험단이랑 shorts랑 블로그 각각 탭 하나씩 해서 볼 수 있게 해주고
/// 메뉴명을 그거 3개다 아우를 수 있는걸로». 주소는 /shorts 그대로(메뉴 숨김 설정·대시보드 링크).
/// Shorts 안의 롤모델·편성표·쿠팡 탭은 뺐다(12/09 «필요없어») — 표와 기록은 DB에 그대로.
class ShortsScreen extends ConsumerStatefulWidget {
  const ShortsScreen({super.key});

  @override
  ConsumerState<ShortsScreen> createState() => _ShortsScreenState();
}

class _ShortsScreenState extends ConsumerState<ShortsScreen> {
  int _section = 0; // 0=Shorts · 1=체험단 · 2=블로그 · 3=쿠팡파트너스

  // 맥에 보낸 «원본 다시 읽기» 요청. 끝나면 그 요청이 고친 표만 다시 읽는다([_reload]).
  // [_refreshKinds] · 'deep:coupang' · 'deep:pingpen' · 'deep:revenue' (deepItems)
  final Map<String, _Sync> _syncs = {};

  @override
  void initState() {
    super.initState();
    // 열 때 자동으로 맥에 요청하지 않는다 — 탭의 새로고침 버튼을 누를 때만(12/13 «매번 새롭게 하지말고»).
    _loadDeep();
  }

  @override
  void dispose() {
    for (final s in _syncs.values) {
      s.timer?.cancel();
    }
    super.dispose();
  }

  /// 항목별 마지막 «실제 상태 확인» — 진행 중이면 이어서 지켜보고, 끝났으면 시각·걸린 시간만 보인다.
  Future<void> _loadDeep() async {
    final last = await lastDeepChecks(ref.read(supabaseProvider));
    if (!mounted) return;
    for (final (key, _) in deepItems) {
      final r = last['deep:$key'];
      if (r == null || _syncs.containsKey('deep:$key')) continue;
      final created = DateTime.tryParse(r['created_at'] as String? ?? '')?.toLocal();
      final st = r['status'] as String? ?? '';
      final open = st == '대기' || st == '실행 중';
      if (open && created != null && DateTime.now().difference(created) < _deepLimit) {
        _watch('deep:$key', r['id'] as String, started: created);
        continue;
      }
      final s = _Sync(r['id'] as String?, started: created)
        ..state = open ? '실패' : st
        ..result = open ? '맥이 응답 없음' : (r['result'] as String? ?? '')
        ..doneAt = DateTime.tryParse(r['done_at'] as String? ?? '')?.toLocal();
      setState(() => _syncs['deep:$key'] = s);
    }
  }

  static const _deepLimit = Duration(minutes: 30);

  Future<void> _request(String kind) async {
    if (kind == 'quick:shorts') return _ytRefresh();
    final sb = ref.read(supabaseProvider);
    final id = kind == 'campaigns' ? await requestCampaignSync(sb) : await requestContentSync(sb, kind);
    if (mounted) _watch(kind, id);
  }

  /// Shorts «유튜브 채널» 새로고침 — 서버(api/yt-channels.js)가 유튜브 공개 페이지를 바로 읽어 표를 고친다. 맥을 거치지 않는다.
  /// 2026-12-20 사용자: «걍 유튜브 채널 들어가서 불러오면 되는거아냐?? 뭔 맥 프로그램까지 돌려야해??»
  /// 유효 Shorts 조회수(90일)만 로그인한 스튜디오에 있어 맥(scripts/ypp_shorts.py)이 따로 채운다.
  Future<void> _ytRefresh() async {
    const kind = 'quick:shorts';
    final sync = _Sync('api')..running = true;
    setState(() => _syncs[kind] = sync);
    try {
      final auth = ref.read(supabaseProvider).auth;
      final host = Uri.base.host;
      final url = host == 'hy-capital.vercel.app' || host.endsWith('.vercel.app')
          ? Uri.base.resolve('/api/yt-channels')
          : Uri.parse('https://hy-capital.vercel.app/api/yt-channels');
      Future<http.Response> post(String token) => http
          .post(url, headers: {'Authorization': 'Bearer $token'})
          .timeout(const Duration(seconds: 30));
      var r = await post(await freshAccessToken(auth));
      // 폰 시계가 어긋나면 앱은 만료를 모른다 — 서버가 401 을 주면 한 번만 새 토큰으로 다시.
      if (r.statusCode == 401) r = await post(await freshAccessToken(auth, force: true));
      final body = jsonDecode(r.body) as Map<String, dynamic>;
      if (r.statusCode != 200) throw body['error'] ?? 'HTTP ${r.statusCode}';
      final miss = [
        for (final c in (body['channels'] as List? ?? const []))
          if (c['ok'] != true) c['name'] as String,
      ];
      sync
        ..state = miss.isEmpty ? '완료' : '실패'
        ..result = miss.isEmpty ? '' : '못 읽은 채널 ${miss.join(', ')}';
    } catch (e) {
      sync
        ..state = '실패'
        ..result = '유튜브를 못 읽음 $e';
    }
    if (!mounted) return;
    setState(() {
      sync.running = false;
      sync.doneAt = DateTime.now();
    });
    _reload(kind);
  }

  /// 요청이 끝나면 맥이 고친 표만 다시 읽는다 — 다른 탭·다른 메뉴는 그대로.
  void _reload(String kind) {
    final tables = switch (kind) {
      'campaigns' => const ['campaigns'],
      'quick:shorts' => const ['upload_board', 'shorts_channels', 'shorts_stats'],
      _ when kind.startsWith('ypp:') => const ['shorts_channels', 'shorts_stats'],
      'quick:blog' => const ['upload_board', 'blog_stats'],
      'deep:revenue' => const ['upload_board', 'blog_revenue'],
      _ => const ['upload_board'], // 쿠팡 탭 · 쿠팡 조회수(coupang_stats 줄) · 핑펜 예약 목록
    };
    SwrClient.expire(tables);
    for (final t in tables) {
      switch (t) {
        case 'campaigns':
          ref.invalidate(campaignsProvider);
        case 'upload_board':
          ref.invalidate(uploadBoardProvider);
          ref.invalidate(uploadCommandsProvider);
        case 'shorts_channels':
          ref.invalidate(shortsProvider);
        case 'shorts_stats':
          ref.invalidate(shortsStatsProvider);
        case 'blog_stats':
          ref.invalidate(blogStatsProvider);
        case 'blog_revenue':
          ref.invalidate(blogRevenueProvider);
      }
    }
  }

  void _watch(String kind, String? id, {DateTime? started}) {
    final old = _syncs[kind];
    if (id != null && old?.id == id && old!.timer != null) return;
    old?.timer?.cancel();
    final sync = _Sync(id, started: started);
    if (id == null) {
      sync.state = '실패';
      sync.result = '맥에 요청을 못 보냄';
      setState(() => _syncs[kind] = sync);
      return;
    }
    // 조회수 칸(ypp:<채널>)은 맥이 스튜디오를 열어 읽는다 — 크롬 채널은 2분 넘게 걸린다
    final limit = kind.startsWith('deep') || kind.startsWith('ypp:') ? _deepLimit : const Duration(minutes: 2);
    // 빠른 새로고침은 몇 초면 끝나니 1초마다 본다(2026-12-20 «새로고침하면 왜캐 오래걸림»).
    final every = kind.startsWith('deep') || kind.startsWith('ypp:') ? const Duration(seconds: 2) : const Duration(seconds: 1);
    sync.timer = Timer.periodic(every, (t) async {
      if (!mounted) return t.cancel();
      if (sync.polling) return;
      sync.polling = true;
      try {
        final r = await ref
            .read(supabaseProvider)
            .from('upload_commands')
            .select('status,result')
            .eq('id', id)
            .single();
        if (!mounted || sync.timer != t) return t.cancel();
        final st = r['status'] as String? ?? '';
        setState(() {
          sync.state = st;
          sync.result = r['result'] as String? ?? '';
        });
        if (st == '완료' || st == '실패') {
          t.cancel();
          sync.timer = null;
          sync.doneAt = DateTime.now();
          _reload(kind);
        }
      } catch (_) {
      } finally {
        sync.polling = false;
      }
      if (DateTime.now().difference(sync.started) > limit && t.isActive) {
        t.cancel();
        sync.timer = null;
        if (mounted) {
          setState(() {
            sync.state = '실패';
            sync.result = '맥이 응답 없음(꺼져 있거나 잠듦) — 마지막으로 올린 현황';
          });
        }
      }
    });
    setState(() => _syncs[kind] = sync);
  }

  /// 탭마다 같은 새로고침 버튼 — 누르면 맥이 그 탭 원본만 다시 읽어 온다([_refreshKinds]).
  /// 12/13 «유튜브 채널 옆에 리셋 버튼 하나 … 다른 탭들도 동일하게 그거 누르면 가져오게».
  Widget _refreshButton() {
    final kind = _refreshKinds[_section];
    final q = _syncs[kind];
    final busy = q?.timer != null || q?.running == true;
    final done = q?.doneAt;
    return Tooltip(
      message: done == null ? '최신 정보 가져오기' : '마지막 ${_hm(done)}',
      child: TextButton.icon(
        onPressed: busy ? null : () => _request(kind),
        icon: busy
            ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 1.6))
            : const Icon(Icons.refresh_rounded, size: 17),
        label: Text(busy ? '가져오는 중' : '새로고침', style: const TextStyle(fontSize: AppFont.label)),
        style: TextButton.styleFrom(
            foregroundColor: _contentC, visualDensity: VisualDensity.compact),
      ),
    );
  }

  /// 탭 맨 위 — 실패했을 때만 한 줄, 블로그·쿠팡 탭엔 그 탭 «실제 상태 확인» 칩. Shorts 외 탭은 오른쪽에 새로고침 버튼
  /// (Shorts 는 «유튜브 채널» 제목 옆).
  List<Widget> _tabTop(List<String> keys) {
    final q = _syncs[_refreshKinds[_section]];
    return [
      if (q != null && q.timer == null && !q.running && q.state == '실패')
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Text('새로고침 실패 · ${q.result.split('\n').first}',
              style: const TextStyle(fontSize: AppFont.caption, color: AppColors.rose)),
        ),
      if (_section != 0) ...[
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final (k, n) in deepItems)
                if (keys.contains(k))
                  _CheckChip(name: n, sync: _syncs['deep:$k'], onTap: () => _request('deep:$k')),
            ]),
          ),
          const Gap(8),
          _refreshButton(),
        ]),
        const Gap(14),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    return ModulePage(
      title: '콘텐츠',
      icon: Icons.video_library_rounded,
      color: _contentC,
      children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (i, label, icon) in const [
            (0, 'Shorts', Icons.play_circle_fill_rounded),
            (1, '체험단', Icons.card_giftcard_rounded),
            (2, '블로그', Icons.edit_note_rounded),
            (3, '쿠팡파트너스', Icons.shopping_bag_rounded),
          ])
            ModuleTab(
                label: label,
                icon: icon,
                color: _contentC,
                selected: _section == i,
                onTap: () => setState(() => _section = i)),
        ]),
        const Gap(18),
        ..._tabTop(switch (_section) {
          2 => const ['pingpen', 'revenue'],
          3 => const ['coupang'],
          _ => const [],
        }),
        if (_section == 0) ..._myChannels(),
        if (_section == 1) const CampaignsTab(),
        if (_section == 2) const BlogTab(),
        // 쿠팡파트너스 인스타·쓰레드 계정(자취픽·차템픽) — 게시 수·조회수 요약(12/10 «몇 건 올렸고 … 조회수도») + 걸린 예약
        if (_section == 3) const CoupangTab(),
      ],
    );
  }

  /// 콘텐츠 › Shorts 탭 — 채널 카드(구독자·조회수) → 채널 추이. 걸린 예약은 버튼, 총 요약 칸은 뺐다(12/13).
  List<Widget> _myChannels() => [
        YppProgressCard(
          action: _refreshButton(),
          viewsState: (name) {
            final s = _syncs['ypp:$name'];
            if (s == null) return null;
            if (s.timer != null) return YppViewsState.busy;
            return s.state == '실패' ? YppViewsState.failed : null;
          },
          onViewsTap: (name) => _request('ypp:$name'),
        ),
        // 걸린 예약 목록은 «유튜브 채널» 옆 버튼으로(12/13 «보여줄 필요없잖아 숨겨 놓거나»)
        const ShortsTrendCard(),
      ];
}

class _Sync {
  final String? id;
  final DateTime started;
  Timer? timer;
  bool polling = false; // 앞 확인이 아직 안 끝났으면 건너뛴다(1초 주기)
  bool running = false; // 서버에 바로 묻는 새로고침(Shorts)이 도는 중
  String state = '대기';
  String result = '';
  DateTime? doneAt;
  _Sync(this.id, {DateTime? started}) : started = started ?? DateTime.now();
}

String _hm(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String _dur(Duration d) {
  final s = d.inSeconds < 0 ? 0 : d.inSeconds;
  return s < 60 ? '$s초' : '${s ~/ 60}분 ${(s % 60).toString().padLeft(2, '0')}초';
}

/// «실제 상태 확인» 칩 하나 — 아이콘(확인함·도는 중·실패) · 이름 · 마지막 확인 시각. 누르면 다시 확인.
class _CheckChip extends StatelessWidget {
  final String name;
  final _Sync? sync;
  final VoidCallback onTap;
  const _CheckChip({required this.name, required this.sync, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final s = sync;
    final busy = s?.timer != null;
    final failed = !busy && s?.state == '실패';
    final color = failed ? AppColors.rose : _contentC;
    final Widget lead = busy
        ? const SizedBox(width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 1.6))
        : Icon(
            failed
                ? Icons.error_outline_rounded
                : (s?.doneAt != null ? Icons.check_circle_rounded : Icons.travel_explore_rounded),
            size: 15,
            color: color);
    final sub = s == null
        ? '확인하기'
        : busy
            ? _dur(DateTime.now().difference(s.started))
            : failed
                ? '실패'
                : (s.doneAt != null ? _hm(s.doneAt!) : '');
    return Tooltip(
      message: failed ? s!.result.split('\n').first : '$name 실제 상태 확인',
      child: InkWell(
        onTap: busy ? null : onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: color.withValues(alpha: 0.35)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            lead,
            const Gap(6),
            Text(name,
                style: const TextStyle(
                    fontSize: AppFont.label, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
            if (sub.isNotEmpty) ...[
              const Gap(6),
              Text(sub, style: const TextStyle(fontSize: AppFont.caption, color: AppColors.textFaint)),
            ],
          ]),
        ),
      ),
    );
  }
}
