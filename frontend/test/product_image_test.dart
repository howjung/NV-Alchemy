import 'dart:io';

import 'package:capstone/features/shop/presentation/product_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

String _file(String name) => '$productImageDir/$name.svg';

void main() {
  group('이름·종류로 고르는 일러스트', () {
    // backend/data/products.csv의 상품 16개
    const csv = [
      ('[맛있닭] 저염 닭가슴살 100g x 50팩(5kg)', '식재료', 'chicken'),
      ('[랭킹닭컴] 랭커 스팀 닭가슴살 블랙페퍼 100g x 50개', '식재료', 'chicken'),
      ('[프레시지] 차돌박이 숙주볶음 2인분 냉장 밀키트', '밀키트', 'stirfry'),
      ('[프레시지] 소고기 찹스테이크 2인분 냉장 밀키트', '밀키트', 'steak'),
      ('프레시지 왕십리식 야채 곱창 볶음 밀키트 620g', '밀키트', 'stirfry'),
      ('프레시지 푸짐한 김치어묵 우동전골 밀키트 2~3인분 (냉동)', '밀키트', 'stew'),
      ('프레시지 캠핑포차 꼬치 어묵탕 2~3인분 밀키트 (냉동) 575g', '밀키트', 'stew'),
      ('프레시밀 찹스테이크 밀키트 520g', '밀키트', 'steak'),
      ('프레시밀 감자 짜글이 밀키트 2~3인분', '밀키트', 'stew'),
      ('[풀무원] 다논 그릭 플레인 90g x 8입(720g)', '간식', 'yogurt'),
      ('[풀무원다논] 그릭요거트 4종 90g x 8개 (택1)', '간식', 'yogurt'),
      ('[풀무원다논] 그릭요거트 플레인 400g', '간식', 'yogurt'),
      ('[풀무원다논] 그릭요거트 설탕무첨가 플레인 400g', '간식', 'yogurt'),
      ('풀무원다논 그릭 설탕무첨가 플레인', '간식', 'yogurt'),
      ('풀무원 다논 달지않은 그릭요거트 플레인 90g x 16개', '간식', 'yogurt'),
      ('[일동후디스] 그릭요거트 플레인 450g', '간식', 'yogurt'),
    ];

    test('지금 등록한 상품 16개는 모두 이름 키워드 일러스트를 받는다', () {
      for (final (name, type, file) in csv) {
        expect(productFallbackAsset(name, type), _file(file), reason: name);
      }
    });

    test('앞 규칙이 먼저: 닭가슴살 샐러드는 샐러드, 닭가슴살 도시락은 도시락', () {
      expect(productFallbackAsset('닭가슴살 샐러드', '밀키트'), _file('salad'));
      expect(productFallbackAsset('닭가슴살 도시락', '밀키트'), _file('lunchbox'));
      expect(productFallbackAsset('단백질 쉐이크', '간식'), _file('drink'));
      expect(productFallbackAsset('김치 찌개', '밀키트'), _file('stew'));
    });

    test('띄어쓰기가 달라도 키워드를 찾는다', () {
      expect(productFallbackAsset('닭 가슴살 1kg', '식재료'), _file('chicken'));
    });

    test('키워드가 없으면 종류별, 종류도 모르면 null(아이콘 카드)', () {
      expect(productFallbackAsset('현미 1kg', '식재료'), _file('type_ingredient'));
      expect(productFallbackAsset('곤약 비빔면 키트', '밀키트'), _file('type_mealkit'));
      expect(productFallbackAsset('아몬드 25g', '간식'), _file('type_snack'));
      expect(productFallbackAsset('아몬드 25g', '기타'), isNull);
    });

    test('규칙에 쓰는 일러스트 파일은 모두 실제로 있다', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final files = {
        for (final (_, f) in productKeywordImages) f,
        ...productTypeImages.values,
      };
      for (final f in files) {
        final data = await rootBundle.loadString(_file(f));
        expect(data, contains('<svg'), reason: f);
      }
    });
  });

  group('imageUrl 검사 (서버 seed와 같은 규칙)', () {
    test('assets/ 경로와 https 주소만 쓴다', () {
      expect(
        usableImageUrl('assets/images/products/salad.svg'),
        'assets/images/products/salad.svg',
      );
      expect(
        usableImageUrl('https://cdn.example.com/a.png'),
        'https://cdn.example.com/a.png',
      );
      for (final bad in [
        null,
        '',
        '  ',
        'http://cdn.example.com/a.png',
        'assets/../x.png',
        '/etc/a.png',
        'https://',
      ]) {
        expect(usableImageUrl(bad), isNull, reason: '$bad');
      }
    });
  });

  group('상품 사진 (assets/images/products/photos)', () {
    test('정사각형에 가까우면 cover, 가로·세로로 길면 contain', () {
      expect(photoFit(600, 600), BoxFit.cover);
      expect(photoFit(640, 700), BoxFit.cover);
      expect(photoFit(1010, 473), BoxFit.contain); // p11~p13
      expect(photoFit(473, 1010), BoxFit.contain);
      expect(photoFit(0, 0), BoxFit.contain);
    });

    test('products.csv의 이미지URL 16개는 p01~p16 순서이고 모두 앱 에셋에 있다', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final lines = File('../backend/data/products.csv')
          .readAsLinesSync()
          .where((l) => l.trim().isNotEmpty)
          .toList();
      final col = lines.first.split(',').indexOf('이미지URL');
      expect(col, greaterThan(0));
      final paths = [for (final l in lines.skip(1)) l.split(',')[col].trim()];
      expect(paths, [
        for (var i = 1; i <= 16; i++)
          'assets/images/products/photos/p${'$i'.padLeft(2, '0')}.jpg',
      ]);
      for (final path in paths) {
        expect(usableImageUrl(path), path);
        final data = await rootBundle.load(path);
        expect(data.lengthInBytes, greaterThan(1000), reason: path);
      }
    });
  });

  group('ProductImage 위젯', () {
    Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: Center(child: child)),
      ),
    );

    Finder asset(String path) => find.byKey(ValueKey(path));

    testWidgets('imageUrl이 없으면 이름 키워드 일러스트', (tester) async {
      await pump(tester, const ProductImage(name: '그릭요거트 플레인', type: '간식'));
      expect(asset(_file('yogurt')), findsOneWidget);
      expect(find.bySemanticsLabel('그릭요거트 플레인 이미지'), findsOneWidget);
    });

    testWidgets('imageUrl(assets/)이 있으면 그 이미지가 먼저', (tester) async {
      await pump(
        tester,
        ProductImage(name: '그릭요거트 플레인', type: '간식', imageUrl: _file('salad')),
      );
      expect(asset(_file('salad')), findsOneWidget);
      expect(asset(_file('yogurt')), findsNothing);
    });

    testWidgets('키워드·종류가 모두 없으면 아이콘 카드', (tester) async {
      await pump(tester, const ProductImage(name: '아몬드', type: '기타', size: 40));
      expect(find.byType(ProductIconCard), findsOneWidget);
      expect(find.byType(SvgPicture), findsNothing);
      expect(tester.getSize(find.byType(ProductIconCard)), const Size(40, 40));
    });

    testWidgets('앱에 없는 assets 경로면 이름·종류 일러스트로 대신한다', (tester) async {
      await pump(
        tester,
        const ProductImage(
          name: '닭가슴살 1kg',
          type: '식재료',
          imageUrl: 'assets/images/products/없는파일.svg',
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      expect(asset(_file('chicken')), findsOneWidget);
    });

    Future<RawImage> loadPhoto(WidgetTester tester, String path) async {
      await pump(
        tester,
        ProductImage(name: '그릭요거트', type: '간식', imageUrl: path),
      );
      // 사진을 읽고 푸는 동안에는 일러스트가 보인다
      expect(asset(_file('yogurt')), findsOneWidget);
      for (var i = 0; i < 20 && find.byType(RawImage).evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      return tester.widget<RawImage>(find.byType(RawImage));
    }

    testWidgets('정사각형 사진(p16)은 cover로 꽉 채운다', (tester) async {
      final image = await loadPhoto(
        tester,
        'assets/images/products/photos/p16.jpg',
      );
      expect(image.fit, BoxFit.cover);
      expect(asset(_file('yogurt')), findsNothing);
    });

    testWidgets('가로로 긴 사진(p12)은 contain + 흰 배경, 둥근 모서리 유지', (tester) async {
      final image = await loadPhoto(
        tester,
        'assets/images/products/photos/p12.jpg',
      );
      expect(image.fit, BoxFit.contain);
      final box = tester.widget<ColoredBox>(
        find
            .ancestor(
              of: find.byType(RawImage),
              matching: find.byType(ColoredBox),
            )
            .first,
      );
      expect(box.color, Colors.white);
      expect(
        find.ancestor(
          of: find.byType(RawImage),
          matching: find.byType(ClipRRect),
        ),
        findsOneWidget,
      );
    });

    testWidgets('앱에 없는 사진 경로면 이름·종류 일러스트로 대신한다', (tester) async {
      await pump(
        tester,
        const ProductImage(
          name: '닭가슴살 1kg',
          type: '식재료',
          imageUrl: 'assets/images/products/photos/p99.jpg',
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      expect(asset(_file('chicken')), findsOneWidget);
      expect(find.byType(RawImage), findsNothing);
    });

    testWidgets('https 이미지를 불러오지 못하면 이름·종류 일러스트로 대신한다', (tester) async {
      await pump(
        tester,
        const ProductImage(
          name: '닭가슴살 1kg',
          type: '식재료',
          imageUrl: 'https://cdn.example.com/none.png',
        ),
      );
      // 불러오는 동안에도 일러스트가 보이고, 실패한 뒤에도 일러스트가 남는다
      expect(asset(_file('chicken')), findsOneWidget);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      expect(asset(_file('chicken')), findsOneWidget);
    });
  });
}
