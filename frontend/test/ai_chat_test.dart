import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:capstone/core/api/auth_api.dart';
import 'package:capstone/core/state/user_data.dart';
import 'package:capstone/features/home/presentation/ai_chat_screen.dart';

http.Response _json(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({tokenKey: 't'});
    resetUserData();
  });

  testWidgets('a suggested question gets the coach reply', (tester) async {
    Map<String, dynamic>? sent;
    apiClient = MockClient((request) async {
      sent = jsonDecode(request.body) as Map<String, dynamic>;
      return _json({'reply': '닭가슴살 샐러드를 드셔 보세요.', 'remaining': 19}, 201);
    });
    await tester.pumpWidget(const MaterialApp(home: AiChatScreen()));
    // 첫 칩은 시간대(아침·점심·저녁)에 따라 바뀐다
    final chip = find.byType(ActionChip).first;
    final question = ((tester.widget<ActionChip>(chip).label) as Text).data!;
    expect(question, endsWith('추천해줘'));
    await tester.tap(chip);
    await tester.pumpAndSettle();

    expect(sent!['messages'], [
      {'role': 'user', 'text': question},
    ]);
    expect((sent!['goal'] as Map).keys, ['calories', 'carbs', 'protein', 'fat']);
    expect(find.text('닭가슴살 샐러드를 드셔 보세요.'), findsOneWidget);
    expect(find.textContaining('오늘 남은 질문 19번'), findsOneWidget);
    expect(find.text('단백질 더 채우려면?'), findsNothing); // 예시 질문은 첫 질문 뒤에 숨긴다
  });

  testWidgets('a failed question goes back into the input', (tester) async {
    apiClient = MockClient(
      (_) async => _json({'message': '지금은 답할 수 없어요.'}, 503),
    );
    await tester.pumpWidget(const MaterialApp(home: AiChatScreen()));
    await tester.enterText(find.byType(TextField), '간식 추천');
    await tester.tap(find.byTooltip('보내기'));
    await tester.pumpAndSettle();

    expect(find.text('지금은 답할 수 없어요.'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '간식 추천',
    );
    await tester.pump(const Duration(seconds: 5));
  });

  // [보강·하우정] 홈 AI 한마디를 이어 받고, 쇼핑 추천으로 넘어간다
  testWidgets('the home tip seeds the chat and opens the shop', (tester) async {
    var shop = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push<void>(
              context,
              MaterialPageRoute(
                builder: (_) => AiChatScreen(
                  tip: (title: '오늘 단백질 30g 더 챙겨요', body: '두부를 더해 보세요'),
                  onOpenShop: () => shop++,
                ),
              ),
            ),
            child: const Text('열기'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();

    expect(find.textContaining('두부를 더해 보세요'), findsOneWidget);
    expect(find.text('오늘 단백질 30g 더 챙겨요. 어떻게 하면 좋을까요?'), findsOneWidget);
    // 테스트 창(800×600)에서는 칩이 아래 안내 줄과 겹쳐 눌린 효과만 직접 부른다
    tester
        .widget<ActionChip>(find.widgetWithText(ActionChip, '쇼핑 추천 보기 ›'))
        .onPressed!();
    await tester.pumpAndSettle();
    expect(shop, 1);
    expect(find.byType(AiChatScreen), findsNothing);
  });
}
