import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/api/shop_api.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_overlays.dart';
import 'checkout_screens.dart';
import 'product_image.dart';
import 'shop_ui.dart';
import 'subscribe_screen.dart';

/// 상품 상세 화면. 쇼핑 탭 카드를 누르면 하단 탭바 없이 전체 화면으로 열린다.
/// 상품 정보는 목록에서 받은 값을, AI 추천 이유는 쇼핑 탭이 받은 추천을 그대로 쓴다(서버를 다시 부르지 않음).
class ProductDetailScreen extends StatefulWidget {
  const ProductDetailScreen({required this.product, this.reason, super.key});

  final ShopProduct product;

  /// AI 추천 이유. 추천된 상품이 아니면 null.
  final String? reason;

  @override
  State<ProductDetailScreen> createState() => _ProductDetailScreenState();
}

class _ProductDetailScreenState extends State<ProductDetailScreen> {
  bool _adding = false;

  ShopProduct get _p => widget.product;

  Future<void> _addToCart() async {
    setState(() => _adding = true);
    try {
      await addToCart(_p.id);
      if (mounted) showAddedToCart(context); // 아래 고정 버튼 위에 뜬다
    } catch (e) {
      if (mounted) showAppToast(context, errorText(e, '장바구니에 담지 못했어요.'));
    }
    if (mounted) setState(() => _adding = false);
  }

  void _push(Widget screen) =>
      Navigator.of(context)
          .push(MaterialPageRoute<bool>(builder: (_) => screen));

  Future<void> _openSeller() async {
    final opened = await openProductPage(
      _p.productUrl,
      LaunchMode.inAppBrowserView,
    );
    if (!opened && mounted) {
      showAppToast(context, '페이지를 열 수 없어요. 인터넷 연결을 확인해 주세요.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final reason = widget.reason;
    return ShopPage(
      title: '상품 정보',
      actions: const [
        Padding(padding: EdgeInsets.only(right: 12), child: CartIconButton()),
      ],
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        children: [
          LayoutBuilder(
            builder: (_, box) => ProductImage(
              name: _p.name,
              type: _p.type,
              imageUrl: _p.imageUrl,
              size: box.maxWidth,
              radius: 24,
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 5,
            runSpacing: 4,
            children: [
              shopTag(_p.type),
              if (reason != null) shopTag('AI 추천', ai: true),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            _p.name,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text('판매처 ${_p.seller}', style: shopCaption),
          const SizedBox(height: 12),
          const Text('등록 시점 가격', style: shopCaption),
          Text(
            won(_p.price),
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 14),
          _nutrition(),
          if (reason != null) ...[const SizedBox(height: 12), _reason(reason)],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _push(SubscribeScreen(product: _p)),
                  icon: const Icon(Icons.autorenew, size: 16),
                  label: const Text('정기 배송'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _openSeller,
                  icon: const Icon(Icons.storefront_outlined, size: 16),
                  label: const Text('판매처에서 보기'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const MockPaymentNotice(),
          const SizedBox(height: 8),
          const Text(
            '가격과 재고는 판매처 기준이에요. 정기 배송은 데모예요(첫 회만 모의 결제).',
            style: shopCaption,
          ),
          const SizedBox(height: 4),
          const Text(
            productPhotoCredit,
            style: TextStyle(color: AppTheme.muted, fontSize: 11),
          ),
        ],
      ),
      bottom: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: _adding ? null : _addToCart,
              child: const Text('장바구니 담기', style: shopBold),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: payButton(
              '바로 구매',
              () => _push(
                ShopCheckoutScreen(lines: [(product: _p, quantity: 1)]),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 칼로리·탄단지 4칸. 값이 없으면 '–', 하나도 없으면 안내 문구.
  /// 기준량이 있으면 제목을 "100g당 영양 정보"처럼 쓴다.
  Widget _nutrition() {
    final items = [
      ('칼로리', _p.calories, 'kcal'),
      ('탄수화물', _p.carbs, 'g'),
      ('단백질', _p.protein, 'g'),
      ('지방', _p.fat, 'g'),
    ];
    final none = items.every((e) => e.$2 == null);
    final basis = _p.nutritionBasis;
    return shopPanel([
      Text(
        basis == null || basis.isEmpty ? '영양 정보' : '$basis 영양 정보',
        style: shopBold,
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          for (final (label, value, unit) in items)
            Expanded(
              child: Column(
                children: [
                  Text(label, style: shopCaption),
                  const SizedBox(height: 2),
                  Text(
                    value == null ? '–' : '${comma(value)}$unit',
                    style: shopBold,
                  ),
                ],
              ),
            ),
        ],
      ),
      const SizedBox(height: 10),
      Text(
        none
            ? '영양 정보가 등록되지 않았어요. 판매처에서 확인해 주세요.'
            // 영양기준에 '추정'이 있으면 실제 상품 값이 아니라 비슷한 음식의 일반값이다
            : basis != null && basis.contains('추정')
            ? '비슷한 음식의 일반적인 값으로 추정했어요. 정확한 값은 판매처에서 확인해 주세요.'
            : '영양 정보는 참고용이에요. 정확한 값은 판매처에서 확인해 주세요.',
        style: shopCaption,
      ),
    ]);
  }

  Widget _reason(String reason) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xFFEEEDFC),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '✦ AI 추천 이유',
          style: TextStyle(color: shopAi, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(reason, style: const TextStyle(color: shopAi, fontSize: 13)),
      ],
    ),
  );
}
