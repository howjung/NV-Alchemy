import 'package:flutter/material.dart';

import '../../../core/api/shop_api.dart';
import '../../../core/navigation/app_routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_overlays.dart';
import 'order_history_screen.dart';
import 'shop_ui.dart';

// 장바구니 · 결제 확인 · 결제 완료 화면 (앱 안 모의 결제).
// 모두 전체 화면으로 열려 하단 탭바가 가려진다(예전 쇼핑 탭과 같은 동작).
// 금액은 서버가 등록 가격 × 수량으로 다시 계산한다. 카드·결제수단·배송지는 받지 않는다.

/// 결제 확인 화면에 보여 줄 상품 한 줄.
typedef CheckoutLine = ({ShopProduct product, int quantity});

/// 결제가 끝나면 장바구니·결제 화면을 모두 닫고 홈(쇼핑 탭이 있는 화면)으로 돌아간다.
bool _isHome(Route<dynamic> route) =>
    route.settings.name == AppRoutes.home || route.isFirst;

Widget payButton(String label, VoidCallback? onPressed, {bool busy = false}) =>
    FilledButton(
      style: FilledButton.styleFrom(
        // [보강·하우정] 테마 자동 색은 앱 주 색보다 연해서 다른 화면 버튼과 맞춘다
        backgroundColor: AppTheme.primary,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      onPressed: busy ? null : onPressed,
      child: busy
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Text(label, style: shopBold),
    );

Widget _totalRow(int amount) => Row(
  children: [
    const Expanded(child: Text('결제 금액', style: shopBold)),
    Text(
      won(amount),
      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
    ),
  ],
);

// ---------------- 결제 확인 ----------------

/// 결제 확인: 상품·수량·금액과 모의 결제 안내, [결제하기].
/// 카드의 [앱에서 구매]는 그 상품 1개로(수량 바꿀 수 있음), 장바구니 [결제하기]는 장바구니 상품으로 연다.
class ShopCheckoutScreen extends StatefulWidget {
  const ShopCheckoutScreen({
    required this.lines,
    this.fromCart = false,
    super.key,
  });
  final List<CheckoutLine> lines;
  final bool fromCart;

  @override
  State<ShopCheckoutScreen> createState() => _ShopCheckoutScreenState();
}

class _ShopCheckoutScreenState extends State<ShopCheckoutScreen> {
  late final List<int> _quantities = [for (final l in widget.lines) l.quantity];
  bool _busy = false;
  ShopOrder? _created; // 주문은 만들었는데 결제가 실패했으면 같은 주문으로 다시 결제한다

  int get _total => [
    for (var i = 0; i < widget.lines.length; i++)
      widget.lines[i].product.price * _quantities[i],
  ].fold(0, (a, b) => a + b);

  Future<void> _pay() async {
    setState(() => _busy = true);
    try {
      final order =
          _created ??
          await createOrder([
            for (var i = 0; i < widget.lines.length; i++)
              (productId: widget.lines[i].product.id, quantity: _quantities[i]),
          ], fromCart: widget.fromCart);
      _created = order;
      final paid = await payOrder(order.id);
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<bool>(
          builder: (_) => OrderCompleteScreen(order: paid),
        ),
        result: true,
      );
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showAppToast(context, errorText(e, '결제하지 못했어요. 다시 시도해 주세요.'));
      }
    }
  }

  @override
  Widget build(BuildContext context) => ShopPage(
    title: '결제 확인',
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const MockPaymentNotice(),
        const SizedBox(height: 12),
        for (var i = 0; i < widget.lines.length; i++) ...[
          _line(i),
          const SizedBox(height: 10),
        ],
        shopPanel([
          _totalRow(_total),
          const Text('등록 시점 가격 기준이에요. 서버가 다시 계산해서 결제해요.', style: shopCaption),
        ]),
        const SizedBox(height: 12),
        const Text('실제 상품은 배송되지 않는 데모 주문이에요.', style: shopCaption),
      ],
    ),
    bottom: payButton('결제하기 · ${won(_total)}', _pay, busy: _busy),
  );

  Widget _line(int i) {
    final p = widget.lines[i].product;
    return shopPanel([
      Text(p.seller, style: shopCaption),
      const SizedBox(height: 4),
      Text(p.name, style: shopBold),
      const SizedBox(height: 6),
      Row(
        children: [
          Expanded(
            child: Text(
              '${won(p.price)} × ${_quantities[i]}',
              style: const TextStyle(color: shopMuted),
            ),
          ),
          // 장바구니에서 온 수량은 장바구니에서 바꾼다
          if (widget.fromCart)
            Text(won(p.price * _quantities[i]), style: shopBold)
          else
            QuantityStepper(
              quantity: _quantities[i],
              onChanged: _busy || _created != null
                  ? null
                  : (q) => setState(() => _quantities[i] = q),
            ),
        ],
      ),
    ]);
  }
}

// ---------------- 장바구니 ----------------

class CartScreen extends StatefulWidget {
  const CartScreen({super.key});

