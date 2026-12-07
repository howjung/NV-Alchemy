import 'package:capstone/app/antifreeze_app.dart';
import 'package:capstone/core/widgets/app_screen_frame.dart';
import 'package:capstone/features/auth/presentation/auth_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('starts with the Figma-sized splash frame', (tester) async {
    await tester.pumpWidget(const AntifreezeApp());

    expect(find.byType(AppScreenFrame), findsOneWidget);
    expect(find.bySemanticsLabel('SPLASH'), findsOneWidget);
  });

  testWidgets('splash flies the mascot into the login screen', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const AntifreezeApp());
    // 스플래시는 그림을 다 받은 뒤 시작한다(이미지 디코딩은 실제 시간이 필요)
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    await tester.pump();
    // 연출 3.2초 + 완성 화면 0.9초 뒤 전환이 시작된다(한 번에 건너뛰면 대기 타이머를 놓쳐 나눠 진행)
    for (var i = 0; i < 53; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(Hero), findsWidgets); // 전환 중 마스코트 비행
    await tester.pumpAndSettle();
    expect(find.text('다시 만나서 반가워요'), findsOneWidget);
  });

  testWidgets('splash keeps its length when reduce motion is on', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const AntifreezeApp());
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    await tester.pump();
    // 5%로 줄었다면 0.16초 연출 + 0.9초 머무름 뒤 이미 로그인 화면이다
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('다시 만나서 반가워요'), findsNothing);
    expect(find.byType(SplashScreen), findsOneWidget);
    for (var i = 0; i < 25; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    expect(find.text('다시 만나서 반가워요'), findsOneWidget);
  });
}
