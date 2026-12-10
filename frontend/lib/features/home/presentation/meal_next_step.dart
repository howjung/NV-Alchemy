import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/api/auth_api.dart';
import '../../../core/api/record_api.dart' show refreshPoints;
import '../../../core/state/body_metrics.dart';
import '../../../core/state/crew_refresh.dart';
import '../../../core/state/meal_gap.dart';
import '../../../core/state/my_posts.dart';
import '../../../core/widgets/app_overlays.dart';
import '../../social/presentation/social_tab.dart' show SocialComposeScreen;
import 'home_meal_sheet.dart' show HomeMeal;

/// 식단 저장에 성공한 뒤 부르는 콜백. [context]는 알림을 띄울 탭의 context.
typedef MealDone = void Function(
  BuildContext context,
  String mealType,
  String done,
);

/// 오늘 식단으로 가장 부족한 영양소(없으면 null).
MealGap? todayMealGap(Map<String, HomeMeal> todayMeals) {
  int total(int i) => todayMeals.values.fold(
    0,
    (sum, meal) => sum + (int.tryParse(meal.values[i]) ?? 0),
  );
  return mealGap(
    kcal: total(1),
    carbs: total(2),
    protein: total(3),
    fat: total(4),
    calorieGoal: calorieGoal,
    goals: macroGoals,
  );
}

/// 방금 저장한 끼니가 골라진 크루 식단 인증 화면을 열고, 올리면 크루 글·포인트를 새로 받는다.
Future<void> certifyMeal(BuildContext context, String mealType) async {
  if (!context.mounted) return;
  final result = await Navigator.of(context)
      .push<
        ({String caption, String meal, String visibility, Uint8List? photo})
      >(
        MaterialPageRoute(
          builder: (_) => SocialComposeScreen(
            inCrew: true,
            forCrew: true,
            initialMeal: mealType,
          ),
        ),
      );
  if (result == null || !context.mounted) return;
  try {
    await addMyPost(
      caption: result.caption,
      meal: result.meal,
      visibility: result.visibility,
      crew: true,
      photo: result.photo,
    );
  } on ApiException catch (e) {
    if (context.mounted) showAppToast(context, e.message);
    return;
  }
  if (context.mounted) showAppToast(context, '게시물을 올렸어요.');
  // 소셜 탭이 내 크루(연속 인증 수·이번 주 리워드·인증 글)를 다시 받는다
  requestCrewRefresh();
  refreshPoints().catchError((_) {}); // 크루 리워드가 잔액에 들어간다
}
