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

/// 상품 사진(assets/images/products/photos) 출처 표시. 쇼핑 탭 아래에 작게 보여 준다.
const productPhotoCredit = '상품 이미지 출처: 각 판매처 (수업 발표용)';

/// 사진 비율에 맞는 채우기 방식.
/// 정사각형에 가까우면(가로/세로 0.8~1.25) 칸을 꽉 채우고(cover),
/// 가로나 세로로 긴 사진은 잘리지 않게 전부 보여 준다(contain, 남는 곳은 흰 배경).
BoxFit photoFit(int width, int height) {
  if (width <= 0 || height <= 0) return BoxFit.contain;
  final ratio = width / height;
  return ratio >= 0.8 && ratio <= 1.25 ? BoxFit.cover : BoxFit.contain;
}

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
    this.radius,
  });

  final String name;
  final String type;
  final String? imageUrl;
  final double size;

  /// 모서리 둥글기. 없으면 크기의 21%(작은 카드 썸네일 모양).
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final url = usableImageUrl(imageUrl);
    final child = switch (url) {
      final u? when u.startsWith('assets/') => _asset(u, _fallback),
      final u? => _Photo(
        key: ValueKey(u),
        provider: NetworkImage(u),
        fallback: _fallback,
      ),
      null => _fallback(),
    };
    return Semantics(
      image: true,
      label: '$name 이미지',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius ?? size * 0.21),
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
    return _Photo(
      key: ValueKey(path),
      provider: AssetImage(path),
      fallback: onError,
    );
  }
}

/// 사진(jpg·png·webp). 불러온 뒤 크기를 보고 cover/contain을 정한다(photoFit).
/// 불러오는 동안과 실패했을 때는 fallback(이름·종류 일러스트)을 보여 준다.
class _Photo extends StatefulWidget {
  const _Photo({super.key, required this.provider, required this.fallback});

  final ImageProvider provider;
  final Widget Function() fallback;

  @override
  State<_Photo> createState() => _PhotoState();
}

class _PhotoState extends State<_Photo> {
  ImageStream? _stream;
  ImageInfo? _info;
  bool _failed = false;
  late final _listener = ImageStreamListener(
    (info, _) {
      if (!mounted) {
        info.dispose();
        return;
      }
      setState(() {
        _info?.dispose();
        _info = info;
      });
    },
    onError: (_, _) {
      if (mounted) setState(() => _failed = true);
    },
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final stream = widget.provider.resolve(
      createLocalImageConfiguration(context),
    );
    if (stream.key != _stream?.key) {
      _stream?.removeListener(_listener);
      _stream = stream..addListener(_listener);
    }
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _info?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    if (_failed || info == null) return widget.fallback();
    return ColoredBox(
      color: Colors.white,
      child: RawImage(
        image: info.image,
        scale: info.scale,
        fit: photoFit(info.image.width, info.image.height),
      ),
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
