import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/data/data_providers.dart';
import '../../core/supabase/supabase_providers.dart';
import '../../core/format/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/module_page.dart';
import 'shorts_uploads.dart';

/// 쿠팡파트너스 계정 둘 — 순서·아이디는 scripts/coupang_stats.py ACCOUNTS 와 같게.
class _Acc {
  final String key;
  final String about;
  final String handle; // 인스타·스레드 같은 아이디
  final String inpock;
  final List<String> subIds;
  final Color color;
  const _Acc(
    this.key,
    this.about,
    this.handle,
    this.inpock,
    this.subIds,
    this.color,
  );
}

const _accs = [
  _Acc('자취픽', '자취 꿀템', 'jachipick', 'jachipick', [
    'jachiInsta',
    'jachiThreads',
  ], AppColors.rose),
  _Acc('차템픽', '차량 꿀템', 'chatem.pick', 'chatempick', [
    'carInsta',
    'carThreads',
  ], AppColors.sky),
];

/// 게시물 하나(게시_기록.md 한 줄) + 인스타·스레드 숫자.
class _Post {
  final String account;
  final String no; // 인포크 번호
  final DateTime? at;
  final String product;
  final int? price;
  final Map<String, dynamic>? ig;
  final Map<String, dynamic>? th;
  _Post(
    this.account,
    this.no,
    this.at,
    this.product,
    this.price,
    this.ig,
    this.th,
  );

  factory _Post.fromMap(Map<String, dynamic> m) {
    Map<String, dynamic>? mp(Object? v) =>
        v is Map ? Map<String, dynamic>.from(v) : null;
    return _Post(
      (m['account'] ?? '').toString(),
      (m['no'] ?? '').toString(),
      DateTime.tryParse((m['at'] ?? '').toString().replaceFirst(' ', 'T')),
      (m['product'] ?? '').toString(),
      (m['price'] as num?)?.toInt(),
      mp(m['ig']),
      mp(m['th']),
    );
  }

  int get posts => (ig != null ? 1 : 0) + (th != null ? 1 : 0);
  static int n(Map<String, dynamic>? x, String k) =>
      (x?[k] as num?)?.toInt() ?? 0;
  int get views => n(ig, 'views') + n(th, 'views');
}

/// 쿠팡파트너스 리포트의 채널 아이디 하나 — 맥이 파트너스 화면(로그인된 Orca 프로필)에서 읽는다(12/10).
class _Sub {
  final int clicks;
  final int orders;
  final int commission;
  final String updated; // 쿠팡 «최근 업데이트» 날짜
  _Sub(this.clicks, this.orders, this.commission, this.updated);
  factory _Sub.fromMap(Map m) {
    int n(String k) => (m[k] as num?)?.toInt() ?? 0;
    return _Sub(
      n('clicks'),
      n('orders'),
      n('commission'),
      (m['updated'] ?? '').toString(),
    );
  }
}

class _Stats {
  final List<_Post> posts;
  final String checkedAt;
  final List<String> notes;
  final Map<String, _Sub>? subs; // null = 아직 못 읽음
  final String subsFrom;
  _Stats(this.posts, this.checkedAt, this.notes, this.subs, this.subsFrom);
}

/// 맥 scripts/coupang_stats.py 가 upload_board 의 'coupang_stats' 한 줄로 올린다(하루 4번 + 5분마다 다시 올림).
final _coupangStatsProvider = FutureProvider<_Stats?>((ref) async {
  ref.watch(uploadBoardProvider); // 새로고침을 같이 탄다
  final sb = ref.watch(supabaseProvider);
  final row = await sb
      .from('upload_board')
      .select('items, today_lines')
      .eq('channel_key', 'coupang_stats')
      .maybeSingle();
  if (row == null) return null;
  final lines = ((row['today_lines'] as List?) ?? const [])
      .map((e) => e.toString())
      .toList();
  final items = ((row['items'] as List?) ?? const [])
      .map((e) => Map<String, dynamic>.from(e as Map))
      .toList();
  final cp = items
      .where((m) => m['kind'] == 'coupang')
      .firstOrNull; // 쿠팡 리포트 한 칸(posts 와 같이 온다)
  return _Stats(
    items.where((m) => m['kind'] != 'coupang').map(_Post.fromMap).toList(),
    lines.isNotEmpty ? lines.first : '',
    lines.length > 1 ? lines.sublist(1) : const [],
    cp == null
        ? null
        : {
            for (final e in Map<String, dynamic>.from(
              cp['subids'] as Map? ?? const {},
            ).entries)
              e.key: _Sub.fromMap(e.value as Map),
          },
    (cp?['start'] ?? '').toString(),
  );
});

