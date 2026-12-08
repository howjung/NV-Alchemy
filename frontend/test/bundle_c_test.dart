import 'dart:async';
import 'dart:convert';

import 'package:capstone/core/api/auth_api.dart';
import 'package:capstone/core/state/body_metrics.dart';
import 'package:capstone/core/state/my_posts.dart';
import 'package:capstone/core/state/shop_recs.dart';
import 'package:capstone/core/state/user_data.dart';
import 'package:capstone/features/home/presentation/home_meal_sheet.dart';
import 'package:capstone/features/profile/presentation/profile_tab.dart';
import 'package:capstone/features/records/presentation/records_tab.dart';
import 'package:capstone/features/social/presentation/post_detail_screen.dart'
    show resetPostStore;
import 'package:capstone/features/shop/presentation/product_detail_screen.dart';
import 'package:capstone/features/social/presentation/social_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

// 묶음 C: 기록 탭 실제 추천·저장 안내·삭제 확인·지난 날짜, 목표 도달일, 빈 화면 안내.

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, Object?> _product(int id, String name) => {
  'id': id,
  'name': name,
  'type': '식재료',
  'price': 12900,
  'seller': '컬리',
  'productUrl': 'https://www.kurly.com/goods/$id',
  'imageUrl': null,
  'calories': 110,
  'carbs': 0,
  'protein': 23,
  'fat': 1,
  'isActive': true,
};

final _today = DateTime(2026, 12, 9); // 수요일

