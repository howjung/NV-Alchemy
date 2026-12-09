/// 오늘 가장 부족한 영양소. 식단 저장 직후 "단백질 40g 부족해요" 알림에 쓴다.
typedef MealGap = ({String name, int grams});

/// 목표의 이 비율 이상 남아야 "부족해요"라고 말한다.
const mealGapRatio = .3;

/// 먹은 양([kcal]·[carbs]·[protein]·[fat])과 하루 목표로 가장 부족한 영양소를 고른다.
/// 칼로리를 이미 다 채웠거나, 어느 영양소도 목표의 30% 이상 남지 않았으면 null.
/// 남은 비율이 같으면 단백질 → 탄수화물 → 지방 순서로 고른다.
MealGap? mealGap({
  required int kcal,
  required int carbs,
  required int protein,
  required int fat,
  required int calorieGoal,
  required ({int carbs, int protein, int fat}) goals,
}) {
  if (calorieGoal <= 0 || kcal >= calorieGoal) return null;
  MealGap? best;
  var bestRatio = mealGapRatio;
  for (final (name, goal, eaten) in [
    ('단백질', goals.protein, protein),
    ('탄수화물', goals.carbs, carbs),
    ('지방', goals.fat, fat),
  ]) {
    if (goal <= 0) continue;
    final left = goal - eaten;
    final ratio = left / goal;
    if (ratio >= bestRatio && (best == null || ratio > bestRatio)) {
      best = (name: name, grams: left);
      bestRatio = ratio;
    }
  }
  return best;
}
