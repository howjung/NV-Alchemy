import 'dart:convert';

import 'package:capstone/core/state/shop_cart.dart';
import 'package:capstone/core/api/auth_api.dart';
import 'package:capstone/core/api/shop_api.dart';
import 'package:capstone/features/shop/presentation/subscribe_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

const ShopProduct _product = (
  id: 4,
  name: '그릭요거트 플레인 400g',
  type: '간식',
  price: 12900,
  seller: '컬리',
  productUrl: 'https://www.kurly.com/goods/4',
  calories: null,
  carbs: null,
  protein: null,
  fat: null,
  nutritionBasis: null,
  imageUrl: null,
);

void main() {
  late List<http.Request> requests;
  late http.Response Function(Map body) reply;

  setUp(() {
    shopCart.clear(); // 앞 테스트의 장바구니 배지가 남지 않게
    SharedPreferences.setMockInitialValues({'access_token': 't'});
    signedIn = true;
    requests = [];
    reply = (body) => _json({
      'subscription': {
        'id': 1,
        'productId': body['productId'],
        'productName': _product.name,
        'price': _product.price,
        'quantity': body['quantity'],
        'cycle': body['cycle'],
        'status': 'ACTIVE',
        'firstOrderId': 10,
        'createdAt': '2026-12-05T01:00:00.000Z',
        'canceledAt': null,
      },
      'order': {
        'id': 10,
        'orderName': _product.name,
        'amount': _product.price * (body['quantity'] as int),
        'status': 'PAID',
        'createdAt': '2026-12-05T01:00:00.000Z',
        'paidAt': '2026-12-05T01:00:00.000Z',
        'items': [
          {
            'productName': _product.name,
            'price': _product.price,
            'quantity': body['quantity'],
          },
        ],
      },
    }, 201);
    apiClient = MockClient((request) async {
      requests.add(request);
      return reply(jsonDecode(request.body) as Map);
    });
  });

  tearDown(() => signedIn = false);

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(402, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(home: SubscribeScreen(product: _product)),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('데모 구독 안내, 주기·수량 선택, 첫 회 모의 결제', (tester) async {
    await pump(tester);
    expect(find.text(demoSubscriptionNotice), findsOneWidget);
    expect(find.text('모의 결제 · 실제로 돈이 빠져나가지 않아요'), findsOneWidget);
    expect(find.textContaining('다음 결제'), findsNothing); // 다음 결제일은 보여 주지 않는다
    expect(find.text('첫 회 결제하기 · 12,900원'), findsOneWidget);

    await tester.tap(find.text('4주마다'));
    await tester.tap(find.byTooltip('수량 늘리기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('첫 회 결제하기 · 25,800원'));
    await tester.pumpAndSettle();

    expect(requests.single.url.path, '/subscriptions');
    expect(jsonDecode(requests.single.body), {
      'productId': 4,
      'quantity': 2,
      'cycle': '4주',
    }); // 금액은 보내지 않는다
    expect(find.text('데모 구독을 시작했어요'), findsOneWidget);
    expect(find.text('4주마다 · 2개'), findsOneWidget);
    expect(find.text(demoSubscriptionNotice), findsOneWidget);
    expect(find.text('25,800원'), findsNWidgets(2)); // 상품 줄 + 결제 금액
  });

  testWidgets('이미 구독 중이면 서버 안내를 보여 주고 그대로 있다', (tester) async {
    reply = (_) => _json({'message': '이미 구독 중인 상품이에요.'}, 409);
    await pump(tester);
    await tester.tap(find.text('첫 회 결제하기 · 12,900원'));
    await tester.pumpAndSettle();
    expect(find.text('이미 구독 중인 상품이에요.'), findsOneWidget);
    expect(find.text('정기 구독'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });
}
