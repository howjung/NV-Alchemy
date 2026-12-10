import 'dart:convert';

import 'package:capstone/core/api/auth_api.dart';
import 'package:capstone/core/state/meal_gap.dart';
import 'package:capstone/core/state/shop_cart.dart';
import 'package:capstone/core/state/shop_recs.dart';
import 'package:capstone/core/state/user_data.dart';
import 'package:capstone/features/home/presentation/home_meal_sheet.dart';
import 'package:capstone/features/home/presentation/home_screens.dart';
import 'package:capstone/features/home/presentation/meal_next_step.dart';
import 'package:capstone/features/records/presentation/records_tab.dart';
import 'package:capstone/features/shop/presentation/shop_tab.dart';
import 'package:capstone/features/social/presentation/post_detail_screen.dart'
    show resetPostStore;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

// 묶음 D: 식단 저장 직후 다음 행동(부족한 영양 → 추천 보기, 크루 → 인증하기).

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

const _goals = (carbs: 100, protein: 100, fat: 100);

MealGap? _gap({int kcal = 0, int carbs = 0, int protein = 0, int fat = 0}) =>
    mealGap(
      kcal: kcal,
      carbs: carbs,
      protein: protein,
      fat: fat,
      calorieGoal: 2000,
      goals: _goals,
    );