String _d(DateTime? t) => t == null
    ? '-'
    : '${t.month}/${t.day} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// 콘텐츠 › 쿠팡파트너스 — 위에 합계, 계정 카드, 게시물별 숫자, 맨 아래 걸린 예약.
/// 2026-12-10 사용자: «쿠팡파트너스 몇 건 올렸고 등등 요약 정보는 보여줘라, 조회수도 체크 되잖아».
/// 클릭·주문·수익은 맥이 쿠팡파트너스 리포트(로그인된 Orca 프로필)에서 채널 아이디별로 읽는다(12/10 «거기서 알아서 가져와서 넣어»).
class CoupangTab extends ConsumerWidget {
  const CoupangTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(_coupangStatsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        async.when(
          loading: AsyncStatus.loading,
          error: AsyncStatus.error,
          data: (s) => s == null || s.posts.isEmpty
              ? const EmptyState(
                  icon: Icons.shopping_bag_rounded,
                  message:
                      '아직 모은 숫자가 없어요 — 맥이 하루 4번(09:40·13:40·18:40·22:40) 게시 기록과 조회수를 읽어 올려요',
                )
              : _Body(s),
        ),
        const Gap(20),
        const SectionHeader('걸린 예약'),
        const Gap(10),
        const UploadBoardList(group: 'coupang'),
      ],
    );
  }
}

class _Body extends StatelessWidget {
  final _Stats s;
  const _Body(this.s);

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final posts = s.posts;
    final total = posts.fold<int>(0, (a, p) => a + p.posts);
    final views = posts.fold<int>(0, (a, p) => a + p.views);
    final subs = s.subs;
    final clicks = subs?.values.fold<int>(0, (a, x) => a + x.clicks) ?? 0;
    final orders = subs?.values.fold<int>(0, (a, x) => a + x.orders) ?? 0;
    final commission =
        subs?.values.fold<int>(0, (a, x) => a + x.commission) ?? 0;
    final updated =
        subs?.values
            .map((x) => x.updated)
            .fold<String>('', (a, x) => x.compareTo(a) > 0 ? x : a) ??
        '';
    final today = posts
        .where(
          (p) =>
              p.at != null &&
              p.at!.year == now.year &&
              p.at!.month == now.month &&
              p.at!.day == now.day,
        )
        .fold<int>(0, (a, p) => a + p.posts);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ResponsiveGrid(
          minTileWidth: 150,
          children: [
            StatTile(
              label: '총 게시',
              value: '$total건',
              icon: Icons.post_add_rounded,
              color: AppColors.violet,
            ),
            StatTile(
              label: '총 조회수',
              value: '${Won.compact(views)}회',
              icon: Icons.visibility_rounded,
              color: AppColors.sky,
            ),
            StatTile(
              label: '오늘 게시',
              value: '$today건',
              icon: Icons.today_rounded,
              color: AppColors.primary,
            ),
            StatTile(
              label: '클릭 · 수익',
              value: subs == null
                  ? '읽는 중'
                  : '$clicks회 · ${Won.compact(commission)}원',
              icon: Icons.payments_rounded,
              color: AppColors.gold,
            ),
          ],
        ),
        const Gap(6),
        Text(
          '조회수는 ${s.checkedAt.isEmpty ? '-' : s.checkedAt} 기준 · 인스타 인사이트 + 스레드 글 조회',
          style: const TextStyle(
            fontSize: AppFont.caption,
            color: AppColors.textFaint,
          ),
        ),
        if (subs != null)
          Text(
            '쿠팡 리포트 ${s.subsFrom.length >= 10 ? '${s.subsFrom.substring(5).replaceAll('-', '/')}부터' : ''} · 주문 $orders건 · 쿠팡 최근 업데이트 ${updated.isEmpty ? '-' : updated} (클릭·주문은 쿠팡이 늦게 반영)',
            style: const TextStyle(
              fontSize: AppFont.caption,
              color: AppColors.textFaint,
            ),
          ),
        // 못 읽음·로그인 풀림 메모(s.notes)는 화면에 띄우지 않는다 — 맥 로그와 아침 점검으로만 알린다(12/10 «이거는 왜 띄워놓은거야 없애»).
        const Gap(18),
        ResponsiveGrid(
          minTileWidth: 320,
          children: [
            for (final a in _accs)
              _AccCard(
                a,
                posts.where((p) => p.account == a.key).toList(),
                subs,
              ),
          ],
        ),
      ],
    );
  }
}

