import 'dart:convert';

import 'package:capstone/core/theme/app_theme.dart';
import 'package:capstone/core/state/shop_cart.dart';
import 'package:capstone/core/state/shop_recs.dart';
import 'package:capstone/core/api/auth_api.dart';
import 'package:capstone/core/state/body_metrics.dart';
import 'package:capstone/features/home/presentation/home_meal_sheet.dart';
import 'package:capstone/features/shop/presentation/product_detail_screen.dart';
import 'package:capstone/features/shop/presentation/shop_tab.dart';
import 'package:capstone/features/shop/presentation/shop_ui.dart'
    show openProductPage;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart' show LaunchMode;
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

/// 실제 브라우저를 띄우지 않고 어떤 주소를 어떤 방식으로 열었는지 기록한다.
class _FakeLauncher extends Fake
    with MockPlatformInterfaceMixin
    implements UrlLauncherPlatform {
  final opened = <(String, PreferredLaunchMode)>[];
  bool result = true;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened.add((url, options.mode));
    return result;
  }
}

Map<String, Object?> _product(
  int id,
  String name, {
  int price = 12900,
  String type = '간식',
  num? calories,
}) => {
  'id': id,
  'name': name,
  'type': type,
  'price': price,
  'seller': '컬리',
  'productUrl': 'https://www.kurly.com/goods/$id',
  'imageUrl': null,
  'calories': calories,
  'carbs': null,
  'protein': null,
  'fat': null,
  'isActive': true,
  'createdAt': '2026-12-04T00:00:00.000Z',
};

Map<String, Object?> _rec(Map<String, Object?> product, String reason) => {
  'product': product,
  'reason': reason,
};

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

final _yogurt = _product(1, '그릭요거트 플레인 400g', calories: 380);
final _chicken = _product(2, '닭가슴살 1kg', price: 62560, type: '식재료');
final _mealkit = _product(3, '찹스테이크 밀키트', price: 9900, type: '밀키트');

