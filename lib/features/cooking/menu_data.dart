/// 요리 메뉴와 재료 — 메뉴를 더하거나 뺄 때 이 파일만 고친다.
///
/// 메뉴 하나는 채널 하나가 올린 레시피 하나다. 같은 음식도 채널이 다르면 따로 넣는다.
/// 저장된 고른 목록은 여기 id 로 찾는다. 이름은 바꿔도 되지만 id 는 그대로 둔다.
library;

enum Meal {
  breakfast('아침'),
  lunch('점심'),
  snack('간식'),
  dinner('저녁');

  final String label;
  const Meal(this.label);
}

/// 어디서 살지. 얼리거나 오래 두는 것은 코스트코, 큰 포장으로 사면 상하는 것은 동네 마트.
enum Shop {
  costco('코스트코'),
  mart('동네 마트'),
  pantry('양념');

  final String label;
  const Shop(this.label);
}

const kRaybang = '레이방피트니스', kThursday = '목요식당', kMangae = '만개의레시피';

/// 레시피를 올린 채널과 계정 이름. 채널 이름은 화면에 그대로 나오고, 고르는 칩도 이 순서다.
/// 계정 이름은 검색에 걸리게 둔다.
const kChannels = <String, String>{
  kRaybang: 'raybangfitness',
  kThursday: 'thursdaykitchen_',
  kMangae: '10000recipe',
  '맛똑똑': 'matddokddok',
  '델리 테이블': 'deli__table',
  '다솔쿠': 'dasol2___',
  '톡톡팜스': 'toktokfarms',
  '쭌맘쿡': 'joonmom_cook',
  '이지테이블': 'easy_table__',
  '희원홈': 'heewon_home',
  '투민맘': 'ymr__rest',
  '박민혁셰프': 'gerrard_park',
  'Aera choi': 'ae.rami',
  '후디스 그릭 요거트': 'foodisgreek_official',
};

class Ingredient {
  final String name;

  /// g, ml, 또는 세는 단위(개, 장, 모, 캔, 병, 공기). 양념은 양을 적지 않아 빈칸.
  final String unit;

  /// [unit] 하나에 든 단백질(g). 미국 농무부 식품성분표와 제품 표시로 잡은 어림값.
  final double protein;
  final Shop shop;

  /// 큰 포장을 사면 한 끼씩 나눠 얼리는 것.
  final bool freeze;

  const Ingredient(this.name, this.unit, this.protein, this.shop,
      {this.freeze = false});
  const Ingredient.pantry(this.name)
      : unit = '',
        protein = 0,
        shop = Shop.pantry,
        freeze = false;
}

/// 밥 한 공기에 드는 쌀(g).
const kRicePerBowl = 80;

