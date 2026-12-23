// 콘텐츠 › Shorts «유튜브 채널» 새로고침 — 유튜브 공개 채널 페이지와 공개 RSS 를 서버에서 바로 읽어 shorts_channels 를 고친다.
//
// 2026-12-20 사용자: «걍 유튜브 채널 들어가서 불러오면 되는거아냐?? 뭔 맥 프로그램까지 돌려야해??»
// 전에는 맥 launchd(scripts/upload_board.py run_quick → yt_public.py)가 읽었다. 이제 앱이 이 함수를 부르면 몇 초 안에 끝난다.
// 읽는 것: 구독자 수·동영상 수(채널 페이지 «구독자 380명 및 동영상 66개»), 가장 최근 영상과 조회수(RSS, 막히면 시청 페이지).
// 유효 Shorts 조회수(90일)는 로그인한 유튜브 스튜디오에만 있어 여기서 못 읽는다(맥 scripts/ypp_shorts.py).
//
// 앱 사용자 토큰(Authorization: Bearer …)을 그대로 Supabase 에 넘겨 RLS 로 자기 줄만 읽고 쓴다.

const SB_URL = process.env.SUPABASE_URL || 'https://rbksmjnfaqglnzypgxqa.supabase.co';
// 공개용(publishable) anon key — lib/core/config/env.dart 와 같은 값. 접근 제어는 RLS.
const SB_ANON = process.env.SUPABASE_ANON_KEY ||
  'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InJia3Ntam5mYXFnbG56eXBneHFhIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODU3MzIzNTMsImV4cCI6MjEwMTMwODM1M30.v7a-ZkdHr0neEwRuZBveCROrs6J80bVeBFd2jN4LGUI';

// shorts_channels.name → 채널 주소. 표의 link 칸이 있으면 그것을 먼저 쓴다(scripts/yt_public.py CHANNELS 와 같게).
const CHANNELS = {
  '생명의 순간': 'https://www.youtube.com/channel/UCElZ-4Tr1coUU3vnNdJWB3Q',
  '요정다이어리': 'https://www.youtube.com/@fairy_diary_kr',
  '정치실검': 'https://www.youtube.com/@' + encodeURIComponent('정치실검'),
  '사실은요': 'https://www.youtube.com/@sasileunyo',
  '포커스온': 'https://www.youtube.com/@focuson_kr',
  '버블망고': 'https://www.youtube.com/@bubblemango_kr',
};
const UNIT = { '': 1, '천': 1000, '만': 10000, '억': 100000000 };
const HDR = { 'User-Agent': 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)', 'Accept-Language': 'ko-KR,ko;q=0.9' };

async function get(url, ms = 8000) {
  const r = await fetch(url, { headers: HDR, signal: AbortSignal.timeout(ms) });
  if (!r.ok) throw new Error(`${r.status} ${url}`);
  return r.text();
}

// «구독자 1.63천명» → {subs: 1630, step: 10}
function parseCount(num, unit) {
  const n = num.replace(/,/g, '');
  const dec = n.includes('.') ? n.split('.')[1].length : 0;
  const u = UNIT[unit || ''];
  return { value: Math.round(parseFloat(n) * u), step: u > 1 ? u / 10 ** dec : 0 };
}

async function channelPage(url) {
  const h = await get(url + (url.includes('?') ? '&' : '?') + 'hl=ko&gl=KR');
  const label = h.match(/"accessibilityLabel":"구독자 ([0-9][0-9.,]*)([천만억]?)명 및 동영상 ([0-9][0-9.,]*)([천만]?)개"/);
  const subsM = label || h.match(/구독자 ([0-9][0-9.,]*)([천만억]?)명/);
  const id = (h.match(/"externalId":"(UC[\w-]+)"/) || h.match(/"channelId":"(UC[\w-]+)"/) || [])[1];
  return {
    subs: subsM ? parseCount(subsM[1], subsM[2]) : null,
    videos: label ? parseCount(label[3], label[4]).value : null,
    id,
  };
}

function unescape(s) {
  return s.replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&#39;/g, "'");
}