void main() {
  late List<Uri> requests;
  late http.Response Function() products;
  late http.Response Function() recommendations;
  late List<Map<String, Object?>> cart;
  late _FakeLauncher launcher;

  List<Uri> called(String path) => [
    for (final uri in requests)
      if (uri.path == path) uri,
  ];

  setUp(() {
    shopCart.clear(); // 앞 테스트의 장바구니 배지가 남지 않게
    shopRecs.clear(); // 앞 테스트의 추천(공유 상태)이 남지 않게
    SharedPreferences.setMockInitialValues({'access_token': 't'});
    signedIn = true;
    requests = [];
    products = () => _json([_yogurt, _chicken, _mealkit]);
    recommendations = () => _json([_rec(_chicken, '오늘 단백질이 부족해 채우기 좋아요')]);
    apiClient = MockClient((request) async {
      requests.add(request.url);
      return switch (request.url.path) {
        '/shop/products' => products(),
        '/shop/recommendations' => recommendations(),
        '/cart' when request.method == 'POST' => () {
          final id = (jsonDecode(request.body) as Map)['productId'] as int;
          final product = [
            _yogurt,
            _chicken,
            _mealkit,
          ].firstWhere((p) => p['id'] == id);
          final line = cart.where((l) => l['productId'] == id).firstOrNull;
          if (line != null) {
            line['quantity'] = (line['quantity'] as int) + 1;
          } else {
            cart.add({
              'id': cart.length + 1,
              'productId': id,
              'quantity': 1,
              'product': product,
            });
          }
          return _json(cart);
        }(),
        '/cart' => _json(cart),
        final path when path.startsWith('/cart/') => () {
          final id = int.parse(path.split('/').last);
          if (request.method == 'DELETE') {
            cart.removeWhere((l) => l['id'] == id);
          } else {
            final q = (jsonDecode(request.body) as Map)['quantity'] as int;
            cart.firstWhere((l) => l['id'] == id)['quantity'] = q;
          }
          return _json(cart);
        }(),
        _ => _json({'message': 'not found'}, 404),
      };
    });
    cart = [];
    launcher = _FakeLauncher();
    UrlLauncherPlatform.instance = launcher;
  });

  tearDown(() => signedIn = false);

  Future<void> pump(
    WidgetTester tester, {
    bool active = true,
    Map<String, HomeMeal> todayMeals = const {},
  }) async {
    tester.view.physicalSize = const Size(402, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ShopTab(active: active, todayMeals: todayMeals),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder card(String name) => find.ancestor(
    of: find.text(name),
    matching: find.byWidgetPredicate(
      (w) => w is Container && w.decoration is BoxDecoration,
    ),
  );

  testWidgets('예전 쇼핑 탭 상단(제목·검색)과 목록(AI 패널·카테고리·정렬)을 그대로 보여 준다', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('쇼핑'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.textContaining('오늘 남은 칼로리'), findsOneWidget);
    expect(find.text('카테고리 선택'), findsOneWidget);
    expect(find.text('전체 상품'), findsOneWidget);
    expect(find.text('상품 3개'), findsOneWidget);
    expect(find.text('AI 추천순'), findsOneWidget);
    expect(find.text('AI 추천 상품만 보기'), findsOneWidget);
    // 지어낸 값은 없다
    for (final fake in ['적합도', '최저가', '가격 비교', '할인', '별점']) {
      expect(find.textContaining(fake), findsNothing, reason: fake);
    }
  });

  testWidgets('AI 패널은 홈과 같은 목표·오늘 식단으로 남은 양을 계산한다', (tester) async {
    const meals = <String, HomeMeal>{
      '아침': (type: '아침', values: ['오트밀', '400', '60', '20', '10']),
    };
    await pump(tester, todayMeals: meals);
    final macros = macroGoals;
    String comma(int v) => v.toString().replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => ',',
    );
    expect(find.text(comma(calorieGoal - 400)), findsOneWidget);
    expect(find.text('목표 ${comma(calorieGoal)} kcal'), findsOneWidget);
    expect(find.text('${macros.carbs - 60}g 남음'), findsOneWidget);
    expect(find.text('${macros.protein - 20}g 남음'), findsOneWidget);
    expect(find.text('${macros.fat - 10}g 남음'), findsOneWidget);
    expect(find.text('점심·저녁·간식'), findsOneWidget); // 아직 기록 안 한 끼니

    // 서버에도 같은 목표를 보낸다
    final query = called('/shop/recommendations').single.queryParameters;
    expect(query['refresh'], 'false');
    expect(query['calories'], '$calorieGoal');
    expect(query['carbs'], '${macros.carbs}');
    expect(query['protein'], '${macros.protein}');
    expect(query['fat'], '${macros.fat}');
  });

  testWidgets('등록 상품 카드: 종류·이름·판매처·등록 시점 가격, 추천이면 AI 추천 태그와 이유', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('그릭요거트 플레인 400g'), findsOneWidget);
    expect(find.text('380kcal'), findsOneWidget); // 있는 영양 값만
    expect(find.textContaining('12,900원'), findsOneWidget);
    expect(find.textContaining('62,560원'), findsOneWidget);
    expect(find.text('컬리'), findsNWidgets(3));
    expect(find.text('등록 시점 가격'), findsNWidgets(3));
    expect(find.text('AI 추천'), findsOneWidget);
    expect(find.text('오늘 단백질이 부족해 채우기 좋아요'), findsOneWidget);
    // AI 추천순: 추천 상품이 맨 위
    expect(
      tester.getTopLeft(find.text('닭가슴살 1kg')).dy,
      lessThan(tester.getTopLeft(find.text('그릭요거트 플레인 400g')).dy),
    );
  });

  testWidgets('상품 카드에 이름·종류로 고른 일러스트를 보여 준다 (imageUrl 없음)', (tester) async {
    await pump(tester);
    for (final (name, file) in [
      ('그릭요거트 플레인 400g', 'yogurt'),
      ('닭가슴살 1kg', 'chicken'),
      ('찹스테이크 밀키트', 'steak'),
    ]) {
      expect(
        find.descendant(
          of: card(name).first,
          matching: find.byKey(ValueKey('assets/images/products/$file.svg')),
        ),
        findsOneWidget,
        reason: name,
      );
    }
  });

  testWidgets('목록 아래에 상품 이미지 출처를 작게 표시한다', (tester) async {
    await pump(tester);
    // 화면 높이를 넉넉히 잡아(pump) 목록 끝까지 보인다
    expect(find.text('상품 이미지 출처: 각 판매처 (수업 발표용)'), findsOneWidget);
    final credit = tester.widget<Text>(find.text('상품 이미지 출처: 각 판매처 (수업 발표용)'));
    expect(credit.style?.fontSize, lessThanOrEqualTo(12));
  });

  testWidgets('검색·카테고리·AI 추천만 보기·낮은 가격순', (tester) async {
    await pump(tester);
    await tester.enterText(find.byType(TextField), '요거트');
    await tester.pumpAndSettle();
    expect(find.text('상품 1개'), findsOneWidget);
    expect(find.text('그릭요거트 플레인 400g'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('카테고리 선택'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('밀키트').last);
    await tester.pumpAndSettle();
    expect(find.text('상품 1개'), findsOneWidget);
    expect(find.text('찹스테이크 밀키트'), findsOneWidget);

    await tester.tap(find.byTooltip('카테고리 선택'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('전체 상품').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text('상품 1개'), findsOneWidget);
    expect(find.text('닭가슴살 1kg'), findsOneWidget);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('정렬 선택'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('낮은 가격순').last);
    await tester.pumpAndSettle();
    final ys = [
      for (final name in ['찹스테이크 밀키트', '그릭요거트 플레인 400g', '닭가슴살 1kg'])
        tester.getTopLeft(find.text(name)).dy,
    ];
    expect(ys, [...ys]..sort());
  });

  Future<void> add(WidgetTester tester, String name) async {
    await tester.tap(
      find.descendant(
        of: card(name).first,
        matching: find.widgetWithText(OutlinedButton, '장바구니 담기'),
      ),
    );
    await tester.pumpAndSettle();
  }

  Badge cartBadge(WidgetTester tester) =>
      tester.widget<Badge>(find.byKey(const ValueKey('cart-badge')));

  testWidgets('[장바구니 담기]: 빨간 배지(수량 합계)와 하단 바(N개 담김 · 합계)가 바뀐다', (tester) async {
    await pump(tester);
    // 비어 있으면 배지 숫자와 바를 숨긴다
    expect(cartBadge(tester).isLabelVisible, isFalse);
    expect(find.byKey(const ValueKey('cart-bar')), findsNothing);

    await add(tester, '그릭요거트 플레인 400g');
    await add(tester, '그릭요거트 플레인 400g');
    await add(tester, '닭가슴살 1kg');
    // 종류 2개가 아니라 수량 합계 3개
    expect(
      find.text('장바구니 3개 담김 · 합계 88,360원'),
      findsOneWidget,
    ); // 12,900×2 + 62,560
    expect(find.text('이동하기'), findsOneWidget);
    final badge = cartBadge(tester);
    expect(badge.isLabelVisible, isTrue);
    expect(badge.backgroundColor, AppTheme.danger);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('cart-badge')),
        matching: find.text('3'),
      ),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 5)); // 토스트가 사라지게
  });

  testWidgets('담으면 "장바구니에 담았어요 [장바구니 보기]"가 하단 바 위에 뜨고, 누르면 장바구니', (
    tester,
  ) async {
    await pump(tester);
    await add(tester, '닭가슴살 1kg');
    expect(find.text('장바구니에 담았어요'), findsOneWidget);
    final snack = tester.widget<SnackBar>(find.byType(SnackBar));
    expect((snack.margin! as EdgeInsets).bottom, greaterThanOrEqualTo(24 + 56));
    // 알림 상자는 하단 바보다 위에 있다
    final toast = find
        .descendant(of: find.byType(SnackBar), matching: find.byType(Material))
        .first;
    expect(
      tester.getRect(toast).bottom,
      lessThanOrEqualTo(
        tester.getRect(find.byKey(const ValueKey('cart-bar'))).top,
      ),
    );
    await tester.tap(find.text('장바구니 보기'));
    await tester.pumpAndSettle();
    expect(find.text('장바구니'), findsWidgets);
    expect(find.text('닭가슴살 1kg'), findsOneWidget);
    expect(find.byType(ShopTab), findsNothing);
  });

  testWidgets('[이동하기]는 장바구니를 열고, 거기서 수량을 바꾸거나 빼면 배지·바가 바로 바뀐다', (tester) async {
    await pump(tester);
    await add(tester, '그릭요거트 플레인 400g');
    await add(tester, '닭가슴살 1kg');
    await tester.pump(const Duration(seconds: 5));
    final cartReads = called('/cart').length;

    await tester.tap(find.text('이동하기'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('수량 늘리기').first); // 요거트 2개
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('장바구니에서 빼기').last); // 닭가슴살 빼기
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('장바구니 2개 담김 · 합계 25,800원'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('cart-badge')),
        matching: find.text('2'),
      ),
      findsOneWidget,
    );
    // 돌아와서 서버를 다시 읽지 않아도 바뀐다 (GET /cart는 장바구니 화면을 열 때 1번뿐)
    expect(called('/cart').length, cartReads + 1);

    // 모두 빼면 바와 배지 숫자가 사라진다
    await tester.tap(find.text('이동하기'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('장바구니에서 빼기'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cart-bar')), findsNothing);
    expect(cartBadge(tester).isLabelVisible, isFalse);
  });

  testWidgets('장바구니 아이콘과 상품 카드는 탭바 없는 전체 화면으로 연다', (tester) async {
    await pump(tester);
    await tester.tap(find.byTooltip('장바구니'));
    await tester.pumpAndSettle();
    expect(find.text('장바구니가 비어 있어요.'), findsOneWidget);
    expect(find.byType(ShopTab), findsNothing); // 쇼핑 탭(과 그 위 화면)을 덮는다
    await tester.pageBack();
    await tester.pumpAndSettle();

    // 카드 아무 곳(이름)을 누르면 상세 화면
    await tester.tap(find.text('닭가슴살 1kg'));
    await tester.pumpAndSettle();
    expect(find.byType(ProductDetailScreen), findsOneWidget);
    expect(find.byType(ShopTab), findsNothing);
    expect(find.text('상품 정보'), findsOneWidget);
    expect(find.text('오늘 단백질이 부족해 채우기 좋아요'), findsOneWidget); // 추천 이유를 넘긴다

    // 상세 화면 [바로 구매] → 기존 모의 결제 흐름
    await tester.tap(find.text('바로 구매'));
    await tester.pumpAndSettle();
    expect(find.text('결제 확인'), findsOneWidget);
    expect(find.text('결제하기 · 62,560원'), findsOneWidget); // 그 상품 1개
    await tester.pageBack();
    await tester.pumpAndSettle();

    // 상세 화면 [정기 배송] → 데모 구독 화면
    await tester.tap(find.text('정기 배송'));
    await tester.pumpAndSettle();
    expect(find.text('정기 구독'), findsOneWidget);
    expect(find.text('첫 회 결제하기 · 62,560원'), findsOneWidget);
  });

  testWidgets('카드에는 [장바구니 담기]만 남고, 구매·구독·판매처 버튼은 상세 화면에 있다', (tester) async {
    await pump(tester);
    final chicken = card('닭가슴살 1kg').first;
    expect(
      find.descendant(
        of: chicken,
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: chicken, matching: find.text('장바구니 담기')),
      findsOneWidget,
    );
    for (final gone in ['앱에서 구매', '정기 구독 (데모)', '홈페이지에서 보기', '외부에서 열기']) {
      expect(find.text(gone), findsNothing, reason: gone);
    }
  });

  testWidgets('상세 화면에서 담고 돌아오면 장바구니 배지를 다시 읽는다', (tester) async {
    await pump(tester);
    await tester.tap(find.text('그릭요거트 플레인 400g'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, '장바구니 담기'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(Badge), matching: find.text('1')),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 5)); // 토스트가 사라지게
  });
  testWidgets('새로고침 버튼과 당겨서 새로고침은 refresh=true로 추천을 다시 부른다', (tester) async {
    await pump(tester);
    recommendations = () => _json([_rec(_mealkit, '오늘 칼로리가 남아 한 끼로 좋아요')]);
    await tester.tap(find.byTooltip('새로 추천받기'));
    await tester.pumpAndSettle();
    expect(
      called('/shop/recommendations').last.queryParameters['refresh'],
      'true',
    );
    expect(find.text('오늘 칼로리가 남아 한 끼로 좋아요'), findsOneWidget);

    final gesture = await tester.startGesture(
      tester.getTopLeft(find.byType(ListView)) + const Offset(100, 20),
    );
    for (var i = 0; i < 25; i++) {
      await gesture.moveBy(const Offset(0, 40));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up(); // 당겨서 새로고침
    await tester.pumpAndSettle();
    expect(called('/shop/recommendations'), hasLength(3));
    expect(called('/shop/products'), hasLength(3));
    expect(
      called('/shop/recommendations').last.queryParameters['refresh'],
      'true',
    );
  });

  testWidgets('등록 상품이 없으면 안내를 보여 준다', (tester) async {
    products = () => _json([]);
    recommendations = () => _json([]);
    await pump(tester);
    expect(find.text('등록된 상품이 아직 없어요.'), findsOneWidget);
  });

  testWidgets('상품 불러오기 실패면 오류와 다시 시도를 보여 준다', (tester) async {
    products = () => _json({'message': '잠시 후 다시 시도해 주세요.'}, 500);
    await pump(tester);
    expect(find.text('잠시 후 다시 시도해 주세요.'), findsOneWidget);

    products = () => _json([_yogurt]);
    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();
    expect(find.text('그릭요거트 플레인 400g'), findsOneWidget);
  });

  testWidgets('AI 추천만 실패하면 상품 목록은 보이고 추천만 다시 받을 수 있다', (tester) async {
    recommendations = () => _json({'message': 'AI 추천을 잠시 쓸 수 없어요.'}, 503);
    await pump(tester);
    expect(find.text('그릭요거트 플레인 400g'), findsOneWidget);
    expect(find.text('AI 추천을 잠시 쓸 수 없어요.'), findsOneWidget);

    recommendations = () => _json([_rec(_yogurt, '간식으로 곁들이기 좋아요')]);
    await tester.tap(find.text('AI 추천 다시 받기'));
    await tester.pumpAndSettle();
    expect(find.text('간식으로 곁들이기 좋아요'), findsOneWidget);
  });

  testWidgets('로그인이 만료되면(401) 다시 로그인하라고 안내한다', (tester) async {
    products = () => _json({'message': '로그인이 필요해요.'}, 401);
    await pump(tester);
    expect(find.text('로그인이 만료됐어요. 다시 로그인해 주세요.'), findsOneWidget);
  });

  testWidgets('로그인 전에는 서버를 부르지 않고 안내만 한다', (tester) async {
    signedIn = false;
    await pump(tester);
    expect(find.text('로그인하면 등록 상품과 AI 추천을 볼 수 있어요.'), findsOneWidget);
    expect(requests, isEmpty);
  });

  testWidgets('탭을 처음 열 때(active) 불러온다', (tester) async {
    await pump(tester, active: false);
    expect(requests, isEmpty);
    await pump(tester, active: true);
    expect(called('/shop/products'), hasLength(1));
    expect(called('/shop/recommendations'), hasLength(1));
  });

  testWidgets('상세 화면 [판매처에서 보기]는 인앱 브라우저로 연다', (tester) async {
    products = () => _json([_yogurt]);
    recommendations = () => _json([]);
    await pump(tester);
    await tester.tap(find.text('그릭요거트 플레인 400g'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('판매처에서 보기'));
    await tester.pumpAndSettle();
    expect(launcher.opened, [
      ('https://www.kurly.com/goods/1', PreferredLaunchMode.inAppBrowserView),
    ]);
  });
  testWidgets('페이지를 열 수 없으면 멈추지 않고 안내한다', (tester) async {
    products = () => _json([_yogurt]);
    recommendations = () => _json([]);
    launcher.result = false;
    await pump(tester);
    await tester.tap(find.text('그릭요거트 플레인 400g'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('판매처에서 보기'));
    await tester.pumpAndSettle();
    // 인앱 브라우저가 안 되면 외부 브라우저로 한 번 더 시도한 뒤 안내
    expect(launcher.opened.map((e) => e.$2), [
      PreferredLaunchMode.inAppBrowserView,
      PreferredLaunchMode.externalApplication,
    ]);
    expect(find.text('페이지를 열 수 없어요. 인터넷 연결을 확인해 주세요.'), findsOneWidget);
  });
  test('https가 아닌 주소는 열지 않는다', () async {
    expect(
      await openProductPage(
        'http://example.com',
        LaunchMode.externalApplication,
      ),
      isFalse,
    );
    expect(launcher.opened, isEmpty);
  });
}