final _today = DateTime(2026, 12, 9);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'access_token': 't'});
    resetUserData();
    resetPostStore();
    shopRecs.clear();
    shopCart.clear();
    signedIn = false;
    apiClient = MockClient((_) async => _json({'message': 'not found'}, 404));
  });

  tearDown(() => signedIn = false);

  group('가장 부족한 영양소(mealGap)', () {
    test('목표 대비 가장 많이 남은 영양소를 고른다', () {
      expect(_gap(carbs: 90, protein: 50, fat: 80), (name: '단백질', grams: 50));
      expect(_gap(carbs: 20, protein: 50, fat: 80), (name: '탄수화물', grams: 80));
    });

    test('30% 이상 남아야 부족하다고 말한다(경계값)', () {
      expect(_gap(carbs: 70, protein: 80, fat: 80), (name: '탄수화물', grams: 30));
      expect(_gap(carbs: 71, protein: 80, fat: 80), isNull);
    });

    test('남은 비율이 같으면 단백질 → 탄수화물 → 지방', () {
      expect(_gap(), (name: '단백질', grams: 100));
      expect(_gap(protein: 50, carbs: 40, fat: 40), (name: '탄수화물', grams: 60));
    });

    test('칼로리를 다 채웠으면 말하지 않는다', () {
      expect(_gap(kcal: 2000), isNull);
      expect(_gap(kcal: 2500), isNull);
    });
  });

  group('저장 직후 코치 카드 ([보강·하우정] 다음 행동 + 코치 카드)', () {
    // 로그인 전 예시 화면(서버 없이 바로 반영)에서 홈 저녁 식단을 저장한다
    Future<void> saveDinner(WidgetTester tester, List<String> values) async {
      tester.view.physicalSize = const Size(402, 874);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: MainShell()));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('저녁').first);
      await tester.tap(find.text('저녁').first);
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      for (var i = 0; i < values.length; i++) {
        await tester.enterText(fields.at(i), values[i]);
      }
      await tester.pump();
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();
      // 먼저 완료 토스트(카드는 아직 화면 밖)
      expect(find.text('저녁 식단을 기록했어요').hitTestable(), findsOneWidget);
      await tester.pump(const Duration(seconds: 2)); // 2초 뒤 카드가 올라온다
      await tester.pumpAndSettle();
    }

    testWidgets('부족한 영양을 카드로 알리고 [추천 보기] → 쇼핑 탭', (tester) async {
      await saveDinner(tester, ['두부 샐러드']);
      expect(find.text('✦ AI 코치'), findsOneWidget);
      expect(find.textContaining('g 부족해요'), findsOneWidget);
      expect(find.text('크루 인증'), findsNothing); // 로그인 전에는 크루가 없다
      await tester.tap(find.text('추천 보기'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        3,
      );
      await tester.pump(const Duration(seconds: 9));
    });

    testWidgets('목표를 다 채웠으면 완료 문구, 8초 뒤 내려간다', (tester) async {
      await saveDinner(tester, ['한상 차림', '2400', '360', '160', '90']);
      expect(find.text('✦ AI 코치'), findsOneWidget);
      expect(find.textContaining('g 부족해요'), findsNothing);
      await tester.pump(const Duration(seconds: 8));
      await tester.pumpAndSettle();
      expect(find.text('물어보기').hitTestable(), findsNothing);
    });

    testWidgets('크루 인증: 방금 끼니가 골라진 인증 화면', (tester) async {
      tester.view.physicalSize = const Size(402, 874);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => certifyMeal(context, '저녁'),
                child: const Text('인증'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('인증'));
      await tester.pumpAndSettle();
      expect(find.text('식단 인증'), findsOneWidget);
      expect(find.text('저녁'), findsOneWidget);
    });
  });

  group('기록 탭', () {
    late List<String> done;
    late Map<DateTime, Map<String, HomeMeal>> meals;

    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(402, 874);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RecordsTab(
              onOpenShop: () {},
              onMealDone: (_, type, message) => done.add('$type $message'),
              today: _today,
              height: 170,
              defaultWeight: 70,
              mealsByDate: meals,
              onMealSaved: (date, meal) async {
                (meals[date] ??= {})[meal.type] = meal;
                return null;
              },
              onMealDeleted: (_, _) async => null,
              weights: const {},
              onWeightSaved: (_, _) async => null,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    setUp(() {
      done = [];
      meals = {
        DateTime(2026, 12, 8): {
          '아침': (type: '아침', values: ['현미밥', '300', '60', '6', '2']),
        },
      };
    });

    testWidgets('오늘 식단을 저장하면 다음 행동 안내로 넘긴다', (tester) async {
      await pump(tester);
      await tester.tap(find.byTooltip('저녁 식단 기록'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '닭가슴살 샐러드');
      await tester.pump();
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();
      expect(done, ['저녁 저녁 식단을 기록했어요']);
    });

    testWidgets('지난 날짜 식단을 고치면 안내 없이 완료 문구만', (tester) async {
      await pump(tester);
      await tester.tap(find.text('8'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('현미밥'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('저장'));
      await tester.pump();
      expect(done, isEmpty);
      expect(find.text('아침 식단을 수정했어요'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });
  });

  testWidgets('쇼핑 탭: aiOnlyRequest가 늘면 "AI 추천 상품만 보기"를 켠다', (tester) async {
    signedIn = true;
    apiClient = MockClient(
      (request) async => switch (request.url.path) {
        '/shop/products' || '/shop/recommendations' || '/cart' => _json([]),
        _ => _json({'message': 'not found'}, 404),
      },
    );
    tester.view.physicalSize = const Size(402, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Widget shop(int request) => MaterialApp(
      home: Scaffold(body: ShopTab(aiOnlyRequest: request)),
    );
    await tester.pumpWidget(shop(0));
    await tester.pumpAndSettle();
    bool aiOnly() => tester.widget<Switch>(find.byType(Switch)).value;
    expect(aiOnly(), isFalse);
    await tester.pumpWidget(shop(1));
    await tester.pumpAndSettle();
    expect(aiOnly(), isTrue);
  });

  testWidgets('[보강·하우정] 히어로를 누르면 튀며 한마디, 누를 때마다 다음 말, 잠시 뒤 사라진다', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: MainShell()));
    await tester.pumpAndSettle();

    String? said() {
      for (final t in ['아직이에요!', '최고예요!', '함께하고 있어요!', '간지러워요']) {
        final f = find.textContaining(t);
        if (f.evaluate().isNotEmpty) return tester.widget<Text>(f.first).data;
      }
      return null;
    }

    await tester.tap(find.byKey(const ValueKey('hero-mascot')));
    await tester.pump(const Duration(milliseconds: 300));
    final first = said();
    expect(first, isNotNull);
    await tester.tap(find.byKey(const ValueKey('hero-mascot')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(said(), isNot(first));
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    final label = find.ancestor(
      of: find.text(said() ?? ''),
      matching: find.byType(AnimatedOpacity),
    );
    expect(
      label.evaluate().isEmpty ||
          tester.widget<AnimatedOpacity>(label.first).opacity == 0,
      isTrue,
    );
  });
}
