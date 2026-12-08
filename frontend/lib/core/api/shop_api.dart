import '../state/body_metrics.dart';
import '../state/shop_cart.dart';
import 'auth_api.dart';

// 쇼핑 탭의 서버 요청.

/// 서버에 등록된 상품. 가격은 등록(마지막 seed) 시점 값이고, 영양 값은 없을 수 있다(지어내지 않는다).
typedef ShopProduct = ({
  int id,
  String name,
  String type,
  int price,
  String seller,
  String productUrl,
  double? calories,
  double? carbs,
  double? protein,
  double? fat,
  // 상품 이미지(assets/… 또는 https://…). 없으면 이름·종류별 일러스트를 쓴다(product_image.dart).
  String? imageUrl,
});

/// AI(또는 규칙)가 고른 추천 하나.
typedef Recommendation = ({ShopProduct product, String reason});

double? _num(Object? value) => (value as num?)?.toDouble();

ShopProduct _product(Map<String, dynamic> row) => (
  id: row['id'] as int,
  name: row['name'] as String,
  type: row['type'] as String,
  price: row['price'] as int,
  seller: row['seller'] as String,
  productUrl: row['productUrl'] as String,
  calories: _num(row['calories']),
  carbs: _num(row['carbs']),
  protein: _num(row['protein']),
  fat: _num(row['fat']),
  imageUrl: row['imageUrl'] as String?,
);

/// 판매 중인 등록 상품 전체(id 순). 검색·종류 필터는 화면에서 한다.
Future<List<ShopProduct>> fetchProducts() async {
  final rows = await send('GET', '/shop/products');
  return [for (final row in rows as List) _product(row)];
}

/// 오늘 식단과 프로필 목표로 고른 추천 상품(4~6개, 등록 상품이 없으면 빈 목록).
/// [refresh]면 서버가 최근 추천한 상품을 빼고 고른다.
Future<List<Recommendation>> fetchRecommendations({
  bool refresh = false,
}) async {
  // /ai/tip처럼 프로필로 계산한 하루 목표(홈 화면과 같은 값)를 함께 보낸다
  final macros = macroGoals;
  final rows = await send(
    'GET',
    '/shop/recommendations?refresh=$refresh&calories=$calorieGoal'
        '&carbs=${macros.carbs}&protein=${macros.protein}&fat=${macros.fat}',
  );
  return [
    for (final row in rows as List)
      (product: _product(row['product']), reason: row['reason'] as String),
  ];
}

// ---- 장바구니 (서버 저장) ----

/// 장바구니 한 줄. 판매가 끝난 상품이면 [active]가 false(주문할 수 없다).
typedef CartLine = ({int id, int quantity, bool active, ShopProduct product});

List<CartLine> _cart(Object? rows) => [
  for (final row in rows as List)
    (
      id: row['id'] as int,
      quantity: row['quantity'] as int,
      active: row['product']['isActive'] as bool? ?? true,
      product: _product(row['product']),
    ),
];

/// 서버 응답을 공유 상태(shopCart)에도 넣는다. 배지·하단 바가 바로 바뀐다.
List<CartLine> _keep(List<CartLine> lines) {
  shopCart.set(lines);
  return lines;
}

Future<List<CartLine>> fetchCart() async =>
    _keep(_cart(await send('GET', '/cart')));

/// 담기(이미 있으면 수량을 더한다). 바뀐 장바구니 전체를 돌려준다.
Future<List<CartLine>> addToCart(int productId, {int quantity = 1}) async =>
    _keep(
      _cart(
        await send('POST', '/cart', {
          'productId': productId,
          'quantity': quantity,
        }),
      ),
    );

Future<List<CartLine>> updateCartLine(int id, int quantity) async =>
    _keep(_cart(await send('PATCH', '/cart/$id', {'quantity': quantity})));

Future<List<CartLine>> removeCartLine(int id) async =>
    _keep(_cart(await send('DELETE', '/cart/$id')));

// ---- 주문 · 모의 결제 ----

typedef OrderLine = ({String productName, int price, int quantity});