/// 장보기 목록도 이 순서로 나온다.
const kIngredients = <String, Ingredient>{
  'egg': Ingredient('달걀', '개', 6.3, Shop.costco),
  'chicken': Ingredient('닭가슴살', 'g', 0.225, Shop.costco, freeze: true),
  'tenderloin': Ingredient('닭안심', 'g', 0.23, Shop.costco, freeze: true),
  'thigh': Ingredient('닭다리살', 'g', 0.18, Shop.costco, freeze: true),
  'beef': Ingredient('소고기 불고기감', 'g', 0.21, Shop.costco, freeze: true),
  'groundbeef': Ingredient('소고기 다짐육', 'g', 0.21, Shop.costco, freeze: true),
  'steak': Ingredient('소고기 치맛살', 'g', 0.21, Shop.costco, freeze: true),
  'chuckflap': Ingredient('소고기 살치살', 'g', 0.18, Shop.costco, freeze: true),
  'round': Ingredient('소고기 우둔살', 'g', 0.22, Shop.costco, freeze: true),
  'salmon': Ingredient('연어', 'g', 0.204, Shop.costco, freeze: true),
  'smoked': Ingredient('훈제연어', 'g', 0.183, Shop.costco, freeze: true),
  'shrimp': Ingredient('냉동 새우살', 'g', 0.136, Shop.costco),
  'sausage': Ingredient('닭가슴살 소시지', 'g', 0.18, Shop.costco),
  'hamon': Ingredient('하몽', 'g', 0.28, Shop.costco),
  'yogurt': Ingredient('그릭요거트 무가당', 'g', 0.09, Shop.costco),
  'mozzarella': Ingredient('모차렐라 치즈', 'g', 0.238, Shop.costco, freeze: true),
  'cheddar': Ingredient('체다 치즈', 'g', 0.25, Shop.costco),
  'burrata': Ingredient('부라타 치즈', '개', 18, Shop.costco),
  'brie': Ingredient('브리 치즈', 'g', 0.208, Shop.costco),
  'creamcheese': Ingredient('크림치즈', 'g', 0.06, Shop.costco),
  'tortilla': Ingredient('통밀 또띠아', '장', 4, Shop.costco, freeze: true),
  'bagel': Ingredient('베이글', '개', 10, Shop.costco, freeze: true),
  'hotdogbun': Ingredient('핫도그 빵', '개', 5, Shop.costco, freeze: true),
  'blueberry': Ingredient('냉동 블루베리', 'g', 0.004, Shop.costco),
  'mango': Ingredient('냉동 망고', 'g', 0.008, Shop.costco),
  'rice': Ingredient('현미밥', '공기', 6, Shop.costco),
  'pasta': Ingredient('파스타면', 'g', 0.13, Shop.costco),
  'tuna': Ingredient('참치캔', '캔', 25, Shop.costco),
  'shake': Ingredient('단백질 음료', '병', 20, Shop.costco),
  'powder': Ingredient('단백질 파우더', '스쿱', 24, Shop.costco),
  'nuts': Ingredient('견과', 'g', 0.21, Shop.costco),
  'almond': Ingredient('아몬드', 'g', 0.21, Shop.costco),
  'peanutbutter': Ingredient('땅콩버터', 'g', 0.25, Shop.costco),
  'bread': Ingredient('통밀식빵', '장', 5, Shop.mart, freeze: true),
  'pita': Ingredient('피타 브레드', '장', 9, Shop.mart, freeze: true),
  'milk': Ingredient('우유', 'ml', 0.032, Shop.mart),
  'soymilk': Ingredient('무가당 두유', 'ml', 0.035, Shop.mart),
  'tofu': Ingredient('두부', '모', 29, Shop.mart),
  'tofunoodle': Ingredient('두부면', '팩', 15, Shop.mart),
  'jjapa': Ingredient('짜파게티', '봉', 11, Shop.mart),
  'ricotta': Ingredient('리코타 치즈', 'g', 0.1, Shop.mart),
  'slicecheese': Ingredient('슬라이스 치즈', '장', 4, Shop.mart),
  'cabbage': Ingredient('양배추', 'g', 0.013, Shop.mart),
  'sprout': Ingredient('숙주', 'g', 0.03, Shop.mart),
  'carrot': Ingredient('당근', '개', 1.5, Shop.mart),
  'spinach': Ingredient('시금치', 'g', 0.029, Shop.mart),
  'arugula': Ingredient('루꼴라', 'g', 0.026, Shop.mart),
  'mushroom': Ingredient('양송이버섯', 'g', 0.031, Shop.mart),
  'enoki': Ingredient('팽이버섯', 'g', 0.027, Shop.mart),
  'onion': Ingredient('양파', '개', 2, Shop.mart),
  'greenpepper': Ingredient('피망', '개', 1, Shop.mart),
  'bellpepper': Ingredient('파프리카', '개', 1.5, Shop.mart),
  'potato': Ingredient('감자', '개', 3, Shop.mart),
  'pumpkin': Ingredient('단호박', '개', 9, Shop.mart),
  'broccoli': Ingredient('브로콜리', 'g', 0.028, Shop.mart),
  'cucumber': Ingredient('오이', '개', 1.3, Shop.mart),
  'tomato': Ingredient('방울토마토', 'g', 0.009, Shop.mart),
  'bigtomato': Ingredient('토마토', '개', 1.6, Shop.mart),
  'avocado': Ingredient('아보카도', '개', 3, Shop.mart),
  'banana': Ingredient('바나나', '개', 1.3, Shop.mart),
  'apple': Ingredient('사과', '개', 0.6, Shop.mart),
  'strawberry': Ingredient('딸기', 'g', 0.007, Shop.mart),
  'raspberry': Ingredient('라즈베리', 'g', 0.012, Shop.mart),
  'pineapple': Ingredient('파인애플', 'g', 0.005, Shop.mart),
  'persimmon': Ingredient('단감', '개', 1, Shop.mart),
  'sweetpotato': Ingredient('고구마', 'g', 0.012, Shop.mart),
  'oil': Ingredient.pantry('올리브유'),
  'butter': Ingredient.pantry('버터'),
  'garlic': Ingredient.pantry('다진마늘'),
  'garlicpowder': Ingredient.pantry('마늘가루'),
  'soy': Ingredient.pantry('간장'),
  'oyster': Ingredient.pantry('굴소스'),
  'mirin': Ingredient.pantry('맛술'),
  'gochujang': Ingredient.pantry('고추장'),
  'sesame': Ingredient.pantry('참기름'),
  'lemon': Ingredient.pantry('레몬즙'),
  'mustard': Ingredient.pantry('홀그레인 머스터드'),
  'yellowmustard': Ingredient.pantry('옐로 머스터드'),
  'mayo': Ingredient.pantry('마요네즈'),
  'ketchup': Ingredient.pantry('케첩'),
  'bbq': Ingredient.pantry('바비큐소스'),
  'honey': Ingredient.pantry('꿀'),
  'maple': Ingredient.pantry('메이플시럽'),
  'chili': Ingredient.pantry('페퍼론치노'),
  'chilipowder': Ingredient.pantry('고춧가루'),
  'paprika': Ingredient.pantry('훈연 파프리카가루'),
  'vinegar': Ingredient.pantry('식초'),
  'balsamic': Ingredient.pantry('화이트발사믹'),
  'tomatosauce': Ingredient.pantry('토마토소스'),
  'tomatopaste': Ingredient.pantry('토마토페이스트'),
  'pesto': Ingredient.pantry('바질페스토'),
  'olive': Ingredient.pantry('그린올리브'),
  'parmesan': Ingredient.pantry('파마산가루'),
  'chickenpowder': Ingredient.pantry('치킨파우더'),
  'dill': Ingredient.pantry('딜'),
  'flour': Ingredient.pantry('밀가루'),
  'cocoa': Ingredient.pantry('코코아가루'),
  'darkchoco': Ingredient.pantry('다크초콜릿'),
  'chia': Ingredient.pantry('치아씨드'),
  'laver': Ingredient.pantry('김가루'),
};