// 공개 RSS 의 가장 최근 영상. 예약·비공개는 RSS 에 안 나온다.
async function latest(id) {
  const x = await get('https://www.youtube.com/feeds/videos.xml?channel_id=' + id);
  const e = x.split('<entry>')[1];
  if (!e) return null;
  const pick = (re) => (e.match(re) || [])[1];
  const vid = pick(/<yt:videoId>([^<]+)</);
  if (!vid) return null;
  return {
    id: vid,
    title: unescape(pick(/<title>([^<]*)<\/title>/) || ''),
    views: parseInt(pick(/views="(\d+)"/) || '0', 10),
    at: pick(/<published>([^<]+)</) || null,
  };
}

async function innertube(endpoint, vid) {
  const r = await fetch(`https://www.youtube.com/youtubei/v1/${endpoint}?prettyPrint=false`, {
    method: 'POST',
    headers: { ...HDR, 'Content-Type': 'application/json' },
    body: JSON.stringify({ context: { client: { clientName: 'WEB', clientVersion: '2.20261217.00.00', hl: 'ko', gl: 'KR' } }, videoId: vid }),
    signal: AbortSignal.timeout(8000),
  });
  return r.text();
}

// RSS 가 막혔을 때(503 이 자주 난다, 2026-12-20 실측) — 업로드 재생목록 첫 영상을 유튜브 내부 API 로 묻는다.
// 서버(미국)에서는 시청 페이지 HTML 모양이 다르고 player API 는 봇 차단으로 비어 와서, next → player → 재생목록 글(반올림 조회수) 순.
async function latestFromPage(id) {
  const pl = await get(`https://www.youtube.com/playlist?list=UU${id.slice(2)}&hl=ko&gl=KR`);
  const i = pl.indexOf('"twoColumnBrowseResultsRenderer"');
  if (i < 0) throw new Error('재생목록 페이지 모양이 다름');
  const rest = pl.slice(i);
  const vid = (rest.match(/"videoId":"([\w-]{11})"/) || [])[1];
  if (!vid) throw new Error('재생목록에 영상 없음');
  const tried = [];
  try { // next: 시청 화면 오른쪽 정보 — 정확한 조회수·제목·날짜
    const n = await innertube('next', vid);
    const views = (n.match(/"originalViewCount":"(\d+)"/) || [])[1];
    const pri = n.indexOf('"videoPrimaryInfoRenderer"');
    const runs = pri < 0 ? null : n.slice(pri).match(/"title":\{"runs":(\[.*?\])/);
    const title = runs ? JSON.parse(runs[1]).map((x) => x.text).join('') : null;
    const dt = (n.match(/"dateText":\{"simpleText":"(\d{4})\. (\d{1,2})\. (\d{1,2})\./) || []);
    if (views && title) {
      return { id: vid, title, views: parseInt(views, 10), src: 'next',
        at: dt[1] ? `${dt[1]}-${dt[2].padStart(2, '0')}-${dt[3].padStart(2, '0')}T00:00:00+09:00` : null };
    }
    tried.push('next 비어 있음');
  } catch (e) { tried.push('next ' + e.message); }
  try {
    const d = JSON.parse(await innertube('player', vid));
    const v = d.videoDetails;
    if (v && v.videoId === vid && v.title) {
      return { id: vid, title: v.title, views: parseInt(v.viewCount || '0', 10), src: 'player',
        at: d.microformat?.playerMicroformatRenderer?.publishDate || null };
    }
    tried.push('player 비어 있음');
  } catch (e) { tried.push('player ' + e.message); }
  // 마지막: 재생목록 카드 글 «제목, 조회수 1.1천회 - Shorts …» (조회수는 반올림)
  const acc = rest.slice(rest.indexOf(vid) - 3000).match(/"accessibilityText":"((?:[^"\\]|\\.)*?), 조회수 ([0-9][0-9.,]*)([천만]?)회/);
  if (acc) {
    return { id: vid, title: JSON.parse(`"${acc[1]}"`), views: parseCount(acc[2], acc[3]).value, src: 'playlist', at: null };
  }
  throw new Error(tried.join(' / '));
}

function sb(token) {
  return async (method, path, body, prefer = 'return=minimal') => {
    const r = await fetch(SB_URL + path, {
      method,
      headers: { apikey: SB_ANON, Authorization: `Bearer ${token}`, 'Content-Type': 'application/json', Prefer: prefer },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    if (!r.ok) throw Object.assign(new Error(`supabase ${r.status} ${await r.text()}`), { status: r.status });
    const t = await r.text();
    return t ? JSON.parse(t) : null;
  };
}

function userId(token) {
  return JSON.parse(Buffer.from(token.split('.')[1], 'base64url').toString()).sub;
}

function kstDay() {
  return new Date(Date.now() + 9 * 3600e3).toISOString().slice(0, 10);
}

module.exports = async (req, res) => {
  const started = Date.now();
  res.setHeader('Cache-Control', 'no-store');
  res.setHeader('Access-Control-Allow-Origin', '*'); // 로컬 flutter run 에서도 부를 수 있게
  res.setHeader('Access-Control-Allow-Headers', 'Authorization, Content-Type');
  if (req.method === 'OPTIONS') return res.status(204).end();
  const token = (req.headers.authorization || '').replace(/^Bearer /, '');
  if (!token) return res.status(401).json({ error: '로그인이 필요해요' });
  const call = sb(token);
  try {
    const rows = await call('GET', '/rest/v1/shorts_channels?platform=eq.YouTube&select=id,name,link,subscribers,views,uploads,latest_video',
      undefined, 'return=representation');
    const uid = userId(token);
    const day = kstDay();
    const out = await Promise.all(rows.map(async (r) => {
      const url = (r.link && r.link.includes('youtube.com') ? r.link : null) || CHANNELS[r.name];
      if (!url) return { name: r.name, ok: false, error: '채널 주소 없음' };
      try {
        const p = await channelPage(url);
        let v = null, src = 'rss', why = null;
        if (p.id) {
          v = await latest(p.id).catch(() => null);
          if (!v) {
            v = await latestFromPage(p.id).catch((e) => { why = String(e.message || e).slice(0, 160); return null; });
            if (v) { src = v.src; delete v.src; }
          }
        }
        const patch = {};
        const old = Number(r.subscribers || 0);
        // 공개 페이지는 1,000명 넘으면 반올림해 보인다 — 지금 값(스튜디오에서 읽은 정확한 수)이 그 안이면 그대로 둔다.
        if (p.subs && old !== p.subs.value && !(p.subs.step && Math.abs(old - p.subs.value) <= p.subs.step / 2 + 1)) {
          patch.subscribers = p.subs.value;
        }
        if (p.videos != null && p.videos !== Number(r.uploads || 0)) patch.uploads = p.videos;
        // next·재생목록 경로는 날짜만 준다 — 같은 영상이면 전에 RSS 에서 받은 정확한 시각을 둔다.
        if (v && src !== 'rss' && r.latest_video?.id === v.id && r.latest_video?.at) v.at = r.latest_video.at;
        if (v) patch.latest_video = v;
        if (Object.keys(patch).length) await call('PATCH', `/rest/v1/shorts_channels?id=eq.${r.id}`, patch);
        if (patch.subscribers != null) { // 채널 추이(shorts_stats, 하루 한 줄). 같은 날은 덮어쓴다.
          await call('POST', '/rest/v1/shorts_stats?on_conflict=user_id,channel,day',
            { user_id: uid, channel: r.name, day, subscribers: patch.subscribers, views: Number(r.views || 0) },
            'resolution=merge-duplicates,return=minimal').catch(() => {});
        }
        return {
          name: r.name, ok: !!p.subs, subscribers: patch.subscribers ?? old, subs_page: p.subs?.value ?? null,
          videos: p.videos, latest: v ? { title: v.title, views: v.views, src } : { error: why || '채널 id 없음' },
        };
      } catch (e) {
        return { name: r.name, ok: false, error: String(e.message || e).slice(0, 120) };
      }
    }));
    res.status(200).json({ ms: Date.now() - started, channels: out });
  } catch (e) {
    // 토큰 만료는 401 로 돌려준다 — 앱이 토큰을 갱신해 다시 부른다(lib/core/supabase/fresh_token.dart).
    res.status(e.status === 401 ? 401 : 500).json({ error: String(e.message || e).slice(0, 300), ms: Date.now() - started });
  }
};
