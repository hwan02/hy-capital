/// 요리 메뉴와 재료 — 메뉴를 더하거나 뺄 때 이 파일만 고친다.
///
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
  'beef': Ingredient('소고기 불고기감', 'g', 0.21, Shop.costco, freeze: true),
  'salmon': Ingredient('연어', 'g', 0.204, Shop.costco, freeze: true),
  'smoked': Ingredient('훈제연어', 'g', 0.183, Shop.costco, freeze: true),
  'shrimp': Ingredient('냉동 새우살', 'g', 0.136, Shop.costco),
  'yogurt': Ingredient('그릭요거트 무가당', 'g', 0.09, Shop.costco),
  'mozzarella': Ingredient('모차렐라 치즈', 'g', 0.238, Shop.costco, freeze: true),
  'tortilla': Ingredient('통밀 또띠아', '장', 4, Shop.costco, freeze: true),
  'blueberry': Ingredient('냉동 블루베리', 'g', 0.004, Shop.costco),
  'rice': Ingredient('현미밥', '공기', 6, Shop.costco),
  'tuna': Ingredient('참치캔', '캔', 25, Shop.costco),
  'shake': Ingredient('단백질 음료', '병', 20, Shop.costco),
  'nuts': Ingredient('견과', 'g', 0.21, Shop.costco),
  'bread': Ingredient('통밀식빵', '장', 5, Shop.mart, freeze: true),
  'milk': Ingredient('우유', 'ml', 0.032, Shop.mart),
  'tofu': Ingredient('두부', '모', 29, Shop.mart),
  'cabbage': Ingredient('양배추', 'g', 0.013, Shop.mart),
  'mushroom': Ingredient('양송이버섯', 'g', 0.031, Shop.mart),
  'onion': Ingredient('양파', '개', 2, Shop.mart),
  'broccoli': Ingredient('브로콜리', 'g', 0.028, Shop.mart),
  'cucumber': Ingredient('오이', '개', 1.3, Shop.mart),
  'tomato': Ingredient('방울토마토', 'g', 0.009, Shop.mart),
  'avocado': Ingredient('아보카도', '개', 3, Shop.mart),
  'banana': Ingredient('바나나', '개', 1.3, Shop.mart),
  'apple': Ingredient('사과', '개', 0.6, Shop.mart),
  'sweetpotato': Ingredient('고구마', 'g', 0.012, Shop.mart),
  'oil': Ingredient.pantry('올리브유'),
  'garlic': Ingredient.pantry('다진마늘'),
  'soy': Ingredient.pantry('간장'),
  'gochujang': Ingredient.pantry('고추장'),
  'sesame': Ingredient.pantry('참기름'),
  'lemon': Ingredient.pantry('레몬즙'),
  'mustard': Ingredient.pantry('홀그레인 머스터드'),
  'chili': Ingredient.pantry('페퍼론치노'),
  'chilipowder': Ingredient.pantry('고춧가루'),
  'vinegar': Ingredient.pantry('식초'),
  'tomatosauce': Ingredient.pantry('토마토소스'),
};

class Dish {
  final String id;
  final Meal meal;
  final String name;
  final int minutes;

  /// 1인분 재료 — 재료 id 와 양. 양념은 0.
  final Map<String, double> per1;

  /// 만드는 법 페이지. 만들 것이 없으면 null.
  /// 재료가 [per1] 과 비슷하고 로그인 없이 바로 열리는 것으로 고른다(인스타는 로그인 창이 가린다).
  /// 레시피에만 있는 양념은 [per1] 에 더해 장볼 것에도 나오게 한다. 소금, 후추, 설탕은 뺀다.
  final String? recipe;
  const Dish(this.id, this.meal, this.name, this.minutes, this.per1,
      {this.recipe});

  double get protein => per1.entries
      .fold(0, (s, e) => s + e.value * kIngredients[e.key]!.protein);
}

