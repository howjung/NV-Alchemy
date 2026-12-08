import 'dart:convert';

import 'package:capstone/core/api/auth_api.dart';
import 'package:capstone/core/state/shop_cart.dart';
import 'package:capstone/core/state/user_data.dart';
import 'package:capstone/features/home/presentation/home_detail_screens.dart';
import 'package:capstone/features/profile/presentation/profile_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

// 주문·배송 알림: 서버가 link 'order/<주문 번호>'로 만든다. 누르면 주문 상세, 아이콘은 배송 트럭.

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

final _paidAt = DateTime.utc(2026, 12, 8, 3, 0);

Map<String, Object?> _note(int id, String title, String body) => {
  'id': id,
  'title': title,
  'body': body,
  'createdAt': _paidAt.add(Duration(minutes: id)).toIso8601String(),
  'isRead': false,
  'link': 'order/7',
};

final _order = {
  'id': 7,
  'orderName': '그릭요거트 외 1건',
  'amount': 13900,
  'pointsUsed': 0,
  'payAmount': 13900,
  'status': 'PAID',
  'createdAt': _paidAt.toIso8601String(),
  'paidAt': _paidAt.toIso8601String(),
  'canceledAt': null,
  'shippingAt': _paidAt.add(const Duration(minutes: 2)).toIso8601String(),
  'deliveredAt': _paidAt.add(const Duration(minutes: 3)).toIso8601String(),
  'fromSubscription': false,
  'items': [
    {
      'productId': 1,
      'productName': '그릭요거트',
      'price': 12900,
      'quantity': 1,
      'imageUrl': null,
      'type': '간식',
    },
  ],
};

void main() {
  late List<String> calls;
  late List<Map<String, dynamic>> patches;

  setUp(() {
    shopCart.clear();
    resetUserData();
    SharedPreferences.setMockInitialValues({'access_token': 't'});
    signedIn = true;
    calls = [];
    patches = [];
    apiClient = MockClient((request) async {
      calls.add('${request.method} ${request.url.path}');
      return switch ((request.method, request.url.path)) {
        ('GET', '/notifications') => _json([
          _note(3, '배송이 완료됐어요', '그릭요거트 외 1건'),
          _note(2, '배송이 시작됐어요', '그릭요거트 외 1건'),
          _note(1, '주문이 완료됐어요', '그릭요거트 외 1건'),
        ]),
        ('PATCH', '/users/me') => () {
          patches.add(jsonDecode(request.body) as Map<String, dynamic>);
          return _json({'email': 'a@b.com', 'nickname': '테스터'});
        }(),
        ('PATCH', _) => _json({}),
        ('GET', '/orders/7') => _json(_order),
        _ => _json({'message': 'not found'}, 404),
      };
    });
  });
  tearDown(() => signedIn = false);

  Future<void> openAlerts(WidgetTester tester) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: NotificationsScreen()));
    await tester.pumpAndSettle();
  }

  testWidgets('주문·배송 알림은 제목·본문으로 보이고 배송 아이콘을 쓴다', (tester) async {
    await openAlerts(tester);
    expect(find.text('주문이 완료됐어요'), findsOneWidget);
    expect(find.text('배송이 시작됐어요'), findsOneWidget);
    expect(find.text('배송이 완료됐어요'), findsOneWidget);
    expect(find.text('그릭요거트 외 1건'), findsNWidgets(3));
    expect(find.byIcon(Icons.local_shipping_outlined), findsNWidgets(3));
  });

  testWidgets('주문 알림을 누르면 읽음으로 바꾸고 그 주문 상세를 연다', (tester) async {
    await openAlerts(tester);
    await tester.tap(find.text('배송이 시작됐어요'));
    await tester.pumpAndSettle();

    expect(calls, contains('PATCH /notifications/2/read'));
    expect(calls, contains('GET /orders/7'));
    expect(find.text('주문 상세'), findsOneWidget);
    expect(find.text('그릭요거트'), findsWidgets);
  });

  test('로그인하면 서버의 배송 알림 설정(alertShop)을 읽는다', () async {
    apiClient = MockClient((request) async {
      if (request.url.path == '/auth/login') return _json({'accessToken': 't'});
      return _json({
        'email': 'a@b.com',
        'nickname': '테스터',
        'alertMeal': true,
        'alertCrew': true,
        'alertShop': false,
      });
    });
    await login((email: 'a@b.com', password: 'abcd1234'));
    expect(userAlerts, [true, true, false]);
  });

  testWidgets('알림 설정의 "배송" 스위치는 서버의 alertShop을 바꾼다', (tester) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final original = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.toString().contains('overflowed')) return;
      original?.call(details);
    };
    addTearDown(() => FlutterError.onError = original);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: ProfileTab())),
    );
    final row = find.text('알림 설정');
    for (var i = 0; i < 12 && row.hitTestable().evaluate().isEmpty; i++) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
      await tester.pumpAndSettle();
    }
    await tester.tap(row);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(SwitchListTile, '배송'));
    await tester.pumpAndSettle();

    expect(patches, [
      {'alertShop': false},
    ]);
    expect(userAlerts[2], false);
  });
}
