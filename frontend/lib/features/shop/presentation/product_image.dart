import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../core/theme/app_theme.dart';

// 상품 이미지. 쇼핑몰 사진을 외부 주소로 끌어오지 않고, 앱에 넣은 일러스트를 쓴다.
// 고르는 순서:
//   1. 상품의 imageUrl (assets/… 는 앱 파일, https://… 는 네트워크) — 실패하면 2로
//   2. 상품 이름 키워드로 고른 일러스트
//   3. 종류(식재료·밀키트·간식)별 일러스트
//   4. 앱 색상에 맞춘 아이콘 카드

const productImageDir = 'assets/images/products';

/// 이름 키워드 → 일러스트. 앞에 있는 규칙이 먼저다
/// (예: '닭가슴살 샐러드'는 샐러드, '닭가슴살 도시락'은 도시락).
/// 키워드는 data/products.csv의 실제 상품 이름을 보고 정했다.
const productKeywordImages = <(List<String>, String)>[
  (['도시락'], 'lunchbox'),
  (['샐러드'], 'salad'),
  (['음료', '주스', '쉐이크', '셰이크', '드링크', '라떼'], 'drink'),
  (['닭가슴살'], 'chicken'),
  (['요거트', '요구르트', '그릭'], 'yogurt'),
  (['스테이크'], 'steak'),
  (['볶음'], 'stirfry'),
  (['전골', '어묵탕', '찌개', '짜글이', '국밥'], 'stew'),
];

/// 종류 → 일러스트
const productTypeImages = {
  '식재료': 'type_ingredient',
  '밀키트': 'type_mealkit',
  '간식': 'type_snack',
};

/// 2·3단계: 이름 키워드, 없으면 종류로 고른 앱 일러스트 경로. 둘 다 없으면 null(아이콘 카드).
String? productFallbackAsset(String name, String type) {
  final compact = name.replaceAll(' ', '');
  for (final (words, file) in productKeywordImages) {
    if (words.any(compact.contains)) return '$productImageDir/$file.svg';
  }
  final file = productTypeImages[type];
  return file == null ? null : '$productImageDir/$file.svg';
}

/// 1단계: 서버 imageUrl 중 쓸 수 있는 값만 (서버 seed와 같은 규칙).
String? usableImageUrl(String? url) {
  final v = url?.trim() ?? '';
  if (v.startsWith('assets/') && !v.split('/').contains('..')) return v;
  if (Uri.tryParse(v) case Uri(scheme: 'https', host: final h)
      when h.isNotEmpty) {
    return v;
  }
  return null;
}

/// 둥근 정사각형 상품 이미지.
class ProductImage extends StatelessWidget {
  const ProductImage({
    super.key,
    required this.name,
    required this.type,
    this.imageUrl,
    this.size = 72,
  });

  final String name;
  final String type;
  final String? imageUrl;
  final double size;

  @override
  Widget build(BuildContext context) {
    final url = usableImageUrl(imageUrl);
    final child = switch (url) {
      final u? when u.startsWith('assets/') => _asset(u, _fallback),
      final u? => Image.network(
        u,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _fallback(),
        // 첫 프레임이 나오기 전(불러오는 중)에는 일러스트를 보여 준다
        frameBuilder: (_, image, frame, sync) =>
            frame == null && !sync ? _fallback() : image,
      ),
      null => _fallback(),
    };
    return Semantics(
      image: true,
      label: '$name 이미지',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.21),
        child: SizedBox.square(dimension: size, child: child),
      ),
    );
  }

  /// 2~4단계
  Widget _fallback() => switch (productFallbackAsset(name, type)) {
    final path? => _asset(path, () => ProductIconCard(type: type, size: size)),
    null => ProductIconCard(type: type, size: size),
  };

  Widget _asset(String path, Widget Function() onError) {
    if (path.endsWith('.svg')) {
      return SvgPicture.asset(
        path,
        key: ValueKey(path),
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => onError(),
      );
    }
    return Image.asset(
      path,
      key: ValueKey(path),
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => onError(),
    );
  }
}

/// 4단계: 앱 색상에 맞춘 아이콘 카드 (예전 쇼핑 탭 썸네일과 같은 모양).
class ProductIconCard extends StatelessWidget {
  const ProductIconCard({super.key, required this.type, this.size = 72});

  final String type;
  final double size;

  @override
  Widget build(BuildContext context) {
    final (color, icon) = switch (type) {
      '식재료' => (const Color(0xFFE2F1F3), Icons.egg_alt_outlined),
      '밀키트' => (const Color(0xFFF3EDDD), Icons.soup_kitchen_outlined),
      '간식' => (const Color(0xFFEAF1ED), Icons.cookie_outlined),
      _ => (const Color(0xFFE2F1F3), Icons.shopping_bag_outlined),
    };
    return Container(
      width: size,
      height: size,
      color: color,
      alignment: Alignment.center,
      child: Icon(icon, size: size * 0.44, color: AppTheme.primary),
    );
  }
}
