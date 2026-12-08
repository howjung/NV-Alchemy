import 'dart:convert';

import 'package:capstone/core/state/shop_cart.dart';
import 'package:capstone/core/api/auth_api.dart';
import 'package:capstone/core/api/shop_api.dart';
import 'package:capstone/core/navigation/app_routes.dart';
import 'package:capstone/features/shop/presentation/checkout_screens.dart';
import 'package:capstone/features/shop/presentation/order_history_screen.dart';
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

Map<String, Object?> _productRow(
  int id,
  String name,
  int price, {
  bool active = true,
}) => {
  'id': id,
  'name': name,
  'type': '간식',
  'price': price,
  'seller': '컬리',
  'productUrl': 'https://www.kurly.com/goods/$id',
  'calories': null,
  'carbs': null,
  'protein': null,
  'fat': null,
  'isActive': active,
};

const ShopProduct _single = (
  id: 9,
  name: '바로 구매 상품',
  type: '간식',
  price: 9900,
  seller: '컬리',
  productUrl: 'https://www.kurly.com/goods/9',
  calories: null,
  carbs: null,
  protein: null,
  fat: null,
  nutritionBasis: null,
  imageUrl: null,
);

void main() {
  late List<http.Request> requests;
  late List<Map<String, Object?>> cart;
  late List<Map<String, Object?>> orders;
  late Map<int, Map<String, Object?>> products;
  late int payStatus;
  late int pointBalance;
  late bool pointsFail;

  setUp(() {
    shopCart.clear(); // 앞 테스트의 장바구니 배지가 남지 않게
    SharedPreferences.setMockInitialValues({'access_token': 't'});
    signedIn = true;
    requests = [];
    orders = [];
    payStatus = 200;
    pointBalance = 3000;
    pointsFail = false;
    products = {
      1: _productRow(1, '그릭요거트', 12900),
      2: _productRow(2, '닭가슴살 1kg', 62560),
      3: _productRow(3, '판매 끝난 간식', 5000, active: false),
      9: _productRow(9, '바로 구매 상품', 9900),
    };
    cart = [
      {'id': 1, 'productId': 1, 'quantity': 2, 'product': products[1]},
      {'id': 2, 'productId': 2, 'quantity': 1, 'product': products[2]},
      {'id': 3, 'productId': 3, 'quantity': 1, 'product': products[3]},
    ];
    apiClient = MockClient((request) async {
      requests.add(request);
      final path = request.url.path;
      if (path == '/cart' && request.method == 'GET') return _json(cart);
      if (path == '/points') {
        if (pointsFail) return _json({'message': '오류'}, 500);
        return _json({'balance': pointBalance, 'history': []});
      }
      if (path.startsWith('/cart/')) {
        final id = int.parse(path.split('/').last);
        if (request.method == 'DELETE') {
          cart.removeWhere((l) => l['id'] == id);
        } else {
          cart.firstWhere((l) => l['id'] == id)['quantity'] =
              (jsonDecode(request.body) as Map)['quantity'];
        }
        return _json(cart);
      }
      if (path == '/orders' && request.method == 'POST') {
        final body = jsonDecode(request.body) as Map;
        final items = [
          for (final i in body['items'] as List)
            {
              'productName': products[i['productId']]!['name'],
              'price': products[i['productId']]!['price'],
              'quantity': i['quantity'],
            },
        ];
        final order = {
          'id': orders.length + 1,
          'orderName':
              '${items.first['productName']}${items.length > 1 ? ' 외 ${items.length - 1}건' : ''}',
          'amount': items.fold<int>(
            0,
            (s, i) => s + (i['price'] as int) * (i['quantity'] as int),
          ),
          'status': 'READY',
          'fromCart': body['fromCart'],
          'createdAt': '2026-12-05T01:00:00.000Z',
          'paidAt': null,
          'items': items,
        };
        orders.add(order);
        return _json(order, 201);
      }
      if (path.endsWith('/pay')) {
        if (payStatus != 200) {
          return _json({'message': '잠시 후 다시 시도해 주세요.'}, payStatus);
        }
        final id = int.parse(path.split('/')[2]);
        final order = orders.firstWhere((o) => o['id'] == id);
        if (order['status'] == 'PAID') {
          return _json({'message': '이미 결제된 주문이에요.'}, 409);
        }
        // 서버처럼 보유·결제 금액을 넘는 포인트는 400
        final use = (jsonDecode(request.body) as Map)['usePoints'] as int;
        if (use > pointBalance || use > (order['amount'] as int)) {
          return _json({'message': '보유 포인트보다 많이 쓸 수 없어요.'}, 400);
        }
        pointBalance -= use;
        order['pointsUsed'] = use;
        order['payAmount'] = (order['amount'] as int) - use;
        order['status'] = 'PAID';
        order['paidAt'] = '2026-12-05T01:01:00.000Z';
        if (order['fromCart'] == true) {
          final bought = [
            for (final i in order['items'] as List) i['productName'],
          ];
          cart.removeWhere(
            (l) => bought.contains((l['product'] as Map)['name']),
          );
        }
        return _json(order);
      }
      if (path == '/subscriptions') return _json([]);
      if (path == '/orders') {
        return _json([
          for (final o in orders.reversed)
            if (o['status'] != 'READY') o,
        ]);
      }
      return _json({'message': 'not found'}, 404);
    });
  });

  tearDown(() => signedIn = false);

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(402, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: home,
        // 앱 경로 중 '/'(첫 화면)만 빼고 쓴다(home과 겹치지 않게)
        routes: {...AppRoutes.routes}..remove(Navigator.defaultRouteName),
      ),
    );
    await tester.pumpAndSettle();
  }

  List<http.Request> called(String method, String path) => [
    for (final r in requests)
      if (r.method == method && r.url.path == path) r,
  ];

  testWidgets('장바구니: 수량 변경·삭제, 판매 끝난 상품은 합계에서 빠진다', (tester) async {
    await pump(tester, const CartScreen());
    expect(find.text('모의 결제 · 실제로 돈이 빠져나가지 않아요'), findsOneWidget);
    expect(find.text('판매가 끝난 상품이에요 (결제에서 빠져요)'), findsOneWidget);
    expect(find.text('결제하기 · 88,360원'), findsOneWidget); // 12,900×2 + 62,560

    await tester.tap(find.byTooltip('수량 늘리기').at(1)); // 닭가슴살 1 → 2
    await tester.pumpAndSettle();
    expect(requests.last.method, 'PATCH');
    expect(jsonDecode(requests.last.body), {'quantity': 2});
    expect(find.text('결제하기 · 150,920원'), findsOneWidget);

    await tester.tap(find.byTooltip('장바구니에서 빼기').first);
    await tester.pumpAndSettle();
    expect(requests.last.method, 'DELETE');
    expect(find.text('그릭요거트'), findsNothing);
    expect(find.text('결제하기 · 125,120원'), findsOneWidget);
  });

  testWidgets('장바구니 [결제하기] → 결제 확인 → 모의 결제 → 완료 → 주문 내역', (tester) async {
    await pump(tester, const CartScreen());
    await tester.tap(find.text('결제하기 · 88,360원'));
    await tester.pumpAndSettle();

    // 결제 확인 화면: 아직 주문을 만들지 않는다
    expect(find.text('결제 확인'), findsOneWidget);
    expect(find.text('모의 결제 · 실제로 돈이 빠져나가지 않아요'), findsOneWidget);
    expect(find.text('12,900원 × 2'), findsOneWidget);
    expect(find.text('판매 끝난 간식'), findsNothing);
    expect(called('POST', '/orders'), isEmpty);
    // 카드·결제수단·배송지 입력은 없다(입력칸은 포인트 하나뿐)
    expect(find.byType(TextField), findsOneWidget);
    expect(find.byKey(const ValueKey('checkout-points')), findsOneWidget);

    await tester.tap(find.text('결제하기 · 88,360원'));
    await tester.pumpAndSettle();
    final body = jsonDecode(called('POST', '/orders').single.body) as Map;
    expect(body, {
      'items': [
        {'productId': 1, 'quantity': 2},
        {'productId': 2, 'quantity': 1},
      ],
      'fromCart': true,
    }); // 판매 끝난 상품은 빠지고, 금액은 보내지 않는다
    expect(called('POST', '/orders/1/pay'), hasLength(1));

    expect(find.text('모의 결제가 완료됐어요'), findsOneWidget);
    expect(find.text('그릭요거트 외 1건'), findsOneWidget);
    expect(find.text('88,360원'), findsOneWidget);

    await tester.tap(find.text('주문 내역 보기'));
    await tester.pumpAndSettle();
    expect(find.byType(OrderHistoryScreen), findsOneWidget);
    expect(find.text('주문 완료'), findsOneWidget); // 방금 결제해서 배송 전
    // 결제한 상품은 장바구니에서 빠졌다
    expect(cart.map((l) => l['id']), [3]);
  });

  testWidgets('[쇼핑 계속하기]는 장바구니·결제 화면을 모두 닫고 처음 화면으로 돌아간다', (tester) async {
    await pump(tester, const Scaffold(body: Text('쇼핑 탭')));
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.push(MaterialPageRoute<void>(builder: (_) => const CartScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('결제하기 · 88,360원'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('결제하기 · 88,360원'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('쇼핑 계속하기'));
    await tester.pumpAndSettle();
    expect(find.text('쇼핑 탭'), findsOneWidget);
    expect(find.byType(CartScreen), findsNothing);
  });

  testWidgets('[앱에서 구매]: 그 상품 1개로 확인, 수량을 바꿔 결제', (tester) async {
    await pump(
      tester,
      const ShopCheckoutScreen(lines: [(product: _single, quantity: 1)]),
    );
    expect(find.text('결제하기 · 9,900원'), findsOneWidget);
    await tester.tap(find.byTooltip('수량 늘리기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('결제하기 · 19,800원'));
    await tester.pumpAndSettle();
    expect(jsonDecode(called('POST', '/orders').single.body), {
      'items': [
        {'productId': 9, 'quantity': 2},
      ],
      'fromCart': false,
    });
    expect(find.text('모의 결제가 완료됐어요'), findsOneWidget);
    expect(cart, hasLength(3)); // 장바구니는 그대로
  });

  testWidgets('결제가 실패하면 안내하고, 다시 누르면 같은 주문으로 결제한다', (tester) async {
    payStatus = 500;
    await pump(
      tester,
      const ShopCheckoutScreen(lines: [(product: _single, quantity: 1)]),
    );
    await tester.tap(find.text('결제하기 · 9,900원'));
    await tester.pumpAndSettle();
    expect(find.text('잠시 후 다시 시도해 주세요.'), findsOneWidget);
    expect(find.text('결제 확인'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));

    payStatus = 200;
    await tester.tap(find.text('결제하기 · 9,900원'));
    await tester.pumpAndSettle();
    expect(called('POST', '/orders'), hasLength(1)); // 주문은 한 번만 만든다
    expect(called('POST', '/orders/1/pay'), hasLength(2));
    expect(find.text('모의 결제가 완료됐어요'), findsOneWidget);
  });

  TextField pointsField(WidgetTester tester) =>
      tester.widget<TextField>(find.byKey(const ValueKey('checkout-points')));

  testWidgets('포인트: 보유 포인트 표시, [전액 사용]으로 결제, 완료 화면에 사용 내역', (tester) async {
    await pump(
      tester,
      const ShopCheckoutScreen(lines: [(product: _single, quantity: 1)]),
    );
    expect(find.text('보유 3,000P'), findsOneWidget);
    expect(find.text('결제하기 · 9,900원'), findsOneWidget);

    await tester.tap(find.text('전액 사용'));
    await tester.pumpAndSettle();
    expect(pointsField(tester).controller!.text, '3000');
    expect(find.text('-3,000P'), findsOneWidget);
    await tester.tap(find.text('결제하기 · 6,900원'));
    await tester.pumpAndSettle();

    expect(jsonDecode(called('POST', '/orders/1/pay').single.body), {
      'usePoints': 3000,
    });
    expect(find.text('모의 결제가 완료됐어요'), findsOneWidget);
    expect(find.text('상품 금액'), findsOneWidget);
    expect(find.text('-3,000P'), findsOneWidget);
    expect(find.text('6,900원'), findsOneWidget);
    // 결제 뒤 잔액을 다시 받는다(홈 칩·포인트 내역)
    expect(called('GET', '/points'), hasLength(2));
  });

  testWidgets('포인트: 보유·결제 금액을 넘게 적으면 최대로 맞추고, 수량을 줄이면 같이 줄인다', (tester) async {
    pointBalance = 20000;
    await pump(
      tester,
      const ShopCheckoutScreen(lines: [(product: _single, quantity: 2)]),
    );
    final field = find.byKey(const ValueKey('checkout-points'));

    await tester.enterText(field, '50000'); // 보유 20,000P, 결제 19,800원
    await tester.pumpAndSettle();
    expect(pointsField(tester).controller!.text, '19800');
    expect(find.text('결제하기 · 0원'), findsOneWidget);

    await tester.enterText(field, '15000');
    await tester.pumpAndSettle();
    expect(find.text('결제하기 · 4,800원'), findsOneWidget);
    await tester.tap(find.byTooltip('수량 줄이기'));
    await tester.pumpAndSettle();
    expect(pointsField(tester).controller!.text, '9900');
    expect(find.text('결제하기 · 0원'), findsOneWidget);

    await tester.enterText(field, '1'); // 최소 사용 금액 없음
    await tester.pumpAndSettle();
    await tester.tap(find.text('결제하기 · 9,899원'));
    await tester.pumpAndSettle();
    expect(jsonDecode(called('POST', '/orders/1/pay').single.body), {
      'usePoints': 1,
    });
    expect(find.text('9,899원'), findsOneWidget);
  });

  testWidgets('포인트를 불러오지 못하면 입력을 막고, 포인트 없이 결제할 수 있다', (tester) async {
    pointsFail = true;
    await pump(
      tester,
      const ShopCheckoutScreen(lines: [(product: _single, quantity: 1)]),
    );
    expect(find.text('포인트를 불러오지 못했어요'), findsOneWidget);
    expect(pointsField(tester).enabled, isFalse);
    expect(
      tester
          .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, '전액 사용'))
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('결제하기 · 9,900원'));
    await tester.pumpAndSettle();
    expect(jsonDecode(called('POST', '/orders/1/pay').single.body), {
      'usePoints': 0,
    });
    expect(find.text('모의 결제가 완료됐어요'), findsOneWidget);
    expect(find.text('상품 금액'), findsNothing); // 포인트를 안 썼으면 결제 금액만
  });

  testWidgets('주문 내역: 포인트를 쓴 주문은 최종 결제 금액과 사용 포인트를 보여 준다', (tester) async {
    orders = [
      {
        'id': 1,
        'orderName': '그릭요거트',
        'amount': 12900,
        'pointsUsed': 3000,
        'payAmount': 9900,
        'status': 'PAID',
        'createdAt': '2026-12-05T01:00:00.000Z',
        'paidAt': '2026-12-05T01:01:00.000Z',
        'items': [
          {'productName': '그릭요거트', 'price': 12900, 'quantity': 1},
        ],
      },
    ];
    await pump(tester, const OrderHistoryScreen());
    expect(find.text('9,900원'), findsOneWidget);
    expect(find.text('포인트 3,000P 사용'), findsOneWidget);
  });

  testWidgets('주문 내역: 결제 끝난 주문과 모의 결제 표시, 비었으면 안내', (tester) async {
    await pump(tester, const OrderHistoryScreen());
    expect(find.text('아직 주문이 없어요.'), findsOneWidget);

    orders = [
      {
        'id': 1,
        'orderName': '그릭요거트 외 1건',
        'amount': 88360,
        'status': 'PAID',
        'createdAt': '2026-12-05T01:00:00.000Z',
        'paidAt': '2026-12-05T01:01:00.000Z',
        'shippingAt': '2026-12-05T01:03:00.000Z',
        'deliveredAt': '2026-12-05T01:04:00.000Z',
        'items': [
          {'productName': '그릭요거트', 'price': 12900, 'quantity': 2},
          {'productName': '닭가슴살 1kg', 'price': 62560, 'quantity': 1},
        ],
      },
    ];
    await pump(tester, const OrderHistoryScreen(key: ValueKey(2)));
    expect(find.text('그릭요거트 외 1건'), findsOneWidget);
    expect(find.text('배송 완료'), findsOneWidget); // 결제 3분이 지난 주문
    expect(find.text('그릭요거트 × 2 · 25,800원'), findsOneWidget);
    expect(find.text('88,360원'), findsOneWidget);
  });
}