const kDishes = <Dish>[
  Dish('burrito', Meal.breakfast, '달걀 치즈 부리또', 10,
      {'tortilla': 1, 'egg': 2, 'mozzarella': 40, 'mushroom': 40, 'oil': 0},
      recipe: 'https://www.10000recipe.com/recipe/7076837'),
  Dish('smoothiebowl', Meal.breakfast, '요거트 스무디볼', 5,
      {'yogurt': 150, 'blueberry': 100, 'banana': 0.5, 'nuts': 15},
      recipe: 'https://www.10000recipe.com/recipe/7062338'),
  Dish('pancake', Meal.breakfast, '바나나 팬케이크', 10,
      {'banana': 1, 'egg': 2, 'yogurt': 50, 'blueberry': 50, 'oil': 0},
      recipe: 'https://www.10000recipe.com/recipe/6833897'),
  Dish('turkish', Meal.breakfast, '터키쉬 에그', 15, {
    'egg': 2, 'yogurt': 100, 'bread': 1, 'garlic': 0, 'oil': 0, 'chili': 0, //
    'lemon': 0,
  }, recipe: 'https://www.10000recipe.com/recipe/7080889'),
  Dish('avotoast', Meal.breakfast, '아보카도 달걀 토스트', 10,
      {'bread': 2, 'avocado': 0.5, 'egg': 1, 'tomato': 50, 'oil': 0, 'lemon': 0},
      recipe: 'https://www.10000recipe.com/recipe/6913870'),
  Dish('salmonsand', Meal.breakfast, '그릭 연어 샌드위치', 10,
      {'bread': 2, 'smoked': 60, 'yogurt': 50, 'cucumber': 0.25, 'lemon': 0},
      recipe: 'https://www.10000recipe.com/recipe/7043956'),
  Dish('applesand', Meal.breakfast, '사과 달걀 요거트 샌드', 10, {
    'bread': 2, 'egg': 1, 'yogurt': 80, 'apple': 0.5, 'lemon': 0, //
    'mustard': 0, 'oil': 0,
  }, recipe: 'https://www.10000recipe.com/recipe/7065850'),
  Dish('chickensand', Meal.lunch, '닭가슴살 샌드위치', 15,
      {'bread': 2, 'chicken': 100, 'cabbage': 50, 'yogurt': 30, 'mustard': 0},
      recipe: 'https://www.10000recipe.com/recipe/7049134'),
  Dish('chickenbowl', Meal.lunch, '닭가슴살 부리또볼', 15, {
    'rice': 1, 'chicken': 120, 'avocado': 0.5, 'tomato': 60, 'cabbage': 50, //
    'onion': 0.25, 'lemon': 0, 'oil': 0,
  }, recipe: 'https://www.10000recipe.com/recipe/6970066'),
  Dish('tunabibim', Meal.lunch, '참치 양배추 비빔밥', 10, {
    'rice': 1, 'tuna': 1, 'cabbage': 80, 'egg': 1, 'soy': 0, 'garlic': 0, //
    'chilipowder': 0, 'vinegar': 0, 'sesame': 0,
  }, recipe: 'https://www.10000recipe.com/recipe/7066881'),
  Dish('cabbagesand', Meal.lunch, '양배추 달걀 샌드위치', 10,
      {'bread': 2, 'egg': 2, 'yogurt': 60, 'cabbage': 100, 'lemon': 0},
      recipe: 'https://www.10000recipe.com/recipe/7038089'),
  Dish('poke', Meal.lunch, '연어 포케', 10, {
    'rice': 1, 'smoked': 80, 'avocado': 0.5, 'cucumber': 0.5, 'soy': 0, //
    'garlic': 0, 'sesame': 0,
  }, recipe: 'https://www.10000recipe.com/recipe/6890153'),
  Dish('proteindrink', Meal.snack, '단백질 음료', 0, {'shake': 1}),
  Dish('yogurtberry', Meal.snack, '그릭요거트와 블루베리', 2,
      {'yogurt': 150, 'blueberry': 50}),
  Dish('bananasmoothie', Meal.snack, '바나나 요거트 스무디', 3,
      {'milk': 200, 'banana': 1, 'yogurt': 100},
      recipe: 'https://www.10000recipe.com/recipe/6848621'),
  Dish('boiledegg', Meal.snack, '삶은 달걀', 12, {'egg': 2},
      recipe: 'https://www.10000recipe.com/recipe/6850255'),
  Dish('applenuts', Meal.snack, '사과와 견과', 2, {'apple': 0.5, 'nuts': 25}),
  Dish('sweetpotato', Meal.snack, '고구마와 우유', 15,
      {'sweetpotato': 150, 'milk': 200},
      recipe: 'https://www.10000recipe.com/recipe/7065558'),
  Dish('beefrice', Meal.dinner, '소고기 현미볶음밥', 15, {
    'rice': 1, 'beef': 120, 'egg': 1, 'onion': 0.25, 'garlic': 0, 'soy': 0, //
    'oil': 0,
  }, recipe: 'https://www.10000recipe.com/recipe/6879822'),
  Dish('beefmushroom', Meal.dinner, '소고기 버섯덮밥', 15, {
    'rice': 1, 'beef': 120, 'mushroom': 100, 'onion': 0.25, 'garlic': 0, //
    'soy': 0, 'sesame': 0, 'oil': 0,
  }, recipe: 'https://www.10000recipe.com/recipe/6980546'),
  Dish('salmonbroccoli', Meal.dinner, '연어구이와 브로콜리', 20,
      {'rice': 1, 'salmon': 125, 'broccoli': 100, 'lemon': 0, 'oil': 0},
      recipe: 'https://www.10000recipe.com/recipe/6883075'),
  Dish('shrimprice', Meal.dinner, '새우 마늘볶음밥', 15, {
    'rice': 1, 'shrimp': 120, 'egg': 1, 'broccoli': 50, 'garlic': 0, 'soy': 0, //
    'oil': 0,
  }, recipe: 'https://www.10000recipe.com/recipe/6904297'),
  Dish('chickenspicy', Meal.dinner, '매콤 닭가슴살 양배추볶음', 20, {
    'rice': 1, 'chicken': 120, 'cabbage': 150, 'onion': 0.25, 'gochujang': 0, //
    'chilipowder': 0, 'soy': 0, 'garlic': 0, 'sesame': 0, 'oil': 0,
  }, recipe: 'https://www.10000recipe.com/recipe/6885843'),
  Dish('quesadilla', Meal.dinner, '닭가슴살 퀘사디아', 15, {
    'tortilla': 2, 'chicken': 100, 'mozzarella': 50, 'onion': 0.25, //
    'tomatosauce': 0, 'oil': 0,
  }, recipe: 'https://www.10000recipe.com/recipe/6871908'),
  Dish('tofumushroom', Meal.dinner, '두부 버섯 달걀덮밥', 15, {
    'rice': 1, 'tofu': 0.5, 'mushroom': 60, 'egg': 1, 'soy': 0, 'sesame': 0, //
    'oil': 0,
  }, recipe: 'https://www.10000recipe.com/recipe/7051510'),
];

final kDishById = {for (final d in kDishes) d.id: d};

/// «추천 4끼 담기» — 부리또, 닭가슴살 샌드위치, 단백질 음료, 소고기 볶음밥을 바탕으로
/// 끼니마다 하나씩 더해 번갈아 먹는다.
const kStarter = [
  'burrito', 'smoothiebowl', 'chickensand', 'tunabibim', //
  'proteindrink', 'yogurtberry', 'beefrice', 'salmonbroccoli',
];
