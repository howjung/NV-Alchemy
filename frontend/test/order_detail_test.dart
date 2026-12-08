import 'dart:convert';

import 'package:capstone/core/api/auth_api.dart';
import 'package:capstone/core/state/shop_cart.dart';
import 'package:capstone/features/shop/presentation/order_detail_screen.dart';
import 'package:capstone/features/shop/presentation/order_history_screen.dart';
import 'package:capstone/features/shop/presentation/product_image.dart';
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

final _paidAt = DateTime.utc(2026, 12, 8, 3, 0);

/// 서버의 GET /orders/:id 응답 모양. 3,000P를 써서 9,900원 결제한 주문.
Map<String, Object?> _orderRow({
  String status = 'PAID',
  bool fromSubscription = false,
}) => {
  'id': 1,
  'orderName': '그릭요거트',
  'amount': 12900,
  'pointsUsed': 3000,
  'payAmount': 9900,
  'status': status,
  'createdAt': _paidAt.toIso8601String(),
  'paidAt': _paidAt.toIso8601String(),
  'canceledAt': status == 'CANCELED'
      ? _paidAt.add(const Duration(minutes: 1)).toIso8601String()
      : null,
  'shippingAt': _paidAt.add(const Duration(minutes: 2)).toIso8601String(),
  'deliveredAt': _paidAt.add(const Duration(minutes: 3)).toIso8601String(),
  'fromSubscription': fromSubscription,
  'items': [
    {
      'productId': 1,
      'productName': '그릭요거트',
      'price': 12900,
      'quantity': 1,
      'imageUrl': 'assets/images/products/photos/p01.jpg',
      'type': '간식',
    },
  ],
};

