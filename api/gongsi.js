// 경매 찾기 «공시가격알리미» 버튼 — 주소로 해당 호를 찾아 그 호 화면(산정기초자료)을 바로 연다.
//
// 왜: 알리미는 주소로 여는 링크가 없고(단지·동·호를 골라야 한다) 해당 호 화면은 POST 로만 열린다.
//     미리 호 코드를 받아 둔 물건(scripts/realty_price.py → web/gongsi.html)만 바로 열리고,
//     나머지는 검색창에서 주소를 다시 쳐야 했다(2026-12-07 사용자 «이미 다 나와있는데 주소가»).
//     그래서 누를 때 여기서 단지 → 동 → 호 코드를 찾아 폼으로 넘긴다. 찾는 법은 realty_price.py 와 같다.
//
//   /api/gongsi?pnu=<19자리>&addr=<경매 주소>&b=<건물명>

const RP = 'https://www.realtyprice.kr/notice/search/';
const PRINT = 'https://www.realtyprice.kr/notice/town/popTownBasePrint.search';
const SEARCH = 'https://www.realtyprice.kr/notice/town/nfSiteLink.htm';

const HANGUL_ABC = { 에이: 'A', 비: 'B', 씨: 'C', 디: 'D', 이: 'E', 에프: 'F' };

function norm(s) {
  s = String(s ?? '').trim().replace(/ /g, '').replace(/^제/, '').replace(/동$/, '');
  s = HANGUL_ABC[s] ?? s;
  return s.toUpperCase().replace(/^0+/, '') || '0';
}

// 주소에서 번지와 «… 나동 2층203호» 부분을 읽는다.
function parseUnit(address) {
  let a = String(address ?? '').split(/\s\(서울/)[0];
  a = a.replace(/외\s*\d+\s*필지/g, '');
  const m = a.match(/[가-힣0-9]+[동가로]\s+(산)?\s*(\d+)(?:-(\d+))?/);
  if (!m) return null;
  const san = !!m[1], b1 = m[2], b2 = m[3] || '0';
  const rest = a.slice(m.index + m[0].length);
  const under = rest.includes('지하');
  const dh = rest.match(/(\d+)-(\d+)\s*호/); // «102-1503호» = 102동 1503호
  if (dh) return { san, b1, b2, dong: dh[1], ho: dh[2], under };
  const hos = [...rest.matchAll(/제?\s*([A-Za-z]?\d+)\s*호/g)].map((x) => x[1]);
  if (!hos.length) return null;
  const dm = rest.match(/(?:^|[\s,(])제?([0-9A-Za-z가-힣]{1,6})동\s*,?\s*(?:제?\s*(?:지하)?\s*\d*\s*층|제?\s*[A-Za-z]?\d+\s*호)/);
  return { san, b1, b2, dong: dm ? dm[1] : null, ho: hos[hos.length - 1], under };
}

// 이름이 맞는 것. 하나뿐이면 그것.
function pick(items, want) {
  if (want != null) {
    const w = norm(want);
    let hit = items.filter((x) => norm(x.name) === w);
    if (hit.length === 1) return hit[0];
    const dig = String(want).replace(/\D/g, '').replace(/^0+/, '');
    if (dig) {
      hit = items.filter((x) => String(x.name).replace(/\D/g, '').replace(/^0+/, '') === dig);
      if (hit.length === 1) return hit[0];
    }
  }
  return items.length === 1 ? items[0] : null;
}

async function rp(path, q) {
  // 몰아서 물으면 잠깐 JSON 대신 HTML 을 준다 — 조금 쉬었다 다시.
  let j;
  for (let k = 0; ; k++) {
    const r = await fetch(RP + path + '?' + new URLSearchParams(q), {
      headers: { 'User-Agent': 'Mozilla/5.0' },
      signal: AbortSignal.timeout(10000),
    });
    try {
      j = JSON.parse(await r.text());
      break;
    } catch (e) {
      if (k === 2) throw new Error('알리미 응답이 이상함 — 잠시 뒤 다시');
      await new Promise((ok) => setTimeout(ok, 1500));
    }
  }
  const m = j.model || {};
  if (m.error_gbn === 'ERROR_STOP') throw new Error('알리미가 보안문자를 요구함');
  if (m.message) throw new Error(m.message);
  return m.list || [];
}

async function lookup(pnu, address, building) {
  const u = parseUnit(address);
  if (!u || !/^\d{19}$/.test(pnu || '')) return { why: '주소에서 동·호를 못 읽음' };
  if (u.san) return { why: '산 번지' };
  // 빈 칸도 다 보내야 한다(빠지면 500). year 는 올해.
  const base = {
    gbn: '1', year: String(new Date().getFullYear()), notice_date: '', notice_date_year: '', gbnApt: '',
    road_reg: '', road: '', initialword: '', build_bun1: '', build_bun2: '',
    reg: pnu.slice(0, 5), eub: pnu.slice(5, 10), apt_name: '', bun1: u.b1, bun2: u.b2, apt_code: '',
    dong_code: '', ho_code: '', past_yn: '1', init_gbn: 'N', searchGbnRoad: '', searchGbnBunji: '1',
    searchGbnBunjiYear: '',
  };
  let apts = await rp('searchApt.search', base);
  const pb1 = String(+pnu.slice(11, 15)), pb2 = String(+pnu.slice(15, 19));
  if (!apts.length && pnu[10] === '1' && (pb1 !== String(+u.b1) || pb2 !== String(+u.b2))) {
    // 주소 번지에 없으면 필지(PNU) 번지로 — 여러 필지 건물은 다른 번지로 올라 있다
    Object.assign(base, { bun1: pb1, bun2: pb2 });
    apts = await rp('searchApt.search', base);
  }
  if (!apts.length) return { why: '알리미에 이 번지 단지가 없음' };
  if (apts.length > 1 && building) {
    const bn = building.replace(/\s/g, '');
    const hit = apts.filter((x) => {
      const n = String(x.name).replace(/\s/g, '');
      return bn.length > 0 && (n.includes(bn) || bn.includes(n.replace(/^\([^)]*\)/, '')));
    });
    if (hit.length) apts = hit;
  }
  let seen = null; // 동은 맞았는데 호가 없을 때 — 그 동의 호 목록
  for (const apt of apts) {
    const q = { ...base, apt_code: apt.code, notice_date: String(apt.notice_date) };
    const d = pick(await rp('searchApt.search', { ...q, gbnApt: 'DONG' }), u.dong);
    if (!d) continue;
    const hos = await rp('searchApt.search', { ...q, gbnApt: 'HO', dong_code: d.code });
    seen = hos.length ? `${apt.name.replace(/^\([^)]*\)\s*/, '')} ${hos[0].name}~${hos[hos.length - 1].name}호 ${hos.length}개` : '';
    let h = pick(hos, u.ho);
    if (!h && u.under) {
      const n = u.ho.replace(/^0+/, '');
      h = pick(hos, 'B' + n) || pick(hos, '지' + n);
    }
    if (!h) continue;
    const prices = await rp('townPriceListPastYearMap.search',
      { ...q, dong_code: d.code, ho_code: h.code, print_yn: '0' });
    const top = prices.reduce((a, b) => (String(b.notice_date) > String(a?.notice_date ?? '') ? b : a), null);
    return { apt: apt.code, dong: d.code, ho: h.code, date: String(top?.notice_date ?? apt.notice_date) };
  }
  // 1~2층 근생, 오피스텔처럼 공동주택이 아닌 호는 목록에 없다 → 공동주택 공시가 자체가 없다.
  if (seen != null) return { why: `알리미 공동주택 목록에 ${u.ho}호가 없음 (근생·비주택일 수 있음). 있는 호: ${seen || '없음'}` };
  return { why: `동을 못 맞춤 (동 ${u.dong ?? '-'}, 호 ${u.ho})` };
}

const esc = (s) => String(s ?? '').replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));

