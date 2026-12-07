import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:capstone/core/api/auth_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:capstone/core/state/user_data.dart';
import 'package:capstone/features/auth/presentation/auth_screens.dart';
import 'package:capstone/features/onboarding/presentation/onboarding_screens.dart';

void main() {
  setUp(resetUserData);

  testWidgets('login blocks empty input', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: LoginScreen()));
    await tester.tap(find.text('로그인').last);
    await tester.pump();
    expect(find.text('이메일과 비밀번호를 확인해 주세요'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('sign up checks password rule and required terms', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: SignUpScreen()));
    await tester.enterText(find.byType(TextField).at(0), 'a@b.com');
    await tester.enterText(find.byType(TextField).at(1), 'abc');
    await tester.ensureVisible(find.text('다음'));
    await tester.tap(find.text('다음'));
    await tester.pump();
    expect(find.text('비밀번호는 영문, 숫자 포함 8자 이상이에요'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('onboarding rejects non-numeric body values', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: BodyGoalOnboardingScreen()),
    );
    await tester.enterText(find.byType(TextField).at(0), '');
    await tester.ensureVisible(find.text('다음'));
    await tester.tap(find.text('다음'));
    await tester.pump();
    expect(find.text('숫자를 입력해 주세요.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('onboarding rejects out of range height', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: BodyGoalOnboardingScreen()),
    );
    await tester.enterText(find.byType(TextField).at(0), '99');
    await tester.enterText(find.byType(TextField).at(1), '70');
    await tester.enterText(find.byType(TextField).at(2), '65');
    await tester.ensureVisible(find.text('다음'));
    await tester.tap(find.text('다음'));
    await tester.pump();
    expect(find.text('키 범위는 100~250cm로 입력해 주세요.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('onboarding profile needs nickname and birthday', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: ProfileOnboardingScreen()));
    await tester.enterText(find.byType(TextField).at(0), 'a');
    await tester.ensureVisible(find.text('다음'));
    await tester.tap(find.text('다음'));
    await tester.pump();
    expect(find.text('닉네임은 2~12자로 입력해 주세요.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });

  test('formatPhone은 휴대폰 번호만 010-1234-5678 형식으로 맞춘다', () {
    expect(formatPhone('01012345678'), '010-1234-5678');
    expect(formatPhone('010 123 4567'), '010-123-4567');
    expect(formatPhone('010-1234-5678'), '010-1234-5678');
    expect(formatPhone('02-123-4567'), isNull);
    expect(formatPhone('0101234'), isNull);
  });

  testWidgets('sign up joins the chosen email domain and sends the phone', (
    tester,
  ) async {
    Object? args;
    await tester.pumpWidget(
      MaterialApp(
        home: const SignUpScreen(),
        onGenerateRoute: (settings) {
          args = settings.arguments;
          return MaterialPageRoute<Object?>(builder: (_) => const SizedBox());
        },
      ),
    );
    await tester.enterText(find.byType(TextField).at(0), 'hong');
    await tester.tap(find.text('직접 입력'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('@naver.com').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(1), 'abcd1234');
    await tester.enterText(find.byType(TextField).at(2), 'abcd1234');
    await tester.enterText(find.byType(TextField).at(3), '01012345678');
    await tester.ensureVisible(find.text('전체 동의'));
    await tester.tap(find.text('전체 동의'));
    await tester.ensureVisible(find.text('다음'));
    await tester.tap(find.text('다음'));
    await tester.pumpAndSettle();
    expect(args, (
      account: (email: 'hong@naver.com', password: 'abcd1234'),
      phone: '010-1234-5678',
    ));
  });

  testWidgets('password recovery sends a code then resets with it', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final bodies = <String, Object?>{};
    apiClient = MockClient((request) async {
      bodies[request.url.path] = jsonDecode(request.body);
      return http.Response('{"ok":true}', 201);
    });
    await tester.pumpWidget(
      const MaterialApp(home: PasswordRecoveryScreen()),
    );
    await tester.enterText(find.byType(TextField).at(0), 'a@b.com');
    await tester.tap(find.text('코드 보내기'));
    await tester.pumpAndSettle();
    expect(bodies['/auth/password-reset'], {'email': 'a@b.com'});
    expect(find.text('인증 코드'), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(0), '123456');
    await tester.enterText(find.byType(TextField).at(1), 'newpass12');
    await tester.enterText(find.byType(TextField).at(2), 'newpass12');
    await tester.ensureVisible(find.text('비밀번호 바꾸기'));
    await tester.tap(find.text('비밀번호 바꾸기'));
    await tester.pump();
    await tester.pump();
    expect(bodies['/auth/password-reset/confirm'], {
      'email': 'a@b.com',
      'code': '123456',
      'newPassword': 'newpass12',
    });
    await tester.pump(const Duration(seconds: 5));
  });
}
