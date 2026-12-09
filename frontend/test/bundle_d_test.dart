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

  group('저장 직후 알림', () {
    late List<String> opened;

    // 오늘 식단 [meals]로 알림을 띄우는 버튼 하나짜리 화면
    Future<void> pump(
      WidgetTester tester, {
      required Map<String, HomeMeal> meals,
      required bool inCrew,
    }) async {
      tester.view.physicalSize = const Size(402, 874);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      opened = [];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showMealNextStep(
                  context,
                  todayMeals: meals,
                  mealType: '저녁',
                  done: '저녁 식단을 기록했어요',
                  inCrew: inCrew,
                  onOpenRecs: () => opened.add('recs'),
                ),
                child: const Text('저장 완료'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('저장 완료'));
      await tester.pumpAndSettle(); // 알림이 다 올라온 뒤에 버튼을 누른다
    }

    const hungry = <String, HomeMeal>{
      '저녁': (type: '저녁', values: ['샐러드', '200', '10', '5', '3']),
    };
    // 목표를 모두 채운 하루(칼로리 초과)
    const full = <String, HomeMeal>{
      '저녁': (type: '저녁', values: ['뷔페', '5000', '900', '900', '900']),
    };

    testWidgets('부족한 영양만 있으면 [추천 보기]', (tester) async {
      await pump(tester, meals: hungry, inCrew: false);
      expect(find.textContaining('g 부족해요'), findsOneWidget);
      await tester.tap(find.text('추천 보기'));
      await tester.pump();
      expect(opened, ['recs']);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('크루만 해당되면 완료 문구 + [크루에 인증하기] → 끼니가 골라진 인증 화면', (tester) async {
      await pump(tester, meals: full, inCrew: true);
      expect(find.text('저녁 식단을 기록했어요'), findsOneWidget);
      await tester.tap(find.text('크루에 인증하기'));
      await tester.pumpAndSettle();
      expect(find.text('식단 인증'), findsOneWidget);
      expect(find.text('저녁'), findsOneWidget); // 끼니 칸이 저녁으로 골라져 있다
    });

    testWidgets('둘 다면 [다음 할 일] → 두 가지를 고르는 시트', (tester) async {
      await pump(tester, meals: hungry, inCrew: true);
      expect(find.textContaining('g 부족해요'), findsOneWidget);
      await tester.tap(find.text('다음 할 일'));
      await tester.pumpAndSettle();
      expect(find.text('추천 상품 보기'), findsOneWidget);
      expect(find.text('크루에 인증하기'), findsOneWidget);
      expect(find.text('방금 기록한 저녁 식단으로'), findsOneWidget);

      await tester.tap(find.text('추천 상품 보기'));
      await tester.pumpAndSettle();
      expect(opened, ['recs']);

      await tester.tap(find.text('저장 완료'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('다음 할 일'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('크루에 인증하기'));
      await tester.pumpAndSettle();
      expect(find.text('식단 인증'), findsOneWidget);
    });

    testWidgets('둘 다 없으면 완료 문구만', (tester) async {
      await pump(tester, meals: full, inCrew: false);
      expect(find.text('저녁 식단을 기록했어요'), findsOneWidget);
      expect(find.byType(SnackBarAction), findsNothing);
      await tester.pump(const Duration(seconds: 5));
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

  testWidgets('홈에서 식단을 저장하고 [추천 보기]를 누르면 쇼핑 탭으로 간다', (tester) async {
    // 로그인 전 예시 화면(서버 없이 바로 반영)
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: MainShell()));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('저녁').first);
    await tester.tap(find.text('저녁').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '두부 샐러드');
    await tester.pump();
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();

    expect(find.textContaining('g 부족해요'), findsOneWidget);
    await tester.tap(find.text('추천 보기'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      3,
    );
  });
}