/// 띄어쓰기와 대소문자를 무시하고 찾는다. 줄바꿈은 남겨 이름과 재료가 이어 붙지 않게.
String _plain(String s) => s.toLowerCase().replaceAll(' ', '');

class Dish {
  final String id;
  final Meal meal;
  final String name;
  final int minutes;

  /// 1인분 재료 — 재료 id 와 양. 양념은 0.
  /// 레시피에 있는 양념은 다 넣어 장볼 것에도 나오게 한다. 소금, 후추, 설탕은 뺀다.
  final Map<String, double> per1;

  /// 레시피를 올린 채널 — [kChannels] 의 이름.
  final String by;

  /// 그 채널의 레시피 글이나 영상. 누르면 새 탭으로 열린다.
  final String url;

  /// 완성된 음식 사진. `https://` 로 시작하면 그 주소, 아니면 계정 비공개 폴더의 파일이다.
  /// 남의 영상에서 뽑은 화면은 공개 저장소인 여기에 넣지 않고 비공개 폴더에 올린다.
  final String photo;

  const Dish(this.id, this.meal, this.name, this.minutes, this.per1,
      {required this.by, required this.url, required this.photo});

  double get protein => per1.entries
      .fold(0, (s, e) => s + e.value * kIngredients[e.key]!.protein);

  bool get isVideo =>
      url.contains('instagram.com') || url.contains('youtube.com');

  bool get isPrivatePhoto => !photo.startsWith('https://');

  /// 이름, 재료, 채널에서 찾는다. 여러 낱말이면 모두 있어야 한다.
  bool matches(String query) {
    final text = _plain([
      name,
      by,
      kChannels[by] ?? '',
      for (final id in per1.keys) kIngredients[id]!.name,
    ].join('\n'));
    return query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .every((word) => text.contains(word));
  }
}

const _man = 'https://www.10000recipe.com/recipe';
const _pic = 'https://recipe1.ezmember.co.kr/cache/recipe';
const _reel = 'https://www.instagram.com/reel';

/// 레이방피트니스 «하루 총 단백질 180g 섭취 식단». 메뉴마다 나오는 때가 다르다.
const _rayDay = 'https://www.youtube.com/watch?v=DdpIRfKFebk';

/// 레이방피트니스 «3개월 주3회 이상 2천 칼로리». 하루 세 끼가 한 릴스에 나온다.
const _ray2000 = '$_reel/Df_kZdIBdWb/';

