import 'package:flutter/foundation.dart';

import '../api/shop_api.dart';

/// 장바구니 공유 상태. 쇼핑 탭 배지·하단 바, 상세 화면 배지, 장바구니 화면이 같이 본다.
/// shop_api의 장바구니 함수(fetchCart·addToCart·updateCartLine·removeCartLine)가
/// 서버 응답을 받을 때마다 [set]으로 바꾸므로, 어느 화면에서 바꿔도 다른 화면 숫자가 바로 바뀐다.
class ShopCart extends ChangeNotifier {
  List<CartLine> _lines = const [];

  List<CartLine> get lines => _lines;

  /// 배지·하단 바 숫자: 판매 중인 상품의 수량 합계 (판매 끝난 상품은 결제에서 빠지므로 세지 않는다).
  int get count =>
      _lines.fold(0, (sum, l) => l.active ? sum + l.quantity : sum);

  /// 합계 금액: 판매 중인 상품의 등록 가격 × 수량.
  int get total => _lines.fold(
    0,
    (sum, l) => l.active ? sum + l.product.price * l.quantity : sum,
  );

  void set(List<CartLine> lines) {
    _lines = List.unmodifiable(lines);
    notifyListeners();
  }

  /// 로그아웃 등. 비어 있으면 알리지 않는다.
  void clear() {
    if (_lines.isEmpty) return;
    set(const []);
  }
}

final shopCart = ShopCart();

/// 배지에 쓰는 글자. 99를 넘으면 99+.
String cartBadgeText(int count) => count > 99 ? '99+' : '$count';
