import 'dart:convert';

import 'package:capstone/core/api/auth_api.dart';
import 'package:capstone/core/state/user_data.dart';
import 'package:capstone/features/home/presentation/home_meal_sheet.dart';
import 'package:capstone/features/home/presentation/meal_next_step.dart';
import 'package:capstone/features/profile/presentation/profile_tab.dart';
import 'package:capstone/features/records/presentation/records_tab.dart';
import 'package:capstone/features/social/presentation/post_detail_screen.dart'
    show resetPostStore;
import 'package:capstone/features/social/presentation/post_photo.dart';
import 'package:capstone/features/social/presentation/social_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

// 정리 뒤 수정: 배송지·결제 수단 메뉴 숨김, 식단 상세에서 이름 고치기, 크루 인증 뒤 크루 숫자 다시 받기.

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

// 1×1 PNG
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

final _today = DateTime(2026, 12, 9);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'access_token': 't'});
    resetUserData();
    resetPostStore();
    signedIn = false;
  });

  tearDown(() => signedIn = false);

  Future<void> setSize(WidgetTester tester) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('프로필 쇼핑 묶음에는 주문 · 구독 내역만 보이고 배송지·결제 수단은 숨긴다', (tester) async {
    await setSize(tester);
    // 테스트 글꼴은 실제보다 넓어 체중 그래프 날짜 줄이 넘친다. 이 경고만 무시한다.
    final original = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.toString().contains('overflowed')) return;
      original?.call(details);
    };
    addTearDown(() => FlutterError.onError = original);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: ProfileTab())),
    );
    await tester.scrollUntilVisible(
      find.text('주문 · 구독 내역'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('주문 · 구독 내역'), findsOneWidget);
    expect(find.text('배송지 관리'), findsNothing);
    expect(find.text('결제 수단'), findsNothing);
  });

  group('식단 상세에서 음식 이름 고치기', () {
    late Map<DateTime, Map<String, HomeMeal>> meals;
    late List<HomeMeal> saved;

    Future<void> openDetails(WidgetTester tester) async {
      await setSize(tester);
      saved = [];
      meals = {
        _today: {
          '아침': (type: '아침', values: ['그릭 요거트', '320', '40', '18', '6']),
        },
      };
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RecordsTab(
              onOpenShop: () {},
              today: _today,
              height: 170,
              defaultWeight: 70,
              mealsByDate: meals,
              onMealSaved: (_, meal) async {
                saved.add(meal);
                return null;
              },
              onMealDeleted: (_, _) async => null,
              weights: const {},
              onWeightSaved: (_, _) async => null,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('그릭 요거트'));
      await tester.pumpAndSettle();
    }

    Finder nameField() => find.widgetWithText(TextField, '음식 이름');
    FilledButton saveButton(WidgetTester tester) =>
        tester.widget(find.widgetWithText(FilledButton, '저장'));

    testWidgets('이름을 바꿔 저장하면 새 이름(앞뒤 공백 없이)과 숫자가 함께 넘어간다', (tester) async {
      await openDetails(tester);
      expect(find.widgetWithText(TextField, '그릭 요거트'), findsOneWidget);
      await tester.enterText(nameField(), '  두부 요거트 ');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '저장'));
      await tester.pumpAndSettle();
      expect(saved.single.values, ['두부 요거트', '320', '40', '18', '6']);
    });

    testWidgets('이름을 비우면 [저장]을 누를 수 없다', (tester) async {
      await openDetails(tester);
      expect(saveButton(tester).onPressed, isNotNull);
      await tester.enterText(nameField(), '   ');
      await tester.pump();
      expect(saveButton(tester).onPressed, isNull);
      await tester.enterText(nameField(), '현미밥');
      await tester.pump();
      expect(saveButton(tester).onPressed, isNotNull);
    });
  });

  testWidgets('소셜 탭 밖에서 크루 인증을 올리면 크루 리워드 숫자를 바로 다시 받는다', (tester) async {
    await setSize(tester);
    signedIn = true;
    var posted = false;
    var crewLoads = 0;
    pickPostPhoto = (_) async => _png;
    apiClient = MockClient((request) async {
      final path = request.url.path;
      if (path == '/posts' && request.method == 'POST') {
        posted = true;
        return _json({'id': 42}, 201);
      }
      if (path == '/posts/42/photo') return _json({}, 201);
      if (path == '/crews/me') {
        crewLoads++;
        return _json({
          'crew': {
            'id': 1,
            'name': '러닝 크루',
            'goal': '5kg 감량',
            'intro': '',
            'maxMembers': 5,
            'members': 1,
          },
          'role': 'LEADER',
          'applied': null,
          'streak': posted ? 1 : 0,
          'certifiedToday': posted ? [1] : <int>[],
          'weekReward': posted ? 5 : 0,
        });
      }
      if (path == '/crews/me/members') {
        return _json([
          {'userId': 1, 'nickname': '나', 'role': 'LEADER', 'mine': true},
        ]);
      }
      if (path == '/posts' ||
          path == '/posts/crew' ||
          path == '/crews' ||
          path == '/crews/me/applications') {
        return _json([]);
      }
      return _json({'message': 'not found'}, 404);
    });

    // 소셜 탭(내 크루)이 떠 있는 상태에서, 탭 밖(식단 저장 뒤 알림)의 [크루에 인증하기]로 올린다
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              const Expanded(child: SocialTab(initialView: SocialView.crew)),
              Builder(
                builder: (context) => TextButton(
                  onPressed: () => certifyMeal(context, '저녁'),
                  child: const Text('탭 밖에서 인증'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('이번 주 0 / 300P'), findsOneWidget);
    final loadsBefore = crewLoads;

    await tester.tap(find.text('탭 밖에서 인증'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('사진 추가'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('앨범에서 고르기'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '저녁 인증');
    await tester.pump();
    await tester.tap(find.text('업로드'));
    await tester.pumpAndSettle();

    expect(posted, isTrue);
    expect(crewLoads, greaterThan(loadsBefore));
    expect(find.text('이번 주 5 / 300P'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });
}