/// 끼니 안에서는 이 순서로 나온다. 처음 화면에는 끼니마다 앞의 몇 개만 보이니
/// 자주 해 먹을 것과 여러 채널이 앞에 오게 둔다.
/// 영상에 양이 안 나온 재료는 어림값이다. 화면에 단백질이 적혀 있으면 거기에 맞췄다.
const kDishes = <Dish>[
  Dish('rayburrito', Meal.breakfast, '스크램블 에그 치즈 부리또', 10,
      {'tortilla': 1, 'egg': 2, 'mozzarella': 40, 'mushroom': 40, 'oil': 0},
      by: kRaybang,
      url: '$_rayDay&t=3s',
      photo: 'cook/rayburrito.jpg'),
  Dish('smoothiebowl', Meal.breakfast, '요거트 스무디볼', 5,
      {'yogurt': 150, 'blueberry': 100, 'banana': 0.5, 'nuts': 15},
      by: kMangae,
      url: '$_man/7062338',
      photo: '$_pic/2025/09/10/9f1024ef3a6d3212d7ebb7973d50eff71_m.jpg'),
  Dish('raychickenrice', Meal.breakfast, '닭다리살 달걀 밥 한 접시', 20,
      {'rice': 1, 'thigh': 200, 'egg': 2, 'broccoli': 100, 'oil': 0},
      by: kRaybang,
      url: _ray2000,
      photo: 'cook/raychickenrice.jpg'),
  Dish('dillegg', Meal.breakfast, '딜 버터 터키쉬 에그', 15,
      {
        'egg': 2, 'yogurt': 130, 'bread': 1, 'butter': 0, 'garlic': 0, //
        'paprika': 0, 'dill': 0,
      },
      by: '맛똑똑',
      url: '$_reel/Dc-9XEShnCW/',
      photo: 'cook/dillegg.jpg'),
  Dish('raybagel', Meal.breakfast, '달걀 치즈 베이글 샌드위치', 5,
      {
        'bagel': 1, 'egg': 3, 'cheddar': 20, 'creamcheese': 10, 'mayo': 0, //
        'ketchup': 0,
      },
      by: kRaybang,
      url: '$_reel/DgB8dXShPrW/',
      photo: 'cook/raybagel.jpg'),
  Dish('carrotegg', Meal.breakfast, '당근라페 스크램블 접시', 20,
      {
        'egg': 2, 'carrot': 0.5, 'bread': 1, 'oil': 0, 'butter': 0, //
        'lemon': 0, 'mustard': 0, 'honey': 0, 'balsamic': 0, 'olive': 0,
      },
      by: kThursday,
      url: '$_reel/DTfxjljE2vM/',
      photo: 'cook/carrotegg.jpg'),
  Dish('burrito', Meal.breakfast, '달걀 치즈 부리또', 10,
      {'tortilla': 1, 'egg': 2, 'mozzarella': 40, 'mushroom': 40, 'oil': 0},
      by: kMangae,
      url: '$_man/7076837',
      photo: '$_pic/2026/05/28/fedc822892ef0e44494a5ea97a012efd1_m.jpg'),
  Dish('rayavocado', Meal.breakfast, '아보카도 스무디', 5,
      {'avocado': 1, 'banana': 0.5, 'milk': 200, 'powder': 1, 'honey': 0},
      by: kRaybang,
      url: '$_reel/Df1CZcFTMZA/',
      photo: 'cook/rayavocado.jpg'),
  Dish('avotomato', Meal.breakfast, '아보카도 토마토 토스트', 10,
      {
        'bread': 1, 'avocado': 0.5, 'tomato': 40, 'creamcheese': 20, //
        'oil': 0, 'butter': 0, 'chili': 0,
      },
      by: '톡톡팜스',
      url: '$_reel/DSCgtuVkeQT/',
      photo: 'cook/avotomato.jpg'),
  Dish('salmonopen', Meal.breakfast, '그릭 연어 오픈샌드위치', 10,
      {
        'bread': 2, 'smoked': 80, 'yogurt': 60, 'cucumber': 0.25, //
        'onion': 0.1, 'lemon': 0, 'dill': 0,
      },
      by: '후디스 그릭 요거트',
      url: '$_reel/DbC8-l1OTth/',
      photo: 'cook/salmonopen.jpg'),
  Dish('garlicyogurt', Meal.breakfast, '갈릭 요거트 달걀', 15,
      {'egg': 2, 'yogurt': 100, 'bread': 1, 'oil': 0, 'garlic': 0, 'lemon': 0},
      by: '쭌맘쿡',
      url: '$_reel/DYCOmKPTJ8w/',
      photo: 'cook/garlicyogurt.jpg'),
  Dish('applebrie', Meal.breakfast, '사과 브리치즈 오픈샌드위치', 10,
      {
        'bread': 2, 'apple': 0.5, 'brie': 50, 'arugula': 15, 'nuts': 10, //
        'oil': 0, 'lemon': 0, 'mustard': 0, 'mayo': 0, 'honey': 0,
      },
      by: '델리 테이블',
      url: '$_reel/DQJzbV2j0EC/',
      photo: 'cook/applebrie.jpg'),
  Dish('pancake', Meal.breakfast, '바나나 팬케이크', 10,
      {'banana': 1, 'egg': 2, 'yogurt': 50, 'blueberry': 50, 'oil': 0},
      by: kMangae,
      url: '$_man/6833897',
      photo: '$_pic/2015/09/08/eb9a1e77ad94fa38a4dfbabdaf37dde81_m.jpg'),
  Dish('turkish', Meal.breakfast, '터키쉬 에그', 15,
      {
        'egg': 2, 'yogurt': 100, 'bread': 1, 'garlic': 0, 'oil': 0, //
        'chili': 0, 'lemon': 0,
      },
      by: kMangae,
      url: '$_man/7080889',
      photo: '$_pic/2026/08/05/78924a68e717e24019e7d2007f46d5891_m.jpg'),
  Dish('avotoast', Meal.breakfast, '아보카도 달걀 토스트', 10,
      {
        'bread': 2, 'avocado': 0.5, 'egg': 1, 'tomato': 50, 'oil': 0, //
        'lemon': 0,
      },
      by: kMangae,
      url: '$_man/6913870',
      photo: '$_pic/2019/06/12/e1f9d36573bcb33ae785bf22b9694dda1_m.jpg'),
  Dish('salmonsand', Meal.breakfast, '그릭 연어 샌드위치', 10,
      {'bread': 2, 'smoked': 60, 'yogurt': 50, 'cucumber': 0.25, 'lemon': 0},
      by: kMangae,
      url: '$_man/7043956',
      photo: '$_pic/2025/02/03/b949939440baeae4e88760ee40130bdf1_m.jpg'),
  Dish('applesand', Meal.breakfast, '사과 달걀 요거트 샌드', 10,
      {
        'bread': 2, 'egg': 1, 'yogurt': 80, 'apple': 0.5, 'lemon': 0, //
        'mustard': 0, 'oil': 0,
      },
      by: kMangae,
      url: '$_man/7065850',
      photo: '$_pic/2025/11/06/36e951f6def39b3049be03af92e44dd01_m.jpg'),
  Dish('frittata', Meal.breakfast, '단호박 시금치 프리타타', 35,
      {
        'egg': 2, 'pumpkin': 0.25, 'onion': 0.5, 'spinach': 30, 'tomato': 40, //
        'ricotta': 40, 'oil': 0, 'butter': 0,
      },
      by: kThursday,
      url: '$_reel/Dfjjmr9BYGN/',
      photo: 'cook/frittata.jpg'),
  Dish('chickensand', Meal.lunch, '닭가슴살 샌드위치', 15,
      {'bread': 2, 'chicken': 100, 'cabbage': 50, 'yogurt': 30, 'mustard': 0},
      by: kMangae,
      url: '$_man/7049134',
      photo: '$_pic/2025/04/02/aa0cfe3d9aec72273ce52635921f206f1_m.jpg'),
  Dish('raybeefpotato', Meal.lunch, '우둔살 감자 브로콜리', 25,
      {'round': 200, 'potato': 2.25, 'broccoli': 100, 'oil': 0},
      by: kRaybang,
      url: _ray2000,
      photo: 'cook/raybeefpotato.jpg'),
  Dish('carrotsand', Meal.lunch, '사과 당근라페 샌드위치', 25,
      {
        'bread': 2, 'carrot': 0.5, 'apple': 0.25, 'burrata': 0.5, //
        'arugula': 15, 'oil': 0, 'lemon': 0, 'mustard': 0, 'honey': 0, //
        'balsamic': 0,
      },
      by: kThursday,
      url: '$_reel/DZVECHlTtX6/',
      photo: 'cook/carrotsand.jpg'),
  Dish('tunabibim', Meal.lunch, '참치 양배추 비빔밥', 10,
      {
        'rice': 1, 'tuna': 1, 'cabbage': 80, 'egg': 1, 'garlic': 0, //
        'chilipowder': 0, 'vinegar': 0, 'laver': 0,
      },
      by: kMangae,
      url: '$_man/7041411',
      photo: '$_pic/2024/12/20/92e852b053631b60bf0e2a5f262fcec81_m.jpg'),
  Dish('rayphilly', Meal.lunch, '필리 치즈 스테이크 샌드위치', 20,
      {
        'hotdogbun': 1, 'groundbeef': 70, 'mozzarella': 20, //
        'greenpepper': 0.25, 'onion': 0.25, 'butter': 0, 'garlicpowder': 0,
      },
      by: kRaybang,
      url: '$_reel/DfYoKDDzKUR/',
      photo: 'cook/rayphilly.jpg'),
  Dish('eggtomato', Meal.lunch, '에그인헬', 20,
      {
        'egg': 2, 'bigtomato': 2, 'onion': 0.25, 'mozzarella': 30, //
        'milk': 25, 'bread': 2, 'chilipowder': 0, 'tomatopaste': 0,
      },
      by: '다솔쿠',
      url: '$_reel/Da4yAyxy7qS/',
      photo: 'cook/eggtomato.jpg'),
  Dish('raypizza', Meal.lunch, '하와이안 피자', 20,
      {
        'pita': 1, 'chicken': 60, 'pineapple': 50, 'onion': 0.25, //
        'mozzarella': 20, 'cheddar': 20, 'bbq': 0,
      },
      by: kRaybang,
      url: '$_reel/DhH9JqJT2Ko/',
      photo: 'cook/raypizza.jpg'),
  Dish('chickenbowl', Meal.lunch, '닭가슴살 부리또볼', 15,
      {
        'rice': 1, 'chicken': 120, 'avocado': 0.5, 'tomato': 60, //
        'cabbage': 50, 'onion': 0.25, 'lemon': 0, 'oil': 0,
      },
      by: kMangae,
      url: '$_man/6970066',
      photo: '$_pic/2021/12/02/5745f90a7bc94804273b0c64f24144dc1_m.jpg'),
  Dish('cabbagesand', Meal.lunch, '양배추 달걀 샌드위치', 10,
      {'bread': 2, 'egg': 2, 'yogurt': 60, 'cabbage': 100, 'lemon': 0},
      by: kMangae,
      url: '$_man/7038089',
      photo: '$_pic/2024/11/07/e6c35b620a5909ab8b1f961db1b3ed5a1_m.jpg'),
  Dish('raysoup', Meal.lunch, '브로콜리 체다 치즈 수프', 15,
      {
        'milk': 200, 'broccoli': 100, 'carrot': 0.25, 'ricotta': 40, //
        'cheddar': 25, 'chickenpowder': 0,
      },
      by: kRaybang,
      url: '$_reel/Dg9dPmeTLOI/',
      photo: 'cook/raysoup.jpg'),
  Dish('poke', Meal.lunch, '연어 포케', 10,
      {
        'rice': 1, 'smoked': 80, 'avocado': 0.5, 'cucumber': 0.5, 'soy': 0, //
        'garlic': 0, 'sesame': 0,
      },
      by: kMangae,
      url: '$_man/6890153',
      photo: '$_pic/2018/05/23/52f7e7a0573f97d5f819ab69bac0b8aa1_m.jpg'),
  Dish('raysalad', Meal.lunch, '치즈 감자샐러드', 35,
      {
        'potato': 2, 'egg': 2, 'yogurt': 150, 'mozzarella': 40, 'butter': 0, //
        'yellowmustard': 0,
      },
      by: kRaybang,
      url: '$_reel/De-UDxKzDz1/',
      photo: 'cook/raysalad.jpg'),
  Dish('pumpkinsand', Meal.lunch, '단호박 리코타 샌드위치', 20,
      {
        'bread': 2, 'pumpkin': 0.25, 'ricotta': 50, 'bigtomato': 0.25, //
        'slicecheese': 2, 'arugula': 10, 'nuts': 10, 'creamcheese': 15, //
        'lemon': 0, 'honey': 0,
      },
      by: 'Aera choi',
      url: '$_reel/DJtGM5OuHYJ/',
      photo: 'cook/pumpkinsand.jpg'),
  Dish('potatosoup', Meal.lunch, '두유 감자수프', 20,
      {
        'potato': 1, 'onion': 0.25, 'soymilk': 200, 'slicecheese': 1, //
        'bread': 1, 'oil': 0, 'butter': 0, 'parmesan': 0,
      },
      by: '이지테이블',
      url: '$_reel/DY1khrkPezM/',
      photo: 'cook/potatosoup.jpg'),
  Dish('burratasalad', Meal.lunch, '토마토 부라타 샐러드', 15,
      {
        'bigtomato': 1, 'burrata': 1, 'bread': 1, 'oil': 0, 'lemon': 0, //
        'pesto': 0,
      },
      by: '박민혁셰프',
      url: '$_reel/C9ga1KoBKtq/',
      photo: 'cook/burratasalad.jpg'),
  Dish('persimmon', Meal.lunch, '구운 감 샐러드', 20,
      {
        'persimmon': 1, 'burrata': 0.5, 'hamon': 20, 'oil': 0, 'lemon': 0, //
        'honey': 0, 'balsamic': 0,
      },
      by: kThursday,
      url: '$_reel/DgB9R92RIAf/',
      photo: 'cook/persimmon.jpg'),
  Dish('proteindrink', Meal.snack, '단백질 음료', 0,
      {'shake': 1},
      by: kRaybang,
      url: '$_rayDay&t=8s',
      photo: 'cook/proteindrink.jpg'),
  Dish('yogurtberry', Meal.snack, '그릭요거트와 블루베리', 3,
      {'yogurt': 150, 'blueberry': 50, 'honey': 0},
      by: kMangae,
      url: '$_man/7071321',
      photo: '$_pic/2026/02/10/699c2f3a75bd3e31c1a9d97c11f1a33c1_m.jpg'),
  Dish('rayquesadilla', Meal.snack, '치즈 퀘사디아', 10,
      {'tortilla': 2, 'mozzarella': 100, 'honey': 0},
      by: kRaybang,
      url: '$_reel/DgZmGFYh4wG/',
      photo: 'cook/rayquesadilla.jpg'),
  Dish('bananasmoothie', Meal.snack, '바나나 요거트 스무디', 3,
      {'milk': 200, 'banana': 1, 'yogurt': 100},
      by: kMangae,
      url: '$_man/6848621',
      photo: '$_pic/2024/01/27/recipe20240127e324b3d70579d5e0b661156d207acaea_m.jpg'),
  Dish('raytropical', Meal.snack, '트로피칼 그릭요거트 볼', 5,
      {
        'yogurt': 200, 'banana': 0.5, 'blueberry': 100, 'mango': 80, //
        'raspberry': 40, 'chia': 0, 'honey': 0,
      },
      by: kRaybang,
      url: '$_reel/DfqkEpMzxUW/',
      photo: 'cook/raytropical.jpg'),
  Dish('applenuts', Meal.snack, '사과 땅콩버터', 3,
      {'apple': 0.5, 'peanutbutter': 30, 'oil': 0, 'lemon': 0},
      by: kMangae,
      url: '$_man/7037494',
      photo: '$_pic/2024/10/31/d6b2a20e24c380a1f53a0e96244462ab1_m.jpg'),
  Dish('boiledegg', Meal.snack, '삶은 달걀', 12,
      {'egg': 2},
      by: kMangae,
      url: '$_man/6850255',
      photo: '$_pic/2016/05/31/bcf58d6ab3dce24b67eee0f912c8e3001_m.jpg'),
  Dish('rayblueberry', Meal.snack, '블루베리 스무디', 5,
      {
        'blueberry': 150, 'banana': 1, 'milk': 240, 'powder': 1, //
        'peanutbutter': 15,
      },
      by: kRaybang,
      url: '$_reel/DfQZJsdTqTx/',
      photo: 'cook/rayblueberry.jpg'),
  Dish('sweetpotato', Meal.snack, '고구마와 우유', 15,
      {'sweetpotato': 150, 'milk': 200},
      by: kMangae,
      url: '$_man/7065558',
      photo: '$_pic/2025/10/31/c08c8c0fec0b343308e08dea2ab276d31_m.jpg'),
  Dish('raybrownie', Meal.snack, '초코 브라우니', 5,
      {
        'egg': 1, 'yogurt': 60, 'powder': 1, 'cocoa': 0, 'darkchoco': 0, //
        'maple': 0,
      },
      by: kRaybang,
      url: '$_reel/DhALGLgTArv/',
      photo: 'cook/raybrownie.jpg'),
  Dish('dutchbaby', Meal.snack, '더치베이비', 35,
      {
        'egg': 1, 'milk': 60, 'yogurt': 20, 'strawberry': 50, //
        'blueberry': 30, 'butter': 0, 'honey': 0, 'flour': 0,
      },
      by: '투민맘',
      url: '$_reel/DGfGxogShMa/',
      photo: 'cook/dutchbaby.jpg'),
  Dish('raypotato', Meal.snack, '에어프라이어 감자', 25,
      {'potato': 2, 'oil': 0},
      by: kRaybang,
      url: '$_reel/DgG9tLlhNB6/',
      photo: 'cook/raypotato.jpg'),
  Dish('frenchtoast', Meal.snack, '통식빵 프렌치토스트', 40,
      {
        'bread': 1.5, 'egg': 1, 'milk': 50, 'strawberry': 50, 'oil': 0, //
        'butter': 0,
      },
      by: '희원홈',
      url: '$_reel/C1qb1xepfu9/',
      photo: 'cook/frenchtoast.jpg'),
  Dish('raybeefrice', Meal.dinner, '치맛살 현미볶음밥', 15,
      {'rice': 1, 'steak': 150, 'oil': 0, 'garlic': 0, 'soy': 0},
      by: kRaybang,
      url: '$_rayDay&t=11s',
      photo: 'cook/raybeefrice.jpg'),
  Dish('salmonbroccoli', Meal.dinner, '연어구이와 브로콜리', 30,
      {
        'rice': 1, 'salmon': 125, 'broccoli': 100, 'oil': 0, 'garlic': 0, //
        'lemon': 0,
      },
      by: kMangae,
      url: '$_man/6864399',
      photo: '$_pic/2017/01/26/1e3b1085ca6b7f2ca6315f020d09532b1_m.jpg'),
  Dish('rayyogurtbowl', Meal.dinner, '바나나 아몬드 그릭요거트볼', 5,
      {
        'yogurt': 250, 'banana': 1, 'blueberry': 100, 'powder': 1, //
        'almond': 18, 'honey': 0,
      },
      by: kRaybang,
      url: _ray2000,
      photo: 'cook/rayyogurtbowl.jpg'),
  Dish('chickenspicy', Meal.dinner, '닭가슴살 닭갈비', 20,
      {
        'rice': 1, 'chicken': 120, 'cabbage': 150, 'onion': 0.25, 'oil': 0, //
        'garlic': 0, 'soy': 0, 'mirin': 0, 'gochujang': 0, 'chilipowder': 0,
      },
      by: kMangae,
      url: '$_man/6894317',
      photo: '$_pic/2018/08/17/91378ecc79be8adddbdf03634f0885201_m.jpg'),
  Dish('rayjjapa', Meal.dinner, '살치살 짜파게티', 15,
      {
        'jjapa': 1, 'chuckflap': 180, 'enoki': 50, 'carrot': 0.25, //
        'sprout': 100, 'chili': 0,
      },
      by: kRaybang,
      url: '$_reel/DhUh0vUTkSY/',
      photo: 'cook/rayjjapa.jpg'),
  Dish('raypasta', Meal.dinner, '닭안심 토마토 파스타', 25,
      {
        'pasta': 90, 'tenderloin': 160, 'onion': 0.25, 'garlic': 0, 'oil': 0, //
        'tomatosauce': 0, 'parmesan': 0,
      },
      by: kRaybang,
      url: '$_reel/Df8H2zyTqAd/',
      photo: 'cook/raypasta.jpg'),
  Dish('beefrice', Meal.dinner, '소고기 현미볶음밥', 15,
      {
        'rice': 1, 'beef': 120, 'egg': 1, 'onion': 0.25, 'garlic': 0, //
        'soy': 0, 'oil': 0,
      },
      by: kMangae,
      url: '$_man/6879822',
      photo: '$_pic/2017/11/20/b8c6ee5914a0b367151f7a294fa1b9d91_m.jpg'),
  Dish('raytofunoodle', Meal.dinner, '두부면 볶음면', 20,
      {
        'tofunoodle': 1, 'thigh': 200, 'shrimp': 60, 'cabbage': 80, //
        'enoki': 50, 'sprout': 100, 'oil': 0, 'garlic': 0, 'chili': 0, //
        'oyster': 0,
      },
      by: kRaybang,
      url: '$_reel/DgzozTqzNRK/',
      photo: 'cook/raytofunoodle.jpg'),
  Dish('beefmushroom', Meal.dinner, '소고기 버섯덮밥', 15,
      {
        'rice': 1, 'beef': 120, 'mushroom': 100, 'onion': 0.25, 'garlic': 0, //
        'soy': 0, 'sesame': 0, 'oil': 0,
      },
      by: kMangae,
      url: '$_man/6980546',
      photo: '$_pic/2022/06/03/85eafbf8a7823bd77004cf44807db5061_m.jpg'),
  Dish('shrimprice', Meal.dinner, '새우 마늘볶음밥', 15,
      {
        'rice': 1, 'shrimp': 120, 'egg': 1, 'broccoli': 50, 'garlic': 0, //
        'soy': 0, 'oil': 0,
      },
      by: kMangae,
      url: '$_man/6904297',
      photo: '$_pic/2019/01/14/2be2c349d962f3ec18c37208e87390e81_m.jpg'),
  Dish('raygamsosae', Meal.dinner, '감자 소시지 새우볶음', 25,
      {
        'shrimp': 120, 'sausage': 100, 'potato': 2, 'bellpepper': 0.5, //
        'cabbage': 80, 'butter': 0, 'garlic': 0,
      },
      by: kRaybang,
      url: '$_reel/DgoNymhTax-/',
      photo: 'cook/raygamsosae.jpg'),
  Dish('quesadilla', Meal.dinner, '닭가슴살 퀘사디아', 15,
      {
        'tortilla': 2, 'chicken': 100, 'mozzarella': 50, 'onion': 0.25, //
        'tomatosauce': 0, 'oil': 0,
      },
      by: kMangae,
      url: '$_man/6871908',
      photo: '$_pic/2017/06/28/e82cd874794757d190408dcc9bc39aa41_m.jpg'),
  Dish('tofumushroom', Meal.dinner, '두부 버섯 달걀덮밥', 15,
      {
        'rice': 1, 'tofu': 0.5, 'mushroom': 60, 'egg': 1, 'soy': 0, //
        'sesame': 0, 'oil': 0,
      },
      by: kMangae,
      url: '$_man/7051510',
      photo: '$_pic/2025/04/29/a28e36b2ffb3c948698ab202efaa099c1_m.jpg'),
];

final kDishById = {for (final d in kDishes) d.id: d};

/// «추천 메뉴 담기» — 부리또, 닭가슴살 샌드위치, 단백질 음료, 소고기 볶음밥을 바탕으로
/// 끼니마다 하나씩 더해 번갈아 먹는다.
const kStarter = [
  'burrito', 'smoothiebowl', 'chickensand', 'tunabibim', //
  'proteindrink', 'yogurtberry', 'beefrice', 'salmonbroccoli',
];
