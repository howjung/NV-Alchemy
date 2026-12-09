import 'dart:convert';

import 'package:capstone/core/api/auth_api.dart';
import 'package:capstone/core/api/shop_api.dart';
import 'package:capstone/core/state/food_style.dart';
import 'package:capstone/core/state/shop_cart.dart';
import 'package:capstone/core/state/shop_recs.dart';
import 'package:capstone/core/state/user_data.dart';
import 'package:capstone/features/profile/presentation/profile_tab.dart';
import 'package:capstone/features/shop/presentation/shop_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

// 묶음 E: 선호 식단(완제품·밀키트·혼합)을 쇼핑 추천과 기본 카테고리에 반영.

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, Object?> _product(int id, String name, String type) => {
  'id': id,
  'name': name,
  'type': type,
  'price': 9900,
  'seller': '컬리',
  'productUrl': 'https://www.kurly.com/goods/$id',
  'imageUrl': null,
  'calories': null,
  'carbs': null,
  'protein': null,
  'fat': null,
  'isActive': true,
};

final _chicken = _product(1, '닭가슴살 1kg', '식재료');
final _mealkit = _product(2, '찹스테이크 밀키트', '밀키트');

void main() {
  late List<Uri> recRequests;

  setUp(() {
    SharedPreferences.setMockInitialValues({'access_token': 't'});
    resetUserData();
    shopRecs.clear();
    shopCart.clear();
    signedIn = true;
    recRequests = [];
    apiClient = MockClient((request) async {
      switch (request.url.path) {
        case '/shop/products':
          return _json([_chicken, _mealkit]);
        case '/shop/recommendations':
          recRequests.add(request.url);
          return _json([
            {'product': _mealkit, 'reason': '한 끼로 챙기기 좋은 밀키트예요'},
          ]);
        case '/cart':
          return _json([]);
      }
      return _json({'message': 'not found'}, 404);
    });
  });

  tearDown(() => signedIn = false);

  test('선호 식단을 추천 API 값과 기본 카테고리로 바꾼다', () {
    expect(dietParam('완제품 위주'), 'ready');
    expect(dietParam('밀키트 위주'), 'mealkit');
    expect(dietParam('혼합'), 'mixed');
    expect(dietParam(), 'mixed'); // 고르기 전 기본값(혼합)
    expect(shopDefaultCategory('밀키트 위주'), '밀키트');
    expect(shopDefaultCategory('완제품 위주'), isNull); // 전체 상품, 추천 순서로만 반영
    expect(shopDefaultCategory('혼합'), isNull);
  });

  test('추천 요청에 선호 식단을 함께 보낸다', () async {
    userProfile['food'] = '밀키트 위주';
    await fetchRecommendations();
    expect(recRequests.single.queryParameters['diet'], 'mealkit');
  });

  testWidgets('AI 추천 설정에서 바꾸면 추천을 다시 계산하게 표시하고, 같은 값이면 그대로', (tester) async {
    await shopRecs.ensure();
    final version = foodStyleVersion.value;
    await tester.pumpWidget(
      const MaterialApp(home: ProfileTab(initialView: ProfileView.ai)),
    );
    expect(find.text('쇼핑 AI 추천과 기본 카테고리가 이 설정에 맞춰 바뀌어요.'), findsOneWidget);
    expect(find.textContaining('홈의 AI 추천'), findsNothing);

    await tester.tap(find.text('혼합')); // 이미 혼합
    await tester.pump();
    expect(foodStyleVersion.value, version);
    expect(shopRecs.stale, isFalse);

    await tester.tap(find.text('밀키트 위주'));
    await tester.pump();
    expect(userProfile['food'], '밀키트 위주');
    expect(foodStyleVersion.value, version + 1);
    expect(shopRecs.stale, isTrue);
  });

  group('쇼핑 탭', () {
    Future<void> pump(
      WidgetTester tester, {
      bool active = true,
      int ai = 0,
    }) async {
      tester.view.physicalSize = const Size(402, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ShopTab(active: active, aiOnlyRequest: ai),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('밀키트 위주면 밀키트 카테고리로 연다', (tester) async {
      userProfile['food'] = '밀키트 위주';
      await pump(tester);
      expect(find.text('찹스테이크 밀키트'), findsWidgets);
      expect(find.text('닭가슴살 1kg'), findsNothing);
      expect(recRequests.single.queryParameters['diet'], 'mealkit');
    });

    testWidgets('완제품 위주·혼합이면 전체 상품으로 연다', (tester) async {
      userProfile['food'] = '완제품 위주';
      await pump(tester);
      expect(find.text('닭가슴살 1kg'), findsOneWidget);
      expect(find.text('찹스테이크 밀키트'), findsWidgets);
      expect(recRequests.single.queryParameters['diet'], 'ready');
    });

    testWidgets('보고 있는 중에 설정이 바뀌면 카테고리를 맞추고 추천을 바로 다시 받는다', (tester) async {
      await pump(tester);
      expect(find.text('닭가슴살 1kg'), findsOneWidget);
      expect(recRequests, hasLength(1));

      userProfile['food'] = '밀키트 위주';
      foodStyleChanged();
      await tester.pumpAndSettle();
      expect(find.text('닭가슴살 1kg'), findsNothing);
      expect(recRequests, hasLength(2));
      expect(recRequests.last.queryParameters['diet'], 'mealkit');
    });

    testWidgets('처음 [추천 보기]로 열면 밀키트 위주여도 전체 상품 + AI 추천만 보기', (tester) async {
      userProfile['food'] = '밀키트 위주';
      await pump(tester, active: false);
      await pump(tester, active: true, ai: 1);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      expect(find.text('찹스테이크 밀키트'), findsWidgets); // 추천 상품
      expect(find.text('닭가슴살 1kg'), findsNothing); // 추천이 아니라 숨김(AI만 보기)
    });
  });
}
