import 'package:flutter/material.dart';

import '../../../core/api/shop_api.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_overlays.dart';
import 'checkout_screens.dart';
import 'shop_ui.dart';

const demoSubscriptionNotice = '데모 구독: 첫 회만 모의 결제되고, 이후 자동 결제는 일어나지 않아요';

/// "데모 구독" 안내 상자. 다음 결제일은 만들어 보여 주지 않는다.
class DemoSubscriptionNotice extends StatelessWidget {
  const DemoSubscriptionNotice({super.key});

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    decoration: BoxDecoration(
      color: const Color(0xFFEEEDFC),
      borderRadius: BorderRadius.circular(12),
    ),
    child: const Text(
      demoSubscriptionNotice,
      style: TextStyle(
        color: shopAi,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

/// 카드의 [정기 구독]: 주기·수량을 고르고 첫 회를 모의 결제한다.
class SubscribeScreen extends StatefulWidget {
  const SubscribeScreen({required this.product, super.key});
  final ShopProduct product;

  @override
  State<SubscribeScreen> createState() => _SubscribeScreenState();
}

class _SubscribeScreenState extends State<SubscribeScreen> {
  String _cycle = subscriptionCycles[1];
  int _quantity = 1;
  bool _busy = false;

  Future<void> _start() async {
    setState(() => _busy = true);
    try {
      final result = await subscribe(
        widget.product.id,
        quantity: _quantity,
        cycle: _cycle,
      );
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<bool>(
          builder: (_) => OrderCompleteScreen(
            order: result.order,
            title: '데모 구독을 시작했어요',
            extra: Column(
              children: [
                shopPanel([
                  Text(
                    '${result.subscription.cycle}마다 · ${result.subscription.quantity}개',
                    style: shopBold,
                  ),
                  const Text('첫 회 모의 결제가 끝났어요.', style: shopCaption),
                ]),
                const SizedBox(height: 8),
                const DemoSubscriptionNotice(),
              ],
            ),
          ),
        ),
        result: true,
      );
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showAppToast(context, errorText(e, '구독을 시작하지 못했어요. 다시 시도해 주세요.'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final total = p.price * _quantity;
    return ShopPage(
      title: '정기 구독',
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          // [보강·하우정] 데모 구독 안내가 모의 결제도 알려 주므로 배너는 하나만
          const DemoSubscriptionNotice(),
          const SizedBox(height: 12),
          shopPanel([
            Text(p.seller, style: shopCaption),
            const SizedBox(height: 4),
            Text(p.name, style: shopBold),
            const SizedBox(height: 4),
            Text(
              '등록 시점 가격 ${won(p.price)}',
              style: const TextStyle(color: shopMuted),
            ),
          ]),
          const SizedBox(height: 12),
          shopPanel([
            const Text('배송 주기', style: shopBold),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity, // [보강·하우정] 주기 버튼을 전체 폭으로
              child: SegmentedButton<String>(
                segments: [
                  for (final c in subscriptionCycles)
                    ButtonSegment(value: c, label: Text('$c마다')),
                ],
                selected: {_cycle},
                onSelectionChanged: _busy
                    ? null
                    : (value) => setState(() => _cycle = value.first),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Expanded(child: Text('수량', style: shopBold)),
                QuantityStepper(
                  quantity: _quantity,
                  onChanged: _busy
                      ? null
                      : (q) => setState(() => _quantity = q),
                ),
              ],
            ),
            const Divider(color: AppTheme.border),
            Row(
              children: [
                const Expanded(child: Text('첫 회 결제 금액', style: shopBold)),
                Text(
                  won(total),
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ]),
          const SizedBox(height: 12),
          const Text(
            '결제할 때 최신 가격으로 다시 확인해요. 구독은 주문 · 구독 내역에서 언제든 해지할 수 있어요.',
            style: shopCaption,
          ),
        ],
      ),
      bottom: payButton('첫 회 결제하기 · ${won(total)}', _start, busy: _busy),
    );
  }
}