const page = (body) => `<!doctype html><html lang="ko"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1"><title>공시가격알리미로 이동</title>
<style>body{margin:0;padding:40px 16px;background:#0B0F1A;color:#9AA6C0;font:15px/1.6 -apple-system,sans-serif;text-align:center}
button,a.b{display:inline-block;margin-top:12px;padding:10px 18px;border:0;border-radius:999px;background:#38BDF8;color:#0B0F1A;font-weight:700;font-size:15px;text-decoration:none}
.addr{margin:16px auto;max-width:480px;padding:12px;border-radius:12px;background:#151B2B;color:#E5ECF8;user-select:all}</style>
</head><body>${body}</body></html>`;

module.exports = async (req, res) => {
  const { pnu = '', addr = '', b = '' } = req.query;
  let r;
  try {
    r = await lookup(String(pnu), String(addr), String(b));
  } catch (e) {
    r = { why: String(e.message || e) };
  }
  res.setHeader('Content-Type', 'text/html; charset=utf-8');
  if (r.why) {
    res.setHeader('Cache-Control', 'no-store');
    res.status(200).send(page(`<p>해당 호를 자동으로 못 찾았습니다 — ${esc(r.why)}</p>
<div class="addr">${esc(addr)}</div>
<a class="b" href="${SEARCH}">알리미 검색 화면 열기</a>`));
    return;
  }
  // 호 코드는 잘 안 바뀐다 — 같은 물건은 하루 동안 CDN 에서 바로 준다.
  res.setHeader('Cache-Control', 'public, s-maxage=86400');
  res.status(200).send(page(`<p>부동산공시가격알리미 해당 호 화면으로 이동합니다…</p>
<form id="f" method="post" action="${PRINT}">
<input type="hidden" name="notice_date" value="${esc(r.date)}">
<input type="hidden" name="apt_code" value="${esc(r.apt)}">
<input type="hidden" name="dong_code" value="${esc(r.dong)}">
<input type="hidden" name="ho_code" value="${esc(r.ho)}">
<button type="submit">안 넘어가면 누르기</button></form>
<script>document.getElementById('f').submit()</script>`));
};
