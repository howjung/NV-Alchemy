import 'dart:convert';

import 'package:capstone/core/state/shop_cart.dart';
import 'package:capstone/core/api/auth_api.dart';
import 'package:capstone/core/navigation/app_routes.dart';
import 'package:capstone/features/shop/presentation/order_history_screen.dart';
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

Map<String, Object?> _sub(int id, String status) => {
  'id': id,
  'productId': id,
  'productName': id == 1 ? '그릭요거트 플레인 400g' : '닭가슴살 1kg',
  'price': 12900,
  'quantity': 2,
  'cycle': '2주',
  'status': status,
  'firstOrderId': 10,
  'createdAt': '2026-12-05T01:00:00.000Z',
  'canceledAt': status == 'CANCELED' ? '2026-12-06T01:00:00.000Z' : null,
};

void main() {
  late List<http.Request> requests;

  setUp(() {
    shopCart.clear(); // 앞 테스트의 장바구니 배지가 남지 않게
    SharedPreferences.setMockInitialValues({'access_token': 't'});
    signedIn = true;
    requests = [];
    apiClient = MockClient((request) async {
      requests.add(request);
      return switch ((request.method, request.url.path)) {
        ('GET', '/orders') => _json([
          {
            'id': 10,
            'orderName': '그릭요거트 플레인 400g',
            'amount': 25800,
            'status': 'PAID',
            'createdAt': '2026-12-05T01:00:00.000Z',
            'paidAt': '2026-12-05T01:00:00.000Z',
            'shippingAt': '2026-12-05T01:02:00.000Z',
            'deliveredAt': '2026-12-05T01:03:00.000Z',
            'items': [
              {'productName': '그릭요거트 플레인 400g', 'price': 12900, 'quantity': 2},
            ],
          },
        ]),
        ('GET', '/subscriptions') => _json([
          _sub(1, 'ACTIVE'),
          _sub(2, 'CANCELED'),
        ]),
        ('POST', '/subscriptions/1/cancel') => _json(_sub(1, 'CANCELED'), 201),
        _ => _json({'message': 'not found'}, 404),
      };
    });
  });

  tearDown(() => signedIn = false);

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(402, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: home));
    await tester.pumpAndSettle();
  }

  testWidgets('구독·주문을 보여 주고 다음 결제일은 없다', (tester) async {
    await pump(tester, const OrderHistoryScreen());
    expect(find.text('주문 · 구독 내역'), findsOneWidget);
    expect(find.text(demoSubscriptionNotice), findsOneWidget);
    expect(find.text('구독 중 · 데모'), findsOneWidget);
    expect(find.text('해지됨'), findsOneWidget);
    expect(find.text('2주마다 · 2개 · 1회 25,800원'), findsNWidgets(2));
    expect(find.text('구독 해지'), findsOneWidget); // 진행 중인 구독에만
    expect(find.textContaining('다음 결제'), findsNothing);
    expect(find.text('배송 완료'), findsOneWidget); // 결제 3분이 지나 배송 단계 칩
    expect(find.text('25,800원'), findsOneWidget);
  });

  testWidgets('구독 해지는 먼저 묻고, 취소하면 그대로 둔다', (tester) async {
    await pump(tester, const OrderHistoryScreen());
    await tester.tap(find.text('구독 해지'));
    await tester.pumpAndSettle();
    expect(find.text('구독을 해지할까요?'), findsOneWidget);
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(requests.where((r) => r.method == 'POST'), isEmpty);
    expect(find.text('구독 중 · 데모'), findsOneWidget);

    await tester.tap(find.text('구독 해지'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('해지하기'));
    await tester.pumpAndSettle();
    expect(requests.last.url.path, '/subscriptions/1/cancel');
    expect(find.text('구독 중 · 데모'), findsNothing);
    expect(find.text('해지됨'), findsNWidgets(2));
    expect(find.text('구독 해지'), findsNothing);
    await tester.pump(const Duration(seconds: 5)); // 토스트가 사라질 때까지
  });

  testWidgets('AppRoutes.orderHistory 경로로 열 수 있다', (tester) async {
    tester.view.physicalSize = const Size(402, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final routes = Map.of(AppRoutes.routes)..remove(Navigator.defaultRouteName);
    await tester.pumpWidget(
      MaterialApp(
        routes: routes,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                Navigator.pushNamed(context, AppRoutes.orderHistory),
            child: const Text('열기'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    expect(find.byType(OrderHistoryScreen), findsOneWidget);
  });
}