void main() {
  late List<http.Request> requests;
  late Completer<void>? recsGate; // 있으면 추천 응답을 붙잡아 둔다
  late List<Object> crews;
  late Map<String, Object?> mine;
  late List<Object> crewPosts;

  int calls(String path) => requests.where((r) => r.url.path == path).length;

  setUp(() {
    SharedPreferences.setMockInitialValues({'access_token': 't'});
    resetUserData();
    resetPostStore();
    shopRecs.clear();
    signedIn = true;
    requests = [];
    recsGate = null;
    crews = [];
    mine = {'crew': null, 'role': null, 'applied': null};
    crewPosts = [];
    apiClient = MockClient((request) async {
      requests.add(request);
      final path = request.url.path;
      switch (path) {
        case '/shop/recommendations':
          await recsGate?.future;
          return _json([
            {
              'product': _product(7, '수비드 닭가슴살 오리지널'),
              'reason': '오늘 단백질이 부족해 채우기 좋아요',
            },
          ]);
        case '/ai/tip':
          return _json({'title': '단백질을 채워 보세요', 'body': '저녁에 두부를 더해 보세요'});
        case '/posts':
          return _json([]);
        case '/posts/crew':
          return _json(crewPosts);
        case '/crews':
          return _json(crews);
        case '/crews/me':
          return _json(mine);
        case '/crews/me/members':
          return _json([
            {'userId': 1, 'nickname': '나', 'role': 'LEADER', 'mine': true},
          ]);
        case '/crews/me/applications':
          return _json([]);
      }
      return _json({'message': 'not found'}, 404);
    });
  });

  tearDown(() => signedIn = false);

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: home)));
    await tester.pumpAndSettle();
  }

  group('공유 추천(shopRecs)', () {
    test('동시에 두 번 불러도 서버는 한 번만 부른다', () async {
      await Future.wait([shopRecs.ensure(), shopRecs.ensure()]);
      expect(calls('/shop/recommendations'), 1);
      expect(shopRecs.items!.single.product.name, '수비드 닭가슴살 오리지널');
      await shopRecs.ensure(); // 이미 받았으면 다시 부르지 않는다
      expect(calls('/shop/recommendations'), 1);
    });

    test('식단이 바뀌면(markStale) 다음에 볼 때 한 번만 다시 받는다', () async {
      await shopRecs.ensure();
      shopRecs.markStale();
      await shopRecs.ensure();
      await shopRecs.ensure();
      expect(calls('/shop/recommendations'), 2);
      expect(shopRecs.stale, isFalse);
    });

    test('받는 동안 식단이 또 바뀌면 다시 받아야 하는 상태로 남는다', () async {
      recsGate = Completer();
      final loading = shopRecs.load();
      shopRecs.markStale();
      recsGate!.complete();
      await loading;
      expect(shopRecs.stale, isTrue);
    });

    test('clear 뒤에 늦게 온 이전 계정의 응답은 버린다', () async {
      recsGate = Completer();
      final loading = shopRecs.load();
      shopRecs.clear();
      recsGate!.complete();
      await loading;
      expect(shopRecs.items, isNull);
    });
  });

  group('기록 탭', () {
    late Map<DateTime, Map<String, HomeMeal>> meals;
    late List<String> saved;
    late List<String> deleted;

    Widget records() => RecordsTab(
      onOpenShop: () {},
      today: _today,
      height: 170,
      defaultWeight: 70,
      mealsByDate: meals,
      onMealSaved: (date, meal) async {
        saved.add('${date.day} ${meal.type} ${meal.values.first}');
        (meals[date] ??= {})[meal.type] = meal;
        return null;
      },
      onMealDeleted: (date, type) async {
        deleted.add('${date.day} $type');
        meals[date]?.remove(type);
        return null;
      },
      weights: const {},
      onWeightSaved: (_, _) async => null,
    );

    setUp(() {
      saved = [];
      deleted = [];
      meals = {
        _today: {
          '아침': (type: '아침', values: ['그릭 요거트', '320', '40', '18', '6']),
        },
        DateTime(2026, 12, 8): {
          '아침': (type: '아침', values: ['현미밥', '300', '60', '6', '2']),
        },
      };
    });

    testWidgets('AI 추천 시트는 예시 대신 서버 추천을 보여 주고, 누르면 상품 상세', (tester) async {
      await pump(tester, records());
      await tester.tap(find.text('오늘 남은 영양소로 식단 추천 받기'));
      await tester.pumpAndSettle();

      expect(find.text('수비드 닭가슴살 오리지널'), findsOneWidget);
      expect(find.text('오늘 단백질이 부족해 채우기 좋아요'), findsOneWidget);
      expect(find.text('곤약밥 소불고기 밀키트 2인'), findsNothing);
      expect(find.textContaining('AI 적합도'), findsNothing);

      await tester.tap(find.text('수비드 닭가슴살 오리지널'));
      await tester.pumpAndSettle();
      expect(find.byType(ProductDetailScreen), findsOneWidget);
    });

    testWidgets('쇼핑 탭이 이미 받은 추천이 있으면 시트는 서버를 다시 부르지 않는다', (tester) async {
      await shopRecs.ensure();
      await pump(tester, records());
      await tester.tap(find.text('오늘 남은 영양소로 식단 추천 받기'));
      await tester.pumpAndSettle();
      expect(find.text('수비드 닭가슴살 오리지널'), findsOneWidget);
      expect(calls('/shop/recommendations'), 1);
    });

    testWidgets('식단을 새로 기록하면 홈과 같은 문구로 알린다', (tester) async {
      await pump(tester, records());
      await tester.tap(find.byTooltip('점심 식단 기록'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '닭가슴살 샐러드');
      await tester.pump();
      await tester.tap(find.text('저장'));
      await tester.pump();
      await tester.pump();
      expect(saved, ['9 점심 닭가슴살 샐러드']);
      expect(find.text('점심 식단을 기록했어요'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('식단 삭제는 먼저 묻고, 취소하면 지우지 않는다', (tester) async {
      await pump(tester, records());
      await tester.tap(find.text('그릭 요거트'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('식단 삭제'));
      await tester.pumpAndSettle();
      expect(find.text('아침 식단을 삭제할까요?'), findsOneWidget);
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      expect(deleted, isEmpty);
      expect(find.text('아침 식단 상세'), findsOneWidget); // 시트가 그대로 남는다

      await tester.tap(find.text('식단 삭제'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('삭제'));
      await tester.pump();
      await tester.pump();
      expect(deleted, ['9 아침']);
      expect(find.text('아침 식단을 삭제했어요'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('지난 날짜의 빈 끼니 [+]는 시트 없이 바로 알린다', (tester) async {
      await pump(tester, records());
      await tester.tap(find.text('8'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('점심 식단 기록'));
      await tester.pumpAndSettle();
      expect(find.text('식단 기록'), findsNothing);
      expect(find.text('새 식단은 오늘만 기록할 수 있어요'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('지난 날짜의 기록한 끼니는 고칠 수 있고, 시트에서 빈 끼니 탭은 고르지 않는다', (tester) async {
      await pump(tester, records());
      await tester.tap(find.text('8'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('아침 식단 기록'));
      await tester.pumpAndSettle();
      expect(find.text('식단 기록'), findsOneWidget);

      // 시트의 끼니 탭에서 빈 점심을 누르면 탭은 그대로, 시트 안에 이유가 보인다
      await tester.tap(find.text('점심').last);
      await tester.pumpAndSettle();
      expect(find.text('새 식단은 오늘만 기록할 수 있어요'), findsOneWidget);
      expect(find.widgetWithText(TextField, '현미밥'), findsOneWidget);
    });

    testWidgets('미래 날짜의 체중은 시트를 열기 전에 알린다', (tester) async {
      await pump(tester, records());
      await tester.tap(find.text('10'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('오늘 체중'));
      await tester.tap(find.text('오늘 체중'));
      await tester.pumpAndSettle();
      expect(find.text('미래 날짜에는 체중을 기록할 수 없어요'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });
  });

  testWidgets('목표 도달 예상일은 오늘 기준으로 계산한다', (tester) async {
    await pump(
      tester,
      ProfileTab(initialView: ProfileView.metrics, today: _today),
    );
    final weeks = (goalGap.remaining / .5).ceil();
    final reach = _today.add(Duration(days: weeks * 7));
    expect(
      find.textContaining('$weeks주 뒤 · ${reach.month}월 ${reach.day}일'),
      findsOneWidget,
    );
  });

  group('빈 화면 안내', () {
    testWidgets('피드에 글이 없으면 [첫 게시물 올리기]로 작성 화면을 연다', (tester) async {
      await pump(tester, const SocialTab(initialView: SocialView.feed));
      expect(find.text('아직 게시물이 없어요'), findsOneWidget);
      await tester.tap(find.text('첫 게시물 올리기'));
      await tester.pumpAndSettle();
      expect(find.text('새 게시물'), findsOneWidget);
    });

    testWidgets('피드를 검색했는데 없으면 "검색 결과가 없어요"', (tester) async {
      await pump(tester, const SocialTab(initialView: SocialView.feed));
      await tester.enterText(find.byType(TextField).first, '없는 글');
      await tester.pumpAndSettle();
      expect(find.text('검색 결과가 없어요.'), findsOneWidget);
      expect(find.text('첫 게시물 올리기'), findsNothing);
    });

    testWidgets('크루가 하나도 없으면 [첫 크루 만들기], 아래 [크루 생성]은 숨긴다', (tester) async {
      await pump(tester, const SocialTab(initialView: SocialView.explore));
      expect(find.text('아직 크루가 없어요'), findsOneWidget);
      expect(find.text('검색 결과가 없어요.'), findsNothing);
      expect(find.text('크루 생성'), findsNothing);
      await tester.tap(find.text('첫 크루 만들기'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, '크루 생성'), findsOneWidget);
    });

    testWidgets('크루가 있는데 검색 결과가 없으면 "검색 결과가 없어요"', (tester) async {
      crews = [
        {
          'id': 1,
          'name': '러닝 크루',
          'goal': '5kg 감량',
          'intro': '',
          'maxMembers': 5,
          'members': 1,
          'status': null,
        },
      ];
      await pump(tester, const SocialTab(initialView: SocialView.explore));
      await tester.enterText(find.byType(TextField).first, '없는 크루');
      await tester.pumpAndSettle();
      expect(find.text('검색 결과가 없어요.'), findsOneWidget);
      expect(find.text('아직 크루가 없어요'), findsNothing);
    });

    testWidgets('크루 인증 글이 없으면 [첫 인증하기]로 식단 인증 화면을 연다', (tester) async {
      mine = {
        'crew': {
          'id': 1,
          'name': '러닝 크루',
          'goal': '5kg 감량',
          'intro': '',
          'maxMembers': 5,
          'members': 1,
        },
        'role': 'LEADER',
        'applied': null,
      };
      await pump(tester, const SocialTab(initialView: SocialView.crew));
      expect(find.text('아직 인증 글이 없어요'), findsOneWidget);
      await tester.ensureVisible(find.text('첫 인증하기'));
      await tester.tap(find.text('첫 인증하기'));
      await tester.pumpAndSettle();
      expect(find.text('식단 인증'), findsOneWidget);
    });

    testWidgets('게시물 관리가 비어 있으면 [게시물 올리기]로 작성 화면을 연다', (tester) async {
      myPosts.value = [];
      await pump(tester, const ProfileTab(initialView: ProfileView.posts));
      expect(find.text('올린 게시물이 없어요.'), findsOneWidget);
      await tester.tap(find.text('게시물 올리기'));
      await tester.pumpAndSettle();
      expect(find.text('새 게시물'), findsOneWidget);
    });
  });
}
