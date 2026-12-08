import 'package:capstone/features/profile/presentation/profile_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

// 프로필의 배송지·결제 수단은 기기에만 저장하는 예시 기능이라 모의 결제에서는 쓰지 않는다는 안내.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final (view, title) in [
    (ProfileView.address, '배송지 관리'),
    (ProfileView.payment, '결제 수단'),
  ]) {
    testWidgets('$title 화면에 "모의 결제에서는 쓰이지 않아요" 안내', (tester) async {
      tester.view.physicalSize = const Size(402, 874);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ProfileTab(initialView: view)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(title), findsWidgets);
      expect(find.text('모의 결제에서는 쓰이지 않아요.'), findsOneWidget);
    });
  }
}
