import 'package:flutter_test/flutter_test.dart';
import 'package:hy_capital/core/data/calendar_link.dart';
import 'package:hy_capital/models/models.dart';

void main() {
  MarketAuction auction({
    int id = 1657145,
    String caseNo = '2026-50314',
    String gu = '은평구',
    String address = '서울특별시 은평구 불광동 446-14 지하층3호 (서울 은평구 연서로41가길 23-7)',
    DateTime? bid,
    List<String> zones = const ['불광동 442일대 주택재개발사업 후보지 '],
  }) =>
      MarketAuction(
        id: id,
        caseNo: caseNo,
        gu: gu,
        dong: '불광동',
        category: '다세대/빌라',
        address: address,
        bidDate: bid ?? DateTime(2027, 1, 26),
        appraisal: 176000000,
        minPrice: 140800000,
        failCount: 1,
        zoneNames: zones,
        hankUrl: id >= kOnbidId ? 'https://www.hauction.co.kr/search/public-auction?unique_id=$caseNo' : 'https://www.hauction.co.kr/search/auction/$id',
      );

  SaleItem row(String caseNo, DateTime d,
          {String address = '서울특별시 은평구 불광동 446-14 지하층3호', String? url, String? tag, String id = 'r'}) =>
      SaleItem(
        id: id,
        zone: '불광동 442',
        caseNo: caseNo,
        source: '경매',
        kind: '다세대/빌라',
        appraisal: 176000000,
        minPrice: 176000000,
        fails: 0,
        saleDate: d,
        address: address,
        url: url,
        tag: tag,
      );

  test('행크 사건번호를 달력 사건번호로', () {
    expect(saleCaseNoOf(auction()), '2026타경50314');
    expect(saleCaseNoOf(auction(caseNo: '2025-51068(6)')), '2025타경51068(6)');
    expect(saleCaseNoOf(auction(id: kOnbidId + 452747, caseNo: '2025-15105-001')), '2025-15105-001');
  });

  test('주소 뒤 도로명은 떼고 구역은 지도 이름', () {
    expect(saleAddressOf(auction()), '서울특별시 은평구 불광동 446-14 지하층3호');
    expect(saleZoneOf(auction()), '불광동 442일대 주택재개발사업 후보지');
    expect(saleZoneOf(auction(zones: const ['신월동 480-1 (행크)'])), '신월동 480-1');
    expect(saleZoneOf(auction(zones: const [])), '불광동');
  });

  test('이번 회차 칸은 사건번호와 매각기일이 같은 칸', () {
    final old = row('2026타경50314', DateTime(2026, 12, 15), id: 'old');
    final now = row('2026타경50314', DateTime(2027, 1, 26), id: 'now');
    expect(calendarRowOf([old], auction()), isNull);
    expect(calendarRowOf([old, now], auction())?.id, 'now');
    expect(previousRowOf([old, now], auction())?.id, 'old');
  });

  test('다른 법원의 같은 사건번호는 구로 가른다', () {
    final other = row('2026타경50314', DateTime(2027, 1, 26), address: '서울특별시 강서구 화곡동 1-1');
    expect(calendarRowOf([other], auction()), isNull);
  });

  test('행크 링크가 있으면 id 로 가른다', () {
    final mine = row('엉뚱한번호', DateTime(2027, 1, 26), url: 'https://www.hauction.co.kr/search/auction/1657145?x=1');
    final other = row('2026타경50314', DateTime(2027, 1, 26), url: 'https://www.hauction.co.kr/search/auction/1');
    expect(isSameAuction(mine, auction()), isTrue);
    expect(isSameAuction(other, auction()), isFalse);
  });

  test('물건번호는 번호까지 같거나, 번호 없는 칸이면 지번으로', () {
    final a = auction(caseNo: '2026-100479(2)', gu: '관악구', address: '서울특별시 관악구 봉천동 635-430 다온빌 지1층비102호');
    final d = DateTime(2027, 1, 26);
    expect(isSameAuction(row('2026타경100479(1)', d, address: '서울특별시 관악구 봉천동 635-430 다온빌 지1층비101호'), a), isFalse);
    expect(isSameAuction(row('2026타경100479(2)', d, address: '서울특별시 관악구 봉천동 635-430 다온빌 지1층비102호'), a), isTrue);
    expect(isSameAuction(row('2026타경100479', d, address: '서울특별시 관악구 봉천동 635-430 다온빌'), a), isTrue);
    expect(isSameAuction(row('2026타경100479', d, address: '서울특별시 관악구 봉천동 1-1'), a), isFalse);
  });

  test('새 칸은 앞 회차의 구역·주소를 잇고 금액은 이번 회차', () {
    final prev = row('2026타경50314', DateTime(2026, 12, 15));
    final r = newCalendarRow(auction(), tag: '관심', memo: '메모', prev: prev);
    expect(r['zone'], '불광동 442');
    expect(r['case_no'], '2026타경50314');
    expect(r['address'], prev.address);
    expect(r['min_price'], 140800000);
    expect(r['fails'], 1);
    expect(r['sale_date'], '2027-01-26');
    expect(r['tag'], '관심');
    expect(r['url'], 'https://www.hauction.co.kr/search/auction/1657145');

    final fresh = newCalendarRow(auction(), tag: '입찰예정');
    expect(fresh['zone'], '불광동 442일대 주택재개발사업 후보지');
    expect(fresh['address'], '서울특별시 은평구 불광동 446-14 지하층3호');
  });

  test('공매 새 칸은 공매로, 링크는 비운다(사건번호 검색)', () {
    final r = newCalendarRow(auction(id: kOnbidId + 452747, caseNo: '2025-15105-001'), tag: '관심');
    expect(r['source'], '공매');
    expect(r['case_no'], '2025-15105-001');
    expect(r['url'], isNull);
  });
}