void main() {
  late List<http.Request> requests;
  late Map<String, Object?> order;
  late int cancelStatus;
  late DateTime clock;

  setUp(() {
    shopCart.clear();
    SharedPreferences.setMockInitialValues({'access_token': 't'});
    signedIn = true;
    requests = [];
    order = _orderRow();
    cancelStatus = 201;
    clock = _paidAt.add(const Duration(minutes: 1)).toLocal(); // 결제 1분 뒤
    apiClient = MockClient((request) async {
      requests.add(request);
      return switch ((request.method, request.url.path)) {
        ('GET', '/orders/1') => _json(order),
        ('POST', '/orders/1/cancel') =>
          cancelStatus == 201
              ? _json(order = _orderRow(status: 'CANCELED'), 201)
              : _json({'message': '배송이 시작돼서 취소할 수 없어요.'}, cancelStatus),
        ('GET', '/orders') => _json([order]),
        ('GET', '/subscriptions') => _json([]),
        ('GET', '/points') => _json({'balance': 3000, 'history': []}),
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

  Future<void> pumpDetail(WidgetTester tester) =>
      pump(tester, OrderDetailScreen(orderId: 1, now: () => clock));

  List<http.Request> called(String method, String path) => [
    for (final r in requests)
      if (r.method == method && r.url.path == path) r,
  ];

  String stage(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const ValueKey('order-stage'))).data!;

  /// 시계를 옮기고 그만큼 시간을 흘려 다음 단계 타이머가 돌게 한다.
  Future<void> advance(WidgetTester tester, Duration d) async {
    clock = clock.add(d);
    await tester.pump(d);
  }

  testWidgets('상세: 상품 사진, 상품 금액·사용 포인트·결제 금액, 주문 일시, 배송 단계', (tester) async {
    await pumpDetail(tester);
    expect(find.text('주문 상세'), findsOneWidget);
    final local = _paidAt.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    expect(
      find.text(
        '주문 일시 ${local.year}.${two(local.month)}.${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}',
      ),
      findsOneWidget,
    );
    final image = tester.widget<ProductImage>(find.byType(ProductImage));
    expect(image.imageUrl, 'assets/images/products/photos/p01.jpg');
    expect(find.text('12,900원 × 1'), findsOneWidget);
    expect(find.text('상품 금액'), findsOneWidget);
    expect(find.text('-3,000P'), findsOneWidget);
    expect(find.text('9,900원'), findsOneWidget);
    expect(stage(tester), '주문 완료');
    final shipping = local.add(const Duration(minutes: 2));
    expect(
      find.text('${two(shipping.hour)}:${two(shipping.minute)} 예정'),
      findsOneWidget,
    );
    expect(find.widgetWithText(OutlinedButton, '주문 취소'), findsOneWidget);
  });

  testWidgets('결제 1분 59초까지 취소 가능, 2분에 배송 중(취소 버튼 사라짐), 3분에 배송 완료', (
    tester,
  ) async {
    await pumpDetail(tester); // 결제 1분 뒤
    await advance(tester, const Duration(seconds: 59)); // 1분 59초
    expect(stage(tester), '주문 완료');
    expect(find.widgetWithText(OutlinedButton, '주문 취소'), findsOneWidget);
    await advance(tester, const Duration(seconds: 1)); // 2분
    expect(stage(tester), '배송 중');
    expect(find.widgetWithText(OutlinedButton, '주문 취소'), findsNothing);
    await advance(tester, const Duration(minutes: 1)); // 3분
    expect(stage(tester), '배송 완료');
  });

  testWidgets('[주문 취소]는 먼저 묻고, [닫기]면 요청하지 않는다', (tester) async {
    await pumpDetail(tester);
    await tester.tap(find.widgetWithText(OutlinedButton, '주문 취소'));
    await tester.pumpAndSettle();
    expect(find.text('주문을 취소할까요?'), findsOneWidget);
    expect(find.textContaining('사용한 3,000P는 돌려드려요.'), findsOneWidget);
    await tester.tap(find.text('닫기'));
    await tester.pumpAndSettle();
    expect(called('POST', '/orders/1/cancel'), isEmpty);
    expect(stage(tester), '주문 완료');
  });

  testWidgets('[취소하기]: 취소됨·환급 표시, 포인트 잔액을 다시 받는다', (tester) async {
    await pumpDetail(tester);
    await tester.tap(find.widgetWithText(OutlinedButton, '주문 취소'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('취소하기'));
    await tester.pumpAndSettle();
    expect(called('POST', '/orders/1/cancel'), hasLength(1));
    expect(find.text('주문을 취소했어요'), findsOneWidget);
    expect(stage(tester), '주문 취소');
    expect(find.text('사용한 3,000P 환급됨'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, '주문 취소'), findsNothing);
    expect(called('GET', '/points'), hasLength(1));
    await tester.pump(const Duration(seconds: 5)); // 알림이 사라지게
  });

  testWidgets('서버가 취소를 거절하면(배송 시작) 안내하고 주문을 다시 읽는다', (tester) async {
    cancelStatus = 409;
    await pumpDetail(tester);
    await tester.tap(find.widgetWithText(OutlinedButton, '주문 취소'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('취소하기'));
    await tester.pumpAndSettle();
    expect(find.text('배송이 시작돼서 취소할 수 없어요.'), findsOneWidget);
    expect(called('GET', '/orders/1'), hasLength(2));
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('구독 첫 회 주문은 취소 대신 구독 해지 안내', (tester) async {
    order = _orderRow(fromSubscription: true);
    await pumpDetail(tester);
    expect(find.text('구독 주문은 구독 해지로 관리해요'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, '주문 취소'), findsNothing);
  });

  testWidgets('주문 내역에서 주문을 누르면 상세가 열리고, 돌아오면 목록을 다시 읽는다', (tester) async {
    await pump(tester, const OrderHistoryScreen());
    expect(called('GET', '/orders'), hasLength(1));
    await tester.tap(find.text('그릭요거트'));
    await tester.pumpAndSettle();
    expect(find.byType(OrderDetailScreen), findsOneWidget);
    expect(called('GET', '/orders/1'), hasLength(1));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(OrderHistoryScreen), findsOneWidget);
    expect(called('GET', '/orders'), hasLength(2));
  });
}
