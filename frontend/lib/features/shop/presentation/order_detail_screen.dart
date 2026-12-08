import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/api/record_api.dart' show refreshPoints;
import '../../../core/api/shop_api.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_overlays.dart';
import 'product_image.dart';
import 'shop_ui.dart';

// 주문 상세 (주문 · 구독 내역에서 주문을 누르면 연다).
// 상품(사진), 금액·사용 포인트, 주문 일시, 모의 배송 단계, [주문 취소](배송 중 전까지).

String _two(int v) => v.toString().padLeft(2, '0');
String _dateTime(DateTime t) =>
    '${t.year}.${_two(t.month)}.${_two(t.day)} ${_two(t.hour)}:${_two(t.minute)}';
String _clock(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

class OrderDetailScreen extends StatefulWidget {
  const OrderDetailScreen({required this.orderId, this.now, super.key});
  final int orderId;

  /// 지금 시각(테스트에서 시간을 옮겨 보려고 받는다). 없으면 DateTime.now.
  final DateTime Function()? now;

  @override
  State<OrderDetailScreen> createState() => _OrderDetailScreenState();
}

class _OrderDetailScreenState extends State<OrderDetailScreen> {
  ShopOrder? _order;
  String? _error;
  bool _canceling = false;
  Timer? _nextStage; // 다음 배송 단계 시각에 화면을 다시 그린다

  DateTime _now() => (widget.now ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _nextStage?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final order = await fetchOrder(widget.orderId);
      if (!mounted) return;
      setState(() {
        _order = order;
        _error = null;
      });
      _scheduleNextStage();
    } catch (e) {
      if (mounted) {
        setState(() => _error = errorText(e, '주문을 불러오지 못했어요.'));
      }
    }
  }

  void _scheduleNextStage() {
    _nextStage?.cancel();
    final order = _order;
    if (order == null || order.status == 'CANCELED') return;
    final now = _now();
    final next = [
      order.shippingAt,
      order.deliveredAt,
    ].whereType<DateTime>().where((at) => at.isAfter(now)).firstOrNull;
    if (next == null) return;
    _nextStage = Timer(next.difference(now), () {
      if (!mounted) return;
      setState(() {});
      _scheduleNextStage();
    });
  }

  Future<void> _cancel(ShopOrder order) async {
    final ok = await showConfirmPopup(
      context,
      title: '주문을 취소할까요?',
      message: order.pointsUsed > 0
          ? '${order.orderName}\n사용한 ${comma(order.pointsUsed)}P는 돌려드려요.'
          : order.orderName,
      confirmLabel: '취소하기',
      cancelLabel: '닫기',
    );
    if (!ok || !mounted) return;
    setState(() => _canceling = true);
    try {
      final canceled = await cancelOrder(order.id);
      refreshPoints().ignore(); // 홈 칩·포인트 내역의 잔액도 맞춘다
      if (!mounted) return;
      setState(() => _order = canceled);
      _scheduleNextStage();
      showAppToast(context, '주문을 취소했어요');
    } catch (e) {
      if (!mounted) return;
      showAppToast(context, errorText(e, '주문을 취소하지 못했어요.'));
      await _load(); // 그사이 배송이 시작됐을 수 있다
    }
    if (mounted) setState(() => _canceling = false);
  }

  @override
  Widget build(BuildContext context) {
    final order = _order;
    if (order == null) {
      return ShopPage(
        title: '주문 상세',
        body: Center(
          child: _error == null
              ? const CircularProgressIndicator()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, style: const TextStyle(color: shopMuted)),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: _load, child: const Text('다시 시도')),
                  ],
                ),
        ),
      );
    }
    final stage = deliveryStage(order, _now());
    final cancelable =
        stage == DeliveryStage.ordered && !order.fromSubscription;
    return ShopPage(
      title: '주문 상세',
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          shopPanel([
            Text(order.orderName, style: shopBold),
            const SizedBox(height: 4),
            Text(
              '주문 일시 ${_dateTime(order.paidAt ?? order.createdAt)}',
              style: const TextStyle(color: shopMuted, fontSize: 13),
            ),
          ]),
          const SizedBox(height: 12),
          if (stage == DeliveryStage.canceled)
            _canceledPanel(order)
          else
            _stagePanel(order, stage),
          const SizedBox(height: 12),
          shopPanel([
            const Text('주문 상품', style: shopBold),
            const SizedBox(height: 8),
            for (final item in order.items) _itemRow(item),
          ]),
          const SizedBox(height: 12),
          shopPanel([
            _amountRow('상품 금액', won(order.amount)),
            _amountRow('포인트 사용', '-${comma(order.pointsUsed)}P'),
            const Divider(color: AppTheme.border),
            Row(
              children: [
                const Expanded(child: Text('결제 금액', style: shopBold)),
                Text(
                  won(order.payAmount),
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ]),
          if (order.fromSubscription && stage != DeliveryStage.canceled) ...[
            const SizedBox(height: 12),
            const Text('구독 주문은 구독 해지로 관리해요', style: shopCaption),
          ],
          const SizedBox(height: 12),
          const Text(
            '모의 결제·모의 배송이에요. 실제로 돈이 빠져나가지 않고 상품도 배송되지 않아요.',
            style: shopCaption,
          ),
        ],
      ),
      bottom: cancelable
          ? OutlinedButton(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                foregroundColor: AppTheme.danger,
                side: const BorderSide(color: AppTheme.danger),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: _canceling ? null : () => _cancel(order),
              child: const Text('주문 취소', style: shopBold),
            )
          : null,
    );
  }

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

  Widget _itemRow(OrderLine item) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        ProductImage(
          name: item.productName,
          type: item.type,
          imageUrl: item.imageUrl,
          size: 56,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(item.productName, style: shopBold),
              Text(
                '${won(item.price)} × ${item.quantity}',
                style: const TextStyle(color: shopMuted, fontSize: 13),
              ),
            ],
          ),
        ),
        Text(won(item.price * item.quantity), style: shopBold),
      ],
    ),
  );

  /// 주문 완료 → 배송 중 → 배송 완료. 지난 단계와 지금 단계는 초록, 남은 단계는 회색.
  Widget _stagePanel(ShopOrder order, DeliveryStage stage) {
    final steps = [
      (DeliveryStage.ordered, order.paidAt),
      (DeliveryStage.shipping, order.shippingAt),
      (DeliveryStage.delivered, order.deliveredAt),
    ];
    final current = steps.indexWhere((s) => s.$1 == stage);
    return shopPanel([
      Row(
        children: [
          const Expanded(child: Text('배송 단계', style: shopBold)),
          Text(
            stage.label,
            key: const ValueKey('order-stage'),
            style: const TextStyle(
              color: shopGreen,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
      const SizedBox(height: 14),
      Row(
        children: [
          for (var i = 0; i < steps.length; i++) ...[
            if (i > 0)
              Expanded(
                child: Container(
                  height: 2,
                  color: i <= current ? shopGreen : AppTheme.border,
                ),
              ),
            _dot(done: i <= current, now: i == current),
          ],
        ],
      ),
      const SizedBox(height: 6),
      Row(
        children: [
          for (var i = 0; i < steps.length; i++)
            Expanded(
              child: Column(
                crossAxisAlignment: switch (i) {
                  0 => CrossAxisAlignment.start,
                  2 => CrossAxisAlignment.end,
                  _ => CrossAxisAlignment.center,
                },
                children: [
                  Text(
                    steps[i].$1.label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: i == current
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: i <= current ? AppTheme.primary : shopMuted,
                    ),
                  ),
                  if (steps[i].$2 case final at?)
                    Text(
                      i <= current ? _clock(at) : '${_clock(at)} 예정',
                      style: shopCaption,
                    ),
                ],
              ),
            ),
        ],
      ),
      if (stage == DeliveryStage.ordered && !order.fromSubscription) ...[
        const SizedBox(height: 10),
        const Text('배송이 시작되기 전까지 주문을 취소할 수 있어요.', style: shopCaption),
      ],
    ]);
  }

  Widget _dot({required bool done, required bool now}) => Container(
    width: now ? 16 : 12,
    height: now ? 16 : 12,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: done ? shopGreen : Colors.white,
      border: Border.all(color: done ? shopGreen : AppTheme.border, width: 2),
    ),
  );

  Widget _canceledPanel(ShopOrder order) => shopPanel([
    Row(
      children: [
        const Expanded(child: Text('배송 단계', style: shopBold)),
        Text(
          '주문 취소',
          key: const ValueKey('order-stage'),
          style: const TextStyle(
            color: AppTheme.danger,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
    const SizedBox(height: 6),
    if (order.canceledAt case final at?)
      Text(
        '${_dateTime(at)} 취소',
        style: const TextStyle(color: shopMuted, fontSize: 13),
      ),
    if (order.pointsUsed > 0)
      Text(
        '사용한 ${comma(order.pointsUsed)}P 환급됨',
        style: const TextStyle(color: shopMuted, fontSize: 13),
      ),
  ]);
}
