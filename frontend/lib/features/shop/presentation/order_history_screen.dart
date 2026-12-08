import 'package:flutter/material.dart';

import '../../../core/api/shop_api.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_overlays.dart';
import 'order_detail_screen.dart';
import 'shop_ui.dart';
import 'subscribe_screen.dart' show DemoSubscriptionNotice;

String _date(DateTime t) =>
    '${t.year}.${t.month.toString().padLeft(2, '0')}.${t.day.toString().padLeft(2, '0')} '
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

Widget _chip(String text, {bool muted = false}) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
  decoration: BoxDecoration(
    color: muted ? const Color(0xFFEDF3EF) : const Color(0xFFFFF4D6),
    borderRadius: BorderRadius.circular(5),
  ),
  child: Text(
    text,
    style: TextStyle(
      color: muted ? shopMuted : const Color(0xFF7A5600),
      fontSize: 11,
      fontWeight: FontWeight.w700,
    ),
  ),
);

/// 주문 · 구독 내역: 데모 구독(해지 가능)과 모의 결제 주문.
/// 프로필 "주문 · 구독 내역", 탈퇴 화면 "정기 구독 해지", 결제 완료 화면에서 연다.
class OrderHistoryScreen extends StatefulWidget {
  const OrderHistoryScreen({super.key});

  @override
  State<OrderHistoryScreen> createState() => _OrderHistoryScreenState();
}

class _OrderHistoryScreenState extends State<OrderHistoryScreen> {
  List<ShopOrder>? _orders;
  List<ShopSubscription>? _subscriptions;
  String? _error;
  int? _canceling;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final (orders, subscriptions) = await (
        fetchOrders(),
        fetchSubscriptions(),
      ).wait;
      if (mounted) {
        setState(() {
          _orders = orders;
          _subscriptions = subscriptions;
          _error = null;
        });
      }
    } catch (e) {
      final error = switch (e) {
        ParallelWaitError(:final errors) => errors.$1 ?? errors.$2,
        _ => e,
      };
      if (mounted) {
        setState(
          () => _error = errorText(error ?? e, '주문 · 구독 내역을 불러오지 못했어요.'),
        );
      }
    }
  }

  Future<void> _cancel(ShopSubscription s) async {
    final ok = await showConfirmPopup(
      context,
      title: '구독을 해지할까요?',
      message: '${s.productName} · ${s.cycle}마다 ${s.quantity}개',
      confirmLabel: '해지하기',
    );
    if (!ok || !mounted) return;
    setState(() => _canceling = s.id);
    try {
      final canceled = await cancelSubscription(s.id);
      if (!mounted) return;
      setState(() {
        _subscriptions = [
          for (final x in _subscriptions!)
            if (x.id == s.id) canceled else x,
        ];
      });
      showAppToast(context, '구독을 해지했어요');
    } catch (e) {
      if (mounted) showAppToast(context, errorText(e, '구독을 해지하지 못했어요.'));
    }
    if (mounted) setState(() => _canceling = null);
  }

  @override
  Widget build(BuildContext context) {
    final orders = _orders;
    final subscriptions = _subscriptions;
    return ShopPage(
      title: '주문 · 구독 내역',
      body: orders == null || subscriptions == null
          ? Center(
              child: _error == null
                  ? const CircularProgressIndicator()
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, style: const TextStyle(color: shopMuted)),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: _load,
                          child: const Text('다시 시도'),
                        ),
                      ],
                    ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(20),
                children: [
                  const Text('정기 구독', style: shopBold),
                  const SizedBox(height: 8),
                  const DemoSubscriptionNotice(),
                  const SizedBox(height: 8),
                  if (subscriptions.isEmpty)
                    shopPanel([
                      const Center(
                        child: Text(
                          '진행 중인 정기 구독이 없어요.',
                          style: TextStyle(color: shopMuted),
                        ),
                      ),
                    ]),
                  for (final s in subscriptions) ...[
                    _subscriptionCard(s),
                    const SizedBox(height: 10),
                  ],
                  const SizedBox(height: 16),
                  const Text('주문 내역', style: shopBold),
                  const SizedBox(height: 8),
                  if (orders.isEmpty)
                    shopPanel([
                      const Center(
                        child: Text(
                          '아직 주문이 없어요.',
                          style: TextStyle(color: shopMuted),
                        ),
                      ),
                    ]),
                  for (final order in orders) ...[
                    _orderCard(order),
                    const SizedBox(height: 10),
                  ],
                  const SizedBox(height: 4),
                  const Text(
                    '앱 결제는 모두 모의 결제예요. 실제로 돈이 빠져나가지 않고 상품도 배송되지 않아요.',
                    style: shopCaption,
                  ),
                ],
              ),
            ),
    );
  }

  Widget _subscriptionCard(ShopSubscription s) {
    final active = s.status == 'ACTIVE';
    return shopPanel([
      Row(
        children: [
          Expanded(
            child: Text(
              '${_date(s.createdAt)} 시작'
              '${s.canceledAt == null ? '' : ' · ${_date(s.canceledAt!)} 해지'}',
              style: shopCaption,
            ),
          ),
          _chip(active ? '구독 중 · 데모' : '해지됨', muted: !active),
        ],
      ),
      const SizedBox(height: 6),
      Text(s.productName, style: shopBold),
      Text(
        '${s.cycle}마다 · ${s.quantity}개 · 1회 ${won(s.price * s.quantity)}',
        style: const TextStyle(color: shopMuted, fontSize: 13),
      ),
      if (active) ...[
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerRight,
          child: OutlinedButton(
            onPressed: _canceling == s.id ? null : () => _cancel(s),
            child: const Text('구독 해지'),
          ),
        ),
      ],
    ]);
  }

  /// 주문 상세를 연다. 돌아오면(취소했을 수 있음) 목록을 다시 읽는다.
  Future<void> _openDetail(ShopOrder order) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => OrderDetailScreen(orderId: order.id),
      ),
    );
    if (mounted) await _load();
  }

  Widget _orderCard(ShopOrder order) {
    final stage = deliveryStage(order, DateTime.now());
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _openDetail(order),
        child: _orderPanel(order, stage),
      ),
    );
  }

  Widget _orderPanel(ShopOrder order, DeliveryStage stage) => shopPanel([
    Row(
      children: [
        Expanded(
          child: Text(
            _date(order.paidAt ?? order.createdAt),
            style: shopCaption,
          ),
        ),
        _chip(
          stage.label,
          muted:
              stage == DeliveryStage.canceled ||
              stage == DeliveryStage.delivered,
        ),
      ],
    ),
    const SizedBox(height: 6),
    Row(
      children: [
        Expanded(child: Text(order.orderName, style: shopBold)),
        const Icon(Icons.chevron_right, color: shopMuted, size: 20),
      ],
    ),
    const SizedBox(height: 4),
    for (final item in order.items)
      Text(
        '${item.productName} × ${item.quantity} · ${won(item.price * item.quantity)}',
        style: const TextStyle(color: shopMuted, fontSize: 13),
      ),
    const Divider(color: AppTheme.border),
    Row(
      children: [
        const Expanded(
          child: Text('결제 금액', style: TextStyle(color: shopMuted)),
        ),
        Text(won(order.payAmount), style: shopBold),
      ],
    ),
    if (order.pointsUsed > 0)
      Align(
        alignment: Alignment.centerRight,
        child: Text('포인트 ${comma(order.pointsUsed)}P 사용', style: shopCaption),
      ),
  ]);
}