  @override
  State<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends State<CartScreen> {
  List<CartLine>? _lines;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final lines = await fetchCart();
      if (mounted) setState(() => _lines = lines);
    } catch (e) {
      if (mounted) {
        setState(() => _error = errorText(e, '장바구니를 불러오지 못했어요.'));
      }
    }
  }

  /// 수량 변경·삭제: 서버가 돌려준 장바구니로 바꾼다.
  Future<void> _change(Future<List<CartLine>> Function() request) async {
    setState(() => _busy = true);
    try {
      final lines = await request();
      if (mounted) setState(() => _lines = lines);
    } catch (e) {
      if (mounted) showAppToast(context, errorText(e, '장바구니를 바꾸지 못했어요.'));
    }
    if (mounted) setState(() => _busy = false);
  }

  /// 결제 확인 화면으로. 돌아오면 장바구니를 다시 읽는다.
  Future<void> _checkout(List<CartLine> payable) async {
    await Navigator.of(context).push(
      MaterialPageRoute<bool>(
        builder: (_) => ShopCheckoutScreen(
          lines: [
            for (final l in payable) (product: l.product, quantity: l.quantity),
          ],
          fromCart: true,
        ),
      ),
    );
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final lines = _lines;
    final payable = [
      for (final l in lines ?? <CartLine>[])
        if (l.active) l,
    ];
    final total = payable.fold(
      0,
      (sum, l) => sum + l.product.price * l.quantity,
    );
    return ShopPage(
      title: '장바구니',
      body: switch (lines) {
        null when _error != null => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, style: const TextStyle(color: shopMuted)),
              const SizedBox(height: 12),
              FilledButton(onPressed: _load, child: const Text('다시 시도')),
            ],
          ),
        ),
        null => const Center(child: CircularProgressIndicator()),
        // [보강·하우정] 빈 장바구니에서 바로 쇼핑으로 돌아갈 수 있게
        [] => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('장바구니가 비어 있어요.', style: TextStyle(color: shopMuted)),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('쇼핑하러 가기'),
              ),
            ],
          ),
        ),
        _ => ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const MockPaymentNotice(),
            const SizedBox(height: 12),
            for (final line in lines) ...[
              _line(line),
              const SizedBox(height: 10),
            ],
            shopPanel([
              _totalRow(total),
              const Text(
                '등록 시점 가격 기준이에요. 서버가 다시 계산해서 결제해요.',
                style: shopCaption,
              ),
            ]),
          ],
        ),
      },
      bottom: payable.isEmpty
          ? null
          : payButton(
              // [보강·하우정] 다음 화면도 '결제하기'라 두 번 결제하는 것처럼 읽혀서 구분한다
              '주문하기 · ${won(total)}',
              () => _checkout(payable),
              busy: _busy,
            ),
    );
  }

  Widget _line(CartLine line) => shopPanel([
    Row(
      children: [
        Expanded(
          child: Text(
            line.product.seller,
            style: shopCaption,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          tooltip: '장바구니에서 빼기',
          onPressed: _busy
              ? null
              : () => _change(() => removeCartLine(line.id)),
          icon: const Icon(Icons.close, size: 18, color: shopMuted),
        ),
      ],
    ),
    Text(line.product.name, style: shopBold),
    const SizedBox(height: 6),
    Row(
      children: [
        Expanded(
          child: line.active
              ? Text(
                  won(line.product.price * line.quantity),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                )
              : const Text(
                  '판매가 끝난 상품이에요 (결제에서 빠져요)',
                  style: TextStyle(color: Colors.redAccent, fontSize: 12),
                ),
        ),
        QuantityStepper(
          quantity: line.quantity,
          onChanged: _busy || !line.active
              ? null
              : (q) => _change(() => updateCartLine(line.id, q)),
        ),
      ],
    ),
  ]);
}

// ---------------- 결제 완료 ----------------

/// 모의 결제 완료. [쇼핑 계속하기]는 홈(쇼핑 탭)으로, [주문 내역 보기]는 홈 위에 주문 내역을 연다.
class OrderCompleteScreen extends StatelessWidget {
  const OrderCompleteScreen({
    required this.order,
    this.title = '모의 결제가 완료됐어요',
    this.extra,
    super.key,
  });
  final ShopOrder order;
  final String title;
  final Widget? extra; // 구독 안내 등

  @override
  Widget build(BuildContext context) => ShopPage(
    title: '결제 완료',
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Icon(Icons.check_circle, color: shopGreen, size: 56),
        const SizedBox(height: 8),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        const Text(
          '실제로 돈이 빠져나가지 않았고, 상품도 배송되지 않아요.',
          textAlign: TextAlign.center,
          style: shopCaption,
        ),
        if (extra != null) ...[const SizedBox(height: 12), extra!],
        const SizedBox(height: 16),
        shopPanel([
          Text(order.orderName, style: shopBold),
          const SizedBox(height: 6),
          // [보강·하우정] 상품이 하나면 주문 이름이 곧 상품 이름이라 줄에는 수량만 쓴다
          for (final item in order.items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${order.items.length == 1 ? '수량' : '${item.productName} ×'} ${item.quantity}',
                      style: const TextStyle(color: shopMuted, fontSize: 13),
                    ),
                  ),
                  Text(
                    won(item.price * item.quantity),
                    style: const TextStyle(color: shopMuted, fontSize: 13),
                  ),
                ],
              ),
            ),
          const Divider(color: AppTheme.border),
          _totalRow(order.amount),
        ]),
        const SizedBox(height: 16),
        OutlinedButton(
          onPressed: () => Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute<void>(builder: (_) => const OrderHistoryScreen()),
            _isHome,
          ),
          child: const Text('주문 내역 보기'),
        ),
      ],
    ),
    bottom: payButton('쇼핑 계속하기', () => Navigator.of(context).popUntil(_isHome)),
  );
}
