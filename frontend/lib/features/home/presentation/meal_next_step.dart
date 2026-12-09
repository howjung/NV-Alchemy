import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/api/auth_api.dart';
import '../../../core/api/record_api.dart' show refreshPoints;
import '../../../core/state/body_metrics.dart';
import '../../../core/state/crew_refresh.dart';
import '../../../core/state/meal_gap.dart';
import '../../../core/state/my_posts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_overlays.dart';
import '../../../core/widgets/app_screen_frame.dart';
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

/// 식단 저장 직후 알림. 다음 행동이 있으면 버튼을 붙인다.
/// - 부족한 영양만: "단백질 40g 부족해요" [추천 보기]
/// - 크루만: "점심 식단을 기록했어요" [크루에 인증하기]
/// - 둘 다: "단백질 40g 부족해요" [다음 할 일] → 두 가지를 고르는 시트
/// - 둘 다 없으면 [done]만.
void showMealNextStep(
  BuildContext context, {
  required Map<String, HomeMeal> todayMeals,
  required String mealType,
  required String done,
  required bool inCrew,
  required VoidCallback onOpenRecs,
}) {
  final gap = todayMealGap(todayMeals);
  void certify() => certifyMeal(context, mealType);
  switch ((gap, inCrew)) {
    case (final gap?, true):
      showAppToast(
        context,
        '${gap.name} ${gap.grams}g 부족해요',
        actionLabel: '다음 할 일',
        onAction: () => _showNextSteps(
          context,
          gap: gap,
          mealType: mealType,
          onOpenRecs: onOpenRecs,
          onCertify: certify,
        ),
      );
    case (final gap?, false):
      showAppToast(
        context,
        '${gap.name} ${gap.grams}g 부족해요',
        actionLabel: '추천 보기',
        onAction: onOpenRecs,
      );
    case (null, true):
      showAppToast(context, done, actionLabel: '크루에 인증하기', onAction: certify);
    case (null, false):
      showAppToast(context, done);
  }
}

Future<void> _showNextSteps(
  BuildContext context, {
  required MealGap gap,
  required String mealType,
  required VoidCallback onOpenRecs,
  required VoidCallback onCertify,
}) async {
  if (!context.mounted) return;
  final choice = await showModalBottomSheet<String>(
    context: context,
    constraints: BoxConstraints(maxWidth: AppScreenFrame.figmaSize.width),
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                '다음 할 일',
                style: TextStyle(
                  color: AppTheme.primary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 8),
            ListTile(
              leading: const Icon(
                Icons.shopping_bag_outlined,
                color: AppTheme.primary,
              ),
              title: const Text('추천 상품 보기'),
              subtitle: Text('${gap.name} ${gap.grams}g을 채울 상품'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.pop(sheet, 'recs'),
            ),
            ListTile(
              leading: const Icon(
                Icons.camera_alt_outlined,
                color: AppTheme.primary,
              ),
              title: const Text('크루에 인증하기'),
              subtitle: Text('방금 기록한 $mealType 식단으로'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.pop(sheet, 'crew'),
            ),
          ],
        ),
      ),
    ),
  );
  switch (choice) {
    case 'recs':
      onOpenRecs();
    case 'crew':
      onCertify();
  }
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
