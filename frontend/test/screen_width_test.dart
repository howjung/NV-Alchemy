import 'dart:convert';
import 'dart:math' as math;

import 'package:capstone/core/api/auth_api.dart';
import 'package:capstone/core/api/shop_api.dart';
import 'package:capstone/core/state/shop_cart.dart';
import 'package:capstone/core/theme/app_theme.dart';
import 'package:capstone/core/widgets/app_overlays.dart';
import 'package:capstone/features/home/presentation/home_screens.dart';
import 'package:capstone/features/shop/presentation/checkout_screens.dart';
import 'package:capstone/features/shop/presentation/order_detail_screen.dart';
import 'package:capstone/features/shop/presentation/product_detail_screen.dart';
import 'package:capstone/features/shop/presentation/shop_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

// 크롬 개발자 도구의 휴대폰 크기(폭 320·360·412)에서 넘침(노란 줄무늬)이 없는지 본다.
// 넘치면 Flutter가 오류를 내서 테스트가 실패한다. 앱 테마와 앱 글꼴(Noto Sans KR)을 불러와 실제 화면처럼 잰다
// (테스트 기본 글꼴은 모든 글자를 정사각형으로 그려 숫자·영문이 실제보다 넓다).
// 로그인 전 화면(홈·기록·크루·프로필)은 Figma 예시 데이터, 쇼핑 화면은 가짜 서버 응답으로 그린다.

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, Object?> _productRow(int id, String name, int price) => {
  'id': id,
  'name': name,
  'type': '밀키트',
  'price': price,
  'seller': '컬리',
  'productUrl': 'https://www.kurly.com/goods/$id',
  'calories': 520,
  'carbs': 60,
  'protein': 35,
  'fat': 12,
  'imageUrl': null,
  'isActive': true,
};

final _long = _productRow(1, '[맛있닭] 저염 닭가슴살 100g x 50팩(5kg) 대용량 묶음 상품', 128600);
final _short = _productRow(2, '그릭요거트', 12900);

const ShopProduct _product = (
  id: 1,
  name: '[맛있닭] 저염 닭가슴살 100g x 50팩(5kg) 대용량 묶음 상품',
  type: '밀키트',
  price: 128600,
  seller: '컬리',
  productUrl: 'https://www.kurly.com/goods/1',
  calories: 520,
  carbs: 60,
  protein: 35,
  fat: 12,
  nutritionBasis: '1팩(421g)당',
  imageUrl: null,
);

final _paidAt = DateTime.now().toUtc();
final _order = {
  'id': 1,
  'orderName': '[맛있닭] 저염 닭가슴살 100g x 50팩(5kg) 대용량 묶음 상품 외 1건',
  'amount': 270100,
  'pointsUsed': 3000,
  'payAmount': 267100,
  'status': 'PAID',
  'createdAt': _paidAt.toIso8601String(),
  'paidAt': _paidAt.toIso8601String(),
  'shippingAt': _paidAt.add(const Duration(minutes: 2)).toIso8601String(),
  'deliveredAt': _paidAt.add(const Duration(minutes: 3)).toIso8601String(),
  'fromSubscription': false,
  'items': [
    {
      'productId': 1,
      'productName': _long['name'],
      'price': 128600,
      'quantity': 2,
      'imageUrl': null,
      'type': '밀키트',
    },
    {
      'productId': 2,
      'productName': '그릭요거트',
      'price': 12900,
      'quantity': 1,
      'imageUrl': null,
      'type': '간식',
    },
  ],
};

const _sizes = [Size(320, 568), Size(360, 740), Size(412, 915)];

void main() {
  setUpAll(() async {
    final font = FontLoader('Noto Sans KR')
      ..addFont(rootBundle.load('assets/fonts/NotoSansKR.ttf'));
    await font.load();
  });

  setUp(() {
    shopCart.clear();
    SharedPreferences.setMockInitialValues({});
    signedIn = false;
    apiClient = MockClient(
      (request) async => switch (request.url.path) {
        '/shop/products' => _json([_long, _short]),
        '/shop/recommendations' => _json([]),
        '/cart' => _json([
          {'id': 1, 'productId': 1, 'quantity': 12, 'product': _long},
          {'id': 2, 'productId': 2, 'quantity': 1, 'product': _short},
        ]),
        '/orders/1' => _json(_order),
        '/points' => _json({'balance': 1234567, 'history': []}),
        _ => _json({'message': 'not found'}, 404),
      },
    );
  });

  tearDown(() => signedIn = false);

  Future<void> pumpAt(WidgetTester tester, Size size, Widget home) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light, home: home));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  for (final size in _sizes) {
    final w = size.width.toInt();

    for (final (index, name) in [
      (0, '홈'),
      (1, '기록'),
      (2, '크루'),
      (3, '쇼핑(로그인 전)'),
      (4, '프로필'),
    ]) {
      testWidgets('폭 $w: $name 탭이 넘치지 않는다', (tester) async {
        await pumpAt(tester, size, MainShell(initialIndex: index));
      });
    }

    testWidgets('폭 $w: 쇼핑 탭(상품 목록)과 카테고리 메뉴가 넘치지 않는다', (tester) async {
      signedIn = true;
      SharedPreferences.setMockInitialValues({'access_token': 't'});
      await pumpAt(tester, size, const Scaffold(body: ShopTab()));
      final menu = find.byKey(const ValueKey('shop-category-menu'));
      // 메뉴 폭 = 목록 폭(최대 402) - 좌우 여백 20씩
      expect(
        tester.widget<AppMenu<String>>(menu).width,
        math.min(size.width, 402) - 40,
      );
      await tester.tap(menu);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('폭 $w: 장바구니·결제 확인·상품 상세·주문 상세가 넘치지 않는다', (tester) async {
      signedIn = true;
      SharedPreferences.setMockInitialValues({'access_token': 't'});
      await pumpAt(tester, size, const CartScreen());
      await pumpAt(
        tester,
        size,
        const ShopCheckoutScreen(lines: [(product: _product, quantity: 12)]),
      );
      await pumpAt(tester, size, const ProductDetailScreen(product: _product));
      await pumpAt(tester, size, const OrderDetailScreen(orderId: 1));
    });
  }

  testWidgets('넓은 크롬 창(1280)에서 하단 탭바는 본문과 같은 폭 402로 가운데에 있다', (tester) async {
    await pumpAt(tester, const Size(1280, 900), const MainShell());
    final bar = tester.getRect(find.byType(NavigationBar));
    expect(bar.width, 402);
    expect(bar.center.dx, 640);
  });

  testWidgets('좁은 화면(320)에서는 하단 탭바가 화면 폭을 그대로 쓴다', (tester) async {
    await pumpAt(tester, const Size(320, 568), const MainShell());
    expect(tester.getRect(find.byType(NavigationBar)).width, 320);
  });
}
