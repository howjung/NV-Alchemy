import 'package:capstone/core/navigation/app_routes.dart';
import 'package:capstone/core/state/user_data.dart';
import 'package:capstone/core/theme/app_theme.dart';
import 'package:capstone/features/onboarding/presentation/onboarding_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

// 가입 화면 [다음] → 프로필 정보 화면. 크롬 디버그처럼 넓은 창, 앱과 같은 경로·테마로 띄운다.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    resetUserData();
  });

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ko'),
        supportedLocales: const [Locale('ko')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: AppTheme.light,
        initialRoute: AppRoutes.signUp,
        routes: AppRoutes.routes,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> fill(
    WidgetTester tester, {
    String email = 'new@test.com',
    String password = 'testpass123',
    String? confirm,
    String phone = '010-1234-5678',
    bool terms = true,
  }) async {
    await tester.enterText(find.byType(TextField).at(0), email);
    await tester.enterText(find.byType(TextField).at(1), password);
    await tester.enterText(find.byType(TextField).at(2), confirm ?? password);
    // 팀 최신 가입 화면은 휴대폰 번호(필수)를 비밀번호 확인 다음에 검사한다
    await tester.enterText(find.byType(TextField).at(3), phone);
    if (terms) {
      await tester.ensureVisible(find.text('전체 동의'));
      await tester.tap(find.text('전체 동의'));
      await tester.pump();
    }
  }

  Future<void> next(WidgetTester tester) async {
    await tester.ensureVisible(find.text('다음'));
    await tester.tap(find.text('다음'));
    await tester.pumpAndSettle();
  }

  for (final size in const [Size(1280, 800), Size(402, 874)]) {
    testWidgets('올바르게 입력하면 프로필 정보 화면으로 넘어간다 (${size.width.toInt()}px)', (
      tester,
    ) async {
      await open(tester, size: size);
      await fill(tester);
      await next(tester);
      expect(find.byType(ProfileOnboardingScreen), findsOneWidget);
      expect(find.text('프로필 정보'), findsOneWidget);
    });
  }

  testWidgets('프로필 화면이 안내 문구(이메일 중복 등)를 들고 돌아오면 가입 화면에 보여 준다', (tester) async {
    await open(tester);
    await fill(tester);
    await next(tester);
    // 온보딩이 409를 받으면 Navigator.pop(context, e.message)로 돌아온다
    tester.state<NavigatorState>(find.byType(Navigator)).pop('이미 가입된 이메일이에요.');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(ProfileOnboardingScreen), findsNothing);
    expect(find.text('이미 가입된 이메일이에요.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  const cases = {
    '이메일 형식': ('abc', 'testpass123', null, true, '이메일 주소를 확인해 주세요'),
    '8자 미만': (
      'new@test.com',
      'abc1234',
      null,
      true,
      '비밀번호는 영문, 숫자 포함 8자 이상이에요',
    ),
    '숫자만 8자': (
      'new@test.com',
      '12345678',
      null,
      true,
      '비밀번호는 영문, 숫자 포함 8자 이상이에요',
    ),
    '영문만 8자': (
      'new@test.com',
      'abcdefgh',
      null,
      true,
      '비밀번호는 영문, 숫자 포함 8자 이상이에요',
    ),
    '확인 불일치': (
      'new@test.com',
      'testpass123',
      'testpass124',
      true,
      '비밀번호가 서로 달라요',
    ),
    '약관 미동의': ('new@test.com', 'testpass123', null, false, '필수 약관에 동의해 주세요'),
  };
  testWidgets('검사에 걸리면 이유가 화면에 보인다: 휴대폰 번호 형식', (tester) async {
    await open(tester);
    await fill(tester, phone: '0101234');
    await tester.ensureVisible(find.text('다음'));
    await tester.tap(find.text('다음'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('휴대폰 번호를 확인해 주세요'), findsOneWidget);
    expect(find.byType(ProfileOnboardingScreen), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  for (final MapEntry(key: name, value: (email, pw, confirm, terms, message))
      in cases.entries) {
    const phone = '010-1234-5678';
    testWidgets('검사에 걸리면 이유가 화면에 보인다: $name', (tester) async {
      await open(tester);
      await fill(
        tester,
        email: email,
        password: pw,
        confirm: confirm,
        phone: phone,
        terms: terms,
      );
      await tester.ensureVisible(find.text('다음'));
      await tester.tap(find.text('다음'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300)); // 토스트가 올라오는 동안
      expect(find.text(message), findsOneWidget);
      // 실제로 화면 안(보이는 영역)에 그려졌는지
      final rect = tester.getRect(find.text(message));
      expect(rect.width, greaterThan(0));
      expect(tester.view.physicalSize.contains(rect.center), isTrue);
      expect(find.byType(ProfileOnboardingScreen), findsNothing);
      await tester.pump(const Duration(seconds: 5));
    });
  }
}
