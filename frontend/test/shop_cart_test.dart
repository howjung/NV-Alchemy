import 'package:capstone/core/api/shop_api.dart';
import 'package:capstone/core/state/shop_cart.dart';
import 'package:capstone/core/widgets/app_overlays.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

ShopProduct _p(int id, int price) => (
  id: id,
  name: '상품$id',
  type: '간식',
  price: price,
  seller: '컬리',
  productUrl: 'https://www.kurly.com/goods/$id',
  calories: null,
  carbs: null,
  protein: null,
  fat: null,
  nutritionBasis: null,
  imageUrl: null,
);

CartLine _line(int id, int quantity, int price, {bool active = true}) =>
    (id: id, quantity: quantity, active: active, product: _p(id, price));

void main() {
  setUp(shopCart.clear);

  group('장바구니 공유 상태', () {
    test('개수는 판매 중인 상품의 수량 합계, 합계는 판매 중인 상품만', () {
      shopCart.set([
        _line(1, 2, 12900),
        _line(2, 1, 62560),
        _line(3, 5, 1000, active: false), // 판매 종료: 세지 않음
      ]);
      expect(shopCart.count, 3); // 종류 2개가 아니라 수량 3개
      expect(shopCart.total, 12900 * 2 + 62560);
    });

    test('바뀌면 듣는 화면에 알리고, clear는 비어 있으면 알리지 않는다', () {
      var calls = 0;
      void listener() => calls++;
      shopCart.addListener(listener);
      addTearDown(() => shopCart.removeListener(listener));

      shopCart.set([_line(1, 1, 1000)]);
      expect(calls, 1);
      shopCart.clear();
      expect(calls, 2);
      expect(shopCart.count, 0);
      shopCart.clear();
      expect(calls, 2);
    });

    test('배지 글자는 99를 넘으면 99+', () {
      expect(cartBadgeText(1), '1');
      expect(cartBadgeText(99), '99');
      expect(cartBadgeText(100), '99+');
    });
  });

  group('showAppToast 버튼', () {
    Future<BuildContext> pump(WidgetTester tester) async {
      late BuildContext ctx;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) {
                ctx = context;
                return const SizedBox.expand();
              },
            ),
          ),
        ),
      );
      return ctx;
    }

    testWidgets('버튼이 없으면 예전 모양(가운데 글자, 버튼 없음)', (tester) async {
      showAppToast(await pump(tester), '저장했어요');
      await tester.pump();
      final snack = tester.widget<SnackBar>(find.byType(SnackBar));
      expect(snack.action, isNull);
      expect((snack.content as Text).textAlign, TextAlign.center);
      await tester.pumpAndSettle(); // 나타나는 애니메이션이 끝난 뒤부터 시간을 잰다
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('저장했어요'), findsNothing);
    });

    testWidgets('버튼을 누르면 onAction, 4초 뒤 저절로 닫힌다', (tester) async {
      var tapped = 0;
      showAppToast(
        await pump(tester),
        '장바구니에 담았어요',
        actionLabel: '장바구니 보기',
        onAction: () => tapped++,
      );
      await tester.pumpAndSettle();
      expect(find.text('장바구니 보기'), findsOneWidget);
      await tester.tap(find.text('장바구니 보기'));
      await tester.pumpAndSettle();
      expect(tapped, 1);

      showAppToast(
        tester.element(find.byType(SizedBox).last),
        '장바구니에 담았어요',
        actionLabel: '장바구니 보기',
        onAction: () {},
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('장바구니에 담았어요'), findsNothing);
    });
  });
}
