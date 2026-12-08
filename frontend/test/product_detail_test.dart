import 'dart:convert';

import 'package:capstone/core/state/shop_cart.dart';
import 'package:capstone/core/api/auth_api.dart';
import 'package:capstone/core/api/shop_api.dart';
import 'package:capstone/features/shop/presentation/product_detail_screen.dart';
import 'package:capstone/features/shop/presentation/product_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

/// 실제 브라우저를 띄우지 않고 어떤 주소를 어떤 방식으로 열었는지 기록한다.
class _FakeLauncher extends Fake
    with MockPlatformInterfaceMixin
    implements UrlLauncherPlatform {
  final opened = <(String, PreferredLaunchMode)>[];

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened.add((url, options.mode));
    return true;
  }
}

const ShopProduct _plain = (
  id: 12,
  name: '[풀무원다논] 그릭요거트 플레인 400g',
  type: '간식',
  price: 4780,
  seller: '컬리',
  productUrl: 'https://www.kurly.com/goods/5035209',
  calories: null,
  carbs: null,
  protein: null,
  fat: null,
  nutritionBasis: null,
  imageUrl: null,
);

const ShopProduct _withNutrition = (
  id: 7,
  name: '닭가슴살 1kg',
  type: '식재료',
  price: 12900,
  seller: '쿠팡',
  productUrl: 'https://www.coupang.com/vp/products/7',
  calories: 1090,
  carbs: null,
  protein: 230,
  fat: 12.4,
  nutritionBasis: '1팩(1kg)당',
  imageUrl: null,
);

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  late List<http.Request> requests;
  late http.Response Function() cartResponse;
  late _FakeLauncher launcher;

  setUp(() {
    shopCart.clear(); // 앞 테스트의 장바구니 배지가 남지 않게
    SharedPreferences.setMockInitialValues({'access_token': 't'});
    signedIn = true;
    requests = [];
    cartResponse = () => _json([]);
    apiClient = MockClient((request) async {
      requests.add(request);
      return switch (request.url.path) {
        '/cart' => cartResponse(),
        _ => _json({'message': 'not found'}, 404),
      };
    });
    launcher = _FakeLauncher();
    UrlLauncherPlatform.instance = launcher;
  });

  tearDown(() => signedIn = false);

  Future<void> pump(
    WidgetTester tester,
    ShopProduct product, {
    String? reason,
  }) async {
    tester.view.physicalSize = const Size(402, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: ProductDetailScreen(product: product, reason: reason),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('큰 사진, 이름, 판매처, 등록 시점 가격, 종류 태그', (tester) async {
    await pump(tester, _plain);
    expect(find.text('상품 정보'), findsOneWidget);
    expect(find.text('[풀무원다논] 그릭요거트 플레인 400g'), findsOneWidget);
    expect(find.text('판매처 컬리'), findsOneWidget);
    expect(find.text('등록 시점 가격'), findsOneWidget);
    expect(find.text('4,780원'), findsOneWidget);
    expect(find.text('간식'), findsOneWidget);
    // 화면 너비(402 - 좌우 여백 40)의 정사각형 사진
    final image = tester.widget<ProductImage>(find.byType(ProductImage));
    expect(image.size, 362);
    expect(tester.getSize(find.byType(ProductImage)), const Size(362, 362));
  });

  testWidgets('영양 정보가 없으면 – 와 안내 문구', (tester) async {
    await pump(tester, _plain);
    for (final label in ['칼로리', '탄수화물', '단백질', '지방']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('–'), findsNWidgets(4));
    expect(find.text('영양 정보가 등록되지 않았어요. 판매처에서 확인해 주세요.'), findsOneWidget);
    // 기준량이 없으면 제목은 "영양 정보", 참고용 문구는 겹치지 않게 뺀다
    expect(find.text('영양 정보'), findsOneWidget);
    expect(find.textContaining('참고용'), findsNothing);
  });

  testWidgets('영양 정보가 있으면 값과 단위, 빈 칸만 –', (tester) async {
    await pump(tester, _withNutrition);
    expect(find.text('1,090kcal'), findsOneWidget);
    expect(find.text('230g'), findsOneWidget);
    expect(find.text('12g'), findsOneWidget);
    expect(find.text('–'), findsOneWidget); // 탄수화물
    expect(find.textContaining('영양 정보가 등록되지 않았어요'), findsNothing);
  });

  testWidgets('영양기준이 있으면 제목에 붙이고, 아래에 참고용 안내', (tester) async {
    await pump(tester, _withNutrition);
    expect(find.text('1팩(1kg)당 영양 정보'), findsOneWidget);
    expect(find.text('영양 정보'), findsNothing);
    expect(find.text('영양 정보는 참고용이에요. 정확한 값은 판매처에서 확인해 주세요.'), findsOneWidget);
    // 참고용 문구는 4칸 아래에 있다
    expect(
      tester.getTopLeft(find.textContaining('참고용')).dy,
      greaterThan(tester.getTopLeft(find.text('1,090kcal')).dy),
    );
  });

  testWidgets('칼로리만 있는 상품은 나머지 3칸이 –', (tester) async {
    const ShopProduct kcalOnly = (
      id: 12,
      name: '[풀무원다논] 그릭요거트 플레인 400g',
      type: '간식',
      price: 4780,
      seller: '컬리',
      productUrl: 'https://www.kurly.com/goods/5035209',
      calories: 105,
      carbs: null,
      protein: null,
      fat: null,
      nutritionBasis: '100g당',
      imageUrl: null,
    );
    await pump(tester, kcalOnly);
    expect(find.text('100g당 영양 정보'), findsOneWidget);
    expect(find.text('105kcal'), findsOneWidget);
    expect(find.text('–'), findsNWidgets(3));
    expect(find.textContaining('참고용'), findsOneWidget);
    expect(find.textContaining('추정했어요'), findsNothing);
  });

  testWidgets('영양기준에 "추정"이 있으면 추정 안내 문구로 바꾼다', (tester) async {
    const ShopProduct kit = (
      id: 4,
      name: '[프레시지] 차돌박이 숙주볶음 2인분 냉장 밀키트',
      type: '밀키트',
      price: 15900,
      seller: 'SSG.COM',
      productUrl: 'https://m.ssg.com/item/itemView.ssg?itemId=4',
      calories: 498,
      carbs: 26,
      protein: 42,
      fat: 25,
      nutritionBasis: '1인분(300g) 추정',
      imageUrl: null,
    );
    await pump(tester, kit);
    expect(find.text('1인분(300g) 추정 영양 정보'), findsOneWidget);
    expect(find.text('498kcal'), findsOneWidget);
    expect(find.text('–'), findsNothing);
    expect(
      find.text('비슷한 음식의 일반적인 값으로 추정했어요. 정확한 값은 판매처에서 확인해 주세요.'),
      findsOneWidget,
    );
    expect(find.textContaining('참고용'), findsNothing);
  });

  testWidgets('추정값이 칼로리만 있으면 나머지 3칸 –와 추정 안내', (tester) async {
    const ShopProduct kit = (
      id: 9,
      name: '프레시밀 감자 짜글이 밀키트 2~3인분',
      type: '밀키트',
      price: 9900,
      seller: '쿠팡',
      productUrl: 'https://www.coupang.com/vp/products/9',
      calories: 320,
      carbs: null,
      protein: null,
      fat: null,
      nutritionBasis: '1인분(250g) 추정',
      imageUrl: null,
    );
    await pump(tester, kit);
    expect(find.text('1인분(250g) 추정 영양 정보'), findsOneWidget);
    expect(find.text('320kcal'), findsOneWidget);
    expect(find.text('–'), findsNWidgets(3));
    expect(find.textContaining('추정했어요'), findsOneWidget);
  });

  testWidgets('AI 추천 이유는 있을 때만 보인다', (tester) async {
    await pump(tester, _plain, reason: '단백질을 채우기 좋은 간식이에요');
    expect(find.text('✦ AI 추천 이유'), findsOneWidget);
    expect(find.text('단백질을 채우기 좋은 간식이에요'), findsOneWidget);
    expect(find.text('AI 추천'), findsOneWidget); // 태그

    await pump(tester, _withNutrition);
    expect(find.text('✦ AI 추천 이유'), findsNothing);
    expect(find.text('AI 추천'), findsNothing);
  });

  testWidgets('버튼 4개: 아래 고정 [장바구니 담기][바로 구매], 그 위 [정기 배송][판매처에서 보기]', (
    tester,
  ) async {
    await pump(tester, _plain);
    final cart = tester.getRect(find.text('장바구니 담기'));
    final buy = tester.getRect(find.text('바로 구매'));
    final sub = tester.getRect(find.text('정기 배송'));
    final seller = tester.getRect(find.text('판매처에서 보기'));
    expect(cart.center.dy, closeTo(buy.center.dy, 1)); // 같은 줄
    expect(sub.center.dy, closeTo(seller.center.dy, 1));
    expect(sub.center.dy, lessThan(cart.center.dy)); // 작은 버튼이 위
    // 아래 두 버튼은 크게(높이 52)
    expect(
      tester.getSize(find.widgetWithText(OutlinedButton, '장바구니 담기')).height,
      52,
    );
    expect(
      tester.getSize(find.widgetWithText(FilledButton, '바로 구매')).height,
      52,
    );
    expect(
      tester.getSize(find.widgetWithText(OutlinedButton, '정기 배송')).height,
      lessThan(52),
    );
  });

  testWidgets('[장바구니 담기]는 POST /cart로 담고 알린다', (tester) async {
    await pump(tester, _plain);
    await tester.tap(find.text('장바구니 담기'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final post = requests.singleWhere((r) => r.method == 'POST');
    expect(post.url.path, '/cart');
    expect(jsonDecode(post.body), {'productId': 12, 'quantity': 1});
    expect(find.text('장바구니에 담았어요'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5)); // 토스트가 사라지게
  });

  testWidgets('[장바구니 담기] 실패면 서버 메시지를 알린다', (tester) async {
    cartResponse = () => _json({'message': '판매가 끝난 상품이에요.'}, 400);
    await pump(tester, _plain);
    await tester.tap(find.text('장바구니 담기'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('판매가 끝난 상품이에요.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('[바로 구매]는 이 상품 1개로 모의 결제 화면을 연다', (tester) async {
    await pump(tester, _plain);
    await tester.tap(find.text('바로 구매'));
    await tester.pumpAndSettle();
    expect(find.text('결제 확인'), findsOneWidget);
    expect(find.text('결제하기 · 4,780원'), findsOneWidget);
  });

  testWidgets('[정기 배송]은 데모 구독 화면을 연다', (tester) async {
    await pump(tester, _plain);
    await tester.tap(find.text('정기 배송'));
    await tester.pumpAndSettle();
    expect(find.text('정기 구독'), findsOneWidget);
    expect(find.text('첫 회 결제하기 · 4,780원'), findsOneWidget);
  });

  testWidgets('[판매처에서 보기]는 상품 URL을 인앱 브라우저로 연다', (tester) async {
    await pump(tester, _plain);
    await tester.tap(find.text('판매처에서 보기'));
    await tester.pumpAndSettle();
    expect(launcher.opened, [
      (
        'https://www.kurly.com/goods/5035209',
        PreferredLaunchMode.inAppBrowserView,
      ),
    ]);
  });

  Map<String, Object?> line(int quantity) => {
    'id': 1,
    'productId': 12,
    'quantity': quantity,
    'product': {
      'id': 12,
      'name': '[풀무원다논] 그릭요거트 플레인 400g',
      'type': '간식',
      'price': 4780,
      'seller': '컬리',
      'productUrl': 'https://www.kurly.com/goods/5035209',
      'imageUrl': null,
      'calories': null,
      'carbs': null,
      'protein': null,
      'fat': null,
      'isActive': true,
    },
  };

  testWidgets('앱바에 장바구니 아이콘: 0개면 배지 숨김, 담으면 빨간 숫자', (tester) async {
    cartResponse = () => _json([line(2)]);
    await pump(tester, _plain);
    final badgeFinder = find.byKey(const ValueKey('cart-badge'));
    expect(
      find.descendant(of: find.byType(AppBar), matching: badgeFinder),
      findsOneWidget,
    );
    expect(tester.widget<Badge>(badgeFinder).isLabelVisible, isFalse);

    await tester.tap(find.widgetWithText(OutlinedButton, '장바구니 담기'));
    await tester.pumpAndSettle();
    expect(tester.widget<Badge>(badgeFinder).isLabelVisible, isTrue);
    expect(
      find.descendant(of: badgeFinder, matching: find.text('2')),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('앱바 장바구니 아이콘을 누르면 장바구니 화면', (tester) async {
    cartResponse = () => _json([line(1)]);
    await pump(tester, _plain);
    await tester.tap(find.byTooltip('장바구니'));
    await tester.pumpAndSettle();
    expect(find.byType(ProductDetailScreen), findsNothing);
    expect(find.text('[풀무원다논] 그릭요거트 플레인 400g'), findsOneWidget);
    expect(find.text('결제하기 · 4,780원'), findsOneWidget);
  });

  testWidgets('담은 뒤 알림의 [장바구니 보기]를 누르면 장바구니 화면', (tester) async {
    cartResponse = () => _json([line(1)]);
    await pump(tester, _plain);
    await tester.tap(find.widgetWithText(OutlinedButton, '장바구니 담기'));
    await tester.pumpAndSettle();
    expect(find.text('장바구니에 담았어요'), findsOneWidget);
    // 아래 고정 버튼과 겹치지 않는다
    final toast = find
        .descendant(of: find.byType(SnackBar), matching: find.byType(Material))
        .first;
    expect(
      tester.getRect(toast).bottom,
      lessThanOrEqualTo(tester.getRect(find.text('바로 구매')).top),
    );
    await tester.tap(find.text('장바구니 보기'));
    await tester.pumpAndSettle();
    expect(find.byType(ProductDetailScreen), findsNothing);
    expect(find.text('결제하기 · 4,780원'), findsOneWidget);
  });

  testWidgets('모의 결제 안내와 사진 출처를 보여 준다', (tester) async {
    await pump(tester, _plain);
    expect(find.text('모의 결제 · 실제로 돈이 빠져나가지 않아요'), findsOneWidget);
    expect(find.text(productPhotoCredit), findsOneWidget);
  });
}