/// 주문. 금액은 서버가 등록 가격 × 수량으로 계산한 값이다.
/// [payAmount] = [amount](상품 금액) − [pointsUsed](쓴 포인트, 1P = 1원). 서버가 계산한다.
typedef ShopOrder = ({
  int id,
  String orderName,
  int amount,
  int pointsUsed,
  int payAmount,
  String status, // READY(결제 전) · PAID(모의 결제 완료) · CANCELED
  DateTime createdAt,
  DateTime? paidAt,
  List<OrderLine> items,
});

ShopOrder _order(Map<String, dynamic> row) => (
  id: row['id'] as int,
  orderName: row['orderName'] as String,
  amount: row['amount'] as int,
  pointsUsed: row['pointsUsed'] as int? ?? 0,
  payAmount: row['payAmount'] as int? ?? row['amount'] as int,
  status: row['status'] as String,
  createdAt: DateTime.parse(row['createdAt'] as String).toLocal(),
  paidAt: switch (row['paidAt']) {
    final String at => DateTime.parse(at).toLocal(),
    _ => null,
  },
  items: [
    for (final item in (row['items'] as List? ?? const []))
      (
        productName: item['productName'] as String,
        price: item['price'] as int,
        quantity: item['quantity'] as int,
      ),
  ],
);

/// 결제 전 주문(READY)을 만든다. 금액은 보내지 않는다(서버가 계산).
Future<ShopOrder> createOrder(
  List<({int productId, int quantity})> items, {
  bool fromCart = false,
}) async => _order(
  await send('POST', '/orders', {
    'items': [
      for (final i in items) {'productId': i.productId, 'quantity': i.quantity},
    ],
    'fromCart': fromCart,
  }),
);

/// 모의 결제(실제 결제 없음). 결제된 주문을 돌려준다.
/// [usePoints]만큼 포인트를 쓴다. 보유·결제 금액을 넘는지는 서버가 다시 확인한다(넘으면 400).
Future<ShopOrder> payOrder(int id, {int usePoints = 0}) async =>
    _order(await send('POST', '/orders/$id/pay', {'usePoints': usePoints}));

/// 결제 끝난 내 주문(최근 순).
Future<List<ShopOrder>> fetchOrders() async => [
  for (final row in await send('GET', '/orders') as List) _order(row),
];

// ---- 데모 정기 구독 (첫 회만 모의 결제, 자동 결제 없음) ----

const subscriptionCycles = ['1주', '2주', '4주'];

typedef ShopSubscription = ({
  int id,
  int productId,
  String productName,
  int price,
  int quantity,
  String cycle, // '1주' · '2주' · '4주'
  String status, // ACTIVE · CANCELED
  DateTime createdAt,
  DateTime? canceledAt,
});

ShopSubscription _subscription(Map<String, dynamic> row) => (
  id: row['id'] as int,
  productId: row['productId'] as int,
  productName: row['productName'] as String,
  price: row['price'] as int,
  quantity: row['quantity'] as int,
  cycle: row['cycle'] as String,
  status: row['status'] as String,
  createdAt: DateTime.parse(row['createdAt'] as String).toLocal(),
  canceledAt: switch (row['canceledAt']) {
    final String at => DateTime.parse(at).toLocal(),
    _ => null,
  },
);

/// 구독 시작: 서버가 첫 회 주문을 만들고 모의 결제까지 한다.
Future<({ShopSubscription subscription, ShopOrder order})> subscribe(
  int productId, {
  required int quantity,
  required String cycle,
}) async {
  final row = await send('POST', '/subscriptions', {
    'productId': productId,
    'quantity': quantity,
    'cycle': cycle,
  });
  return (
    subscription: _subscription(row['subscription']),
    order: _order(row['order']),
  );
}

/// 내 구독(최근 순).
Future<List<ShopSubscription>> fetchSubscriptions() async => [
  for (final row in await send('GET', '/subscriptions') as List)
    _subscription(row),
];

/// 구독 해지(ACTIVE → CANCELED).
Future<ShopSubscription> cancelSubscription(int id) async =>
    _subscription(await send('POST', '/subscriptions/$id/cancel'));
