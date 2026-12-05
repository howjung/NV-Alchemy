import 'package:capstone/app/antifreeze_app.dart';
import 'package:capstone/core/widgets/app_screen_frame.dart';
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
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(Hero), findsWidgets); // 전환 중 마스코트 비행
    await tester.pumpAndSettle();
    expect(find.text('다시 만나서 반가워요'), findsOneWidget);
  });
}
