import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/api/auth_api.dart';
import '../../../core/api/shop_api.dart';
import '../../../core/theme/app_theme.dart';
import 'product_image.dart';

// 쇼핑 탭·장바구니·결제·주문 내역 화면이 같이 쓰는 모양과 도움 함수.

const shopGreen = AppTheme.primary;
const shopMuted = AppTheme.muted;
const shopAi = Color(0xFF5146D9);
const shopBold = TextStyle(fontWeight: FontWeight.w700);
const shopCaption = TextStyle(color: AppTheme.muted, fontSize: 12);

String comma(num value) => value.round().toString().replaceAllMapped(
  RegExp(r'\B(?=(\d{3})+(?!\d))'),
  (_) => ',',
);

String won(int value) => '${comma(value)}원';

/// 상품 페이지를 연다. 열지 못하면 false (앱은 멈추지 않는다).
/// 웹에는 인앱 브라우저가 없어 브라우저 기본 동작(새 탭)으로 연다.
/// 웹은 버튼을 누른 직후에 열어야 팝업 차단을 피하므로 먼저 다른 확인을 하지 않는다.
Future<bool> openProductPage(String url, LaunchMode mode) async {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'https') return false;
  if (kIsWeb) mode = LaunchMode.platformDefault;
  try {
    if (await launchUrl(uri, mode: mode)) return true;
  } catch (_) {
    // 아래에서 다른 방식으로 한 번 더 시도하거나 false
  }
  // 인앱 브라우저를 못 쓰는 기기면 외부 브라우저로 연다
  if (!kIsWeb && mode == LaunchMode.inAppBrowserView) {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }
  return false;
}

/// 종류·AI 추천 태그 (쇼핑 탭 카드와 상세 화면).
Widget shopTag(String label, {bool ai = false}) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
  decoration: BoxDecoration(
    color: ai ? const Color(0xFFEEEDFC) : const Color(0xFFEAF1ED),
    borderRadius: BorderRadius.circular(5),
  ),
  child: Text(
    label,
    style: TextStyle(
      color: ai ? shopAi : shopMuted,
      fontSize: 11,
      fontWeight: FontWeight.w700,
    ),
  ),
);

/// 서버 오류를 화면에 보여 줄 문장으로.
String errorText(Object e, String fallback) => switch (e) {
  ApiException(status: 401) => '로그인이 만료됐어요. 다시 로그인해 주세요.',
  ApiException(:final message) => message,
  _ => fallback,
};

/// 결제·장바구니·구독 화면의 상품 줄: 작은 이미지 + 판매처·이름 (+ 오른쪽 위젯).
Widget productHeader(ShopProduct p, {Widget? trailing}) => Row(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    ProductImage(name: p.name, type: p.type, imageUrl: p.imageUrl, size: 52),
    const SizedBox(width: 12),
    Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(p.seller, style: shopCaption, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 4),
          Text(p.name, style: shopBold),
        ],
      ),
    ),
    ?trailing,
  ],
);

/// 흰 둥근 상자(예전 쇼핑 탭과 같은 모양).
Widget shopPanel(List<Widget> children) => Container(
  width: double.infinity,
  padding: const EdgeInsets.all(14),
  decoration: BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(20),
  ),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: children,
  ),
);

/// 모든 결제 화면에 붙이는 "모의 결제" 안내.
class MockPaymentNotice extends StatelessWidget {
  const MockPaymentNotice({super.key});

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF4D6),
      borderRadius: BorderRadius.circular(12),
    ),
    child: const Text(
      '모의 결제 · 실제로 돈이 빠져나가지 않아요',
      style: TextStyle(
        color: Color(0xFF7A5600),
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

/// 수량 − / + (1~99).
class QuantityStepper extends StatelessWidget {
  const QuantityStepper({
    required this.quantity,
    required this.onChanged,
    super.key,
  });
  final int quantity;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        visualDensity: VisualDensity.compact,
        tooltip: '수량 줄이기',
        onPressed: onChanged != null && quantity > 1
            ? () => onChanged!(quantity - 1)
            : null,
        icon: const Icon(Icons.remove, size: 18),
      ),
      Text('$quantity', style: shopBold),
      IconButton(
        visualDensity: VisualDensity.compact,
        tooltip: '수량 늘리기',
        onPressed: onChanged != null && quantity < 99
            ? () => onChanged!(quantity + 1)
            : null,
        icon: const Icon(Icons.add, size: 18),
      ),
    ],
  );
}

/// 쇼핑 하위 화면(장바구니·결제·주문 내역)의 공통 뼈대. 하단 탭바 없이 전체 화면으로 열린다.
class ShopPage extends StatelessWidget {
  const ShopPage({
    required this.title,
    required this.body,
    this.bottom,
    super.key,
  });
  final String title;
  final Widget body;
  final Widget? bottom;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppTheme.background,
    appBar: AppBar(
      title: Text(title),
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.white,
    ),
    body: SafeArea(
      top: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 402),
          child: body,
        ),
      ),
    ),
    bottomNavigationBar: bottom == null
        ? null
        : SafeArea(
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 402),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: bottom,
                ),
              ),
            ),
          ),
  );
}