class _AccCard extends StatelessWidget {
  final _Acc a;
  final List<_Post> posts;
  final Map<String, _Sub>? subs;
  const _AccCard(this.a, this.posts, this.subs);

  @override
  Widget build(BuildContext context) {
    final ig = posts.where((p) => p.ig != null).length;
    final th = posts.where((p) => p.th != null).length;
    final views = posts.fold<int>(0, (x, p) => x + p.views);
    final last = posts
        .map((p) => p.at)
        .whereType<DateTime>()
        .fold<DateTime?>(null, (m, t) => m == null || t.isAfter(m) ? t : m);
    final sorted = [...posts]
      ..sort((x, y) => (y.at ?? DateTime(0)).compareTo(x.at ?? DateTime(0)));
    // 두 계정 카드는 같은 높이, 게시물 목록은 카드 안에서 스크롤(12/13 «스크롤 만들어줘 … 두개 크기는 똑같이»)
    return SizedBox(
      height: 520,
      child: GlassCard(
        accent: a.color,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  a.key,
                  style: const TextStyle(
                    fontSize: AppFont.section,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const Gap(8),
                Expanded(
                  child: Text(
                    '${a.about} · @${a.handle}',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppFont.label,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            const Gap(10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                Pill('인스타 $ig건', color: AppColors.rose),
                Pill('스레드 $th건', color: AppColors.textSecondary),
                Pill('조회 ${Won.compact(views)}회', color: AppColors.sky),
                Pill('마지막 게시 ${_d(last)}', color: AppColors.primary),
              ],
            ),
            const Gap(6),
            for (final id in a.subIds)
              Text(
                subs?[id] == null
                    ? '$id: 쿠팡 리포트 읽는 중'
                    : '$id: 클릭 ${subs![id]!.clicks}회 · 주문 ${subs![id]!.orders}건 · 수익 ${Won.plain(subs![id]!.commission)}',
                style: const TextStyle(
                  fontSize: AppFont.caption,
                  color: AppColors.textSecondary,
                ),
              ),
            const Gap(12),
            if (sorted.isEmpty)
              const Text(
                '아직 게시물 없음',
                style: TextStyle(
                  fontSize: AppFont.label,
                  color: AppColors.textFaint,
                ),
              )
            else
              Expanded(
                child: ListView(
                  primary: false,
                  padding: EdgeInsets.zero,
                  children: [for (final p in sorted) _PostRow(p)],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PostRow extends StatelessWidget {
  final _Post p;
  const _PostRow(this.p);

  Widget _line(String plat, Map<String, dynamic>? x, Color c) {
    if (x == null) return const SizedBox.shrink();
    final v = x['views'];
    final url = (x['url'] ?? '').toString();
    return InkWell(
      onTap: url.isEmpty
          ? null
          : () => launchUrl(Uri.parse(url), webOnlyWindowName: '_blank'),
      child: Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Row(
          children: [
            SizedBox(
              width: 44,
              child: Text(
                plat,
                style: TextStyle(
                  fontSize: AppFont.caption,
                  color: c,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Expanded(
              child: Text(
                '조회 ${v == null ? '집계 중' : '${Won.compact(v as num)}회'} · 좋아요 ${_Post.n(x, 'likes')} · 댓글 ${_Post.n(x, 'comments')}',
                style: const TextStyle(
                  fontSize: AppFont.caption,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
            const Icon(
              Icons.open_in_new_rounded,
              size: 13,
              color: AppColors.textFaint,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Pill('인포크 ${p.no}', color: AppColors.violet),
              const Gap(8),
              Expanded(
                child: Text(
                  p.product,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: AppFont.label,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const Gap(4),
          Text(
            '${_d(p.at)} 게시${p.price == null ? '' : ' · ${Won.plain(p.price!)}'}',
            style: const TextStyle(
              fontSize: AppFont.caption,
              color: AppColors.textFaint,
            ),
          ),
          _line('인스타', p.ig, AppColors.rose),
          _line('스레드', p.th, AppColors.textPrimary),
        ],
      ),
    );
  }
}
