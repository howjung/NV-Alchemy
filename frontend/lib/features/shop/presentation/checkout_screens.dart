import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/api/record_api.dart' show pointsNotifier, refreshPoints;
import '../../../core/api/shop_api.dart';
import '../../../core/navigation/app_routes.dart';
import '../../../core/state/shop_cart.dart';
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

/// 상품 금액·포인트 사용 같은 금액 한 줄.
Widget _amountRow(String label, String value) => Padding(
  padding: const EdgeInsets.only(bottom: 4),
  child: Row(
    children: [
      Expanded(
        child: Text(label, style: const TextStyle(color: shopMuted)),
      ),
      Text(value, style: const TextStyle(color: shopMuted)),
    ],
  ),
);

/// 포인트를 썼으면 상품 금액과 포인트 사용 줄을 결제 금액 위에 보여 준다.
List<Widget> _amountRows({
  required int amount,
  required int pointsUsed,
  required int payAmount,
}) => [
  if (pointsUsed > 0) ...[
    _amountRow('상품 금액', won(amount)),
    _amountRow('포인트 사용', '-${comma(pointsUsed)}P'),
  ],
  _totalRow(payAmount),
];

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

/// 결제 확인: 상품·수량·금액, 포인트 사용(1P = 1원)과 모의 결제 안내, [결제하기].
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

  // 포인트: 보유 포인트는 열 때 서버에서 다시 받는다. 못 받으면 포인트 없이 결제한다.
  final _pointsField = TextEditingController();
  int? _balance; // null: 불러오는 중이거나 실패
  bool _pointsFailed = false;
  int _usePoints = 0;

  int get _total => [
    for (var i = 0; i < widget.lines.length; i++)
      widget.lines[i].product.price * _quantities[i],
  ].fold(0, (a, b) => a + b);

  /// 쓸 수 있는 최대 포인트: 보유 포인트와 결제할 상품 금액 중 작은 값.
  int get _maxPoints => math.min(_balance ?? 0, _total);

  int get _payAmount => _total - _usePoints;

  @override
  void initState() {
    super.initState();
    _loadPoints();
  }

  @override
  void dispose() {
    _pointsField.dispose();
    super.dispose();
  }

  Future<void> _loadPoints() async {
    try {
      await refreshPoints();
      if (mounted) setState(() => _balance = pointsNotifier.value?.balance);
    } catch (_) {
      if (mounted) setState(() => _pointsFailed = true);
    }
  }

  /// 쓸 포인트를 0~최대로 맞추고, 입력칸 글자도 맞춘 값으로 바꾼다.
  void _setPoints(int value) {
    _usePoints = value.clamp(0, _maxPoints);
    final text = _usePoints == 0 && _pointsField.text.isEmpty
        ? ''
        : '$_usePoints';
    if (_pointsField.text != text) {
      _pointsField.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
  }

  void _onPointsTyped(String text) => setState(
    // 숫자가 너무 길어 int로 못 읽으면 최대로 맞춘다
    () => _setPoints(text.isEmpty ? 0 : int.tryParse(text) ?? _maxPoints),
  );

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
      final paid = await payOrder(order.id, usePoints: _usePoints);
      refreshPoints().ignore(); // 홈 칩·포인트 내역의 잔액도 맞춘다
      if (widget.fromCart) {
        // 서버는 장바구니 결제가 끝나면 결제한 상품을 장바구니에서 지운다. 배지도 같이 맞춘다.
        final paidIds = {for (final l in widget.lines) l.product.id};
        shopCart.set([
          for (final l in shopCart.lines)
            if (!paidIds.contains(l.product.id)) l,
        ]);
      }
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
        _pointsPanel(),
        const SizedBox(height: 12),
        shopPanel([
          ..._amountRows(
            amount: _total,
            pointsUsed: _usePoints,
            payAmount: _payAmount,
          ),
          const Text('등록 시점 가격 기준이에요. 서버가 다시 계산해서 결제해요.', style: shopCaption),
        ]),
        const SizedBox(height: 12),
        const Text('실제 상품은 배송되지 않는 데모 주문이에요.', style: shopCaption),
      ],
    ),
    bottom: payButton('결제하기 · ${won(_payAmount)}', _pay, busy: _busy),
  );

  Widget _pointsPanel() {
    final ready = _balance != null && !_busy;
    return shopPanel([
      Row(
        children: [
          const Expanded(child: Text('포인트', style: shopBold)),
          Text(
            _pointsFailed
                ? '포인트를 불러오지 못했어요'
                : _balance == null
                ? '불러오는 중…'
                : '보유 ${comma(_balance!)}P',
            style: shopCaption,
          ),
        ],
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          Expanded(
            child: TextField(
              key: const ValueKey('checkout-points'),
              controller: _pointsField,
              enabled: ready,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: _onPointsTyped,
              decoration: const InputDecoration(
                hintText: '0',
                suffixText: 'P',
                isDense: true,
              ),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: ready && _maxPoints > 0
                ? () => setState(() => _setPoints(_maxPoints))
                : null,
            child: const Text('전액 사용'),
          ),
        ],
      ),
      const SizedBox(height: 6),
      const Text('1P = 1원. 보유 포인트와 결제 금액까지 쓸 수 있어요.', style: shopCaption),
    ]);
  }

  Widget _line(int i) {
    final p = widget.lines[i].product;
    return shopPanel([
      productHeader(p),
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
                  : (q) => setState(() {
                      _quantities[i] = q;
                      _setPoints(_usePoints); // 합계가 줄면 쓸 포인트도 줄인다
                    }),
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
        [] => const Center(
          child: Text('장바구니가 비어 있어요.', style: TextStyle(color: shopMuted)),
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
              '결제하기 · ${won(total)}',
              () => _checkout(payable),
              busy: _busy,
            ),
    );
  }

  Widget _line(CartLine line) => shopPanel([
    productHeader(
      line.product,
      trailing: IconButton(
        visualDensity: VisualDensity.compact,
        tooltip: '장바구니에서 빼기',
        onPressed: _busy ? null : () => _change(() => removeCartLine(line.id)),
        icon: const Icon(Icons.close, size: 18, color: shopMuted),
      ),
    ),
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
          for (final item in order.items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${item.productName} × ${item.quantity}',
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
          ..._amountRows(
            amount: order.amount,
            pointsUsed: order.pointsUsed,
            payAmount: order.payAmount,
          ),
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
