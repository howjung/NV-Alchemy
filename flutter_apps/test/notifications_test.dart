import 'package:capstone/features/home/presentation/home_detail_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('swiping a notification left deletes it', (tester) async {
    tester.view.physicalSize = const Size(402, 874); // Figma 화면 크기
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: NotificationsScreen()));
    const title = '오늘 식단을 아직 기록하지 않았어요';
    expect(find.text('이전'), findsOneWidget);

    await tester.drag(find.text(title), const Offset(-500, 0));
    await tester.pumpAndSettle();

    expect(find.text(title), findsNothing);
    expect(find.text('이전'), findsNothing); // 비면 묶음 제목도 사라진다
    expect(find.text('알림을 삭제했어요'), findsOneWidget);
    expect(find.text('식단 기록으로 5P를 받았어요'), findsOneWidget);
  });
}
