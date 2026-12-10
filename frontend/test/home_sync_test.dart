import 'dart:convert';
import 'dart:typed_data';

import 'package:capstone/core/api/auth_api.dart';
import 'package:capstone/core/api/record_api.dart';
import 'package:capstone/core/state/body_metrics.dart';
import 'package:capstone/core/state/user_data.dart';
import 'package:capstone/features/home/presentation/ai_chat_screen.dart';
import 'package:capstone/features/home/presentation/home_hero_state.dart';
import 'package:capstone/features/home/presentation/home_meal_sheet.dart';
import 'package:capstone/features/home/presentation/home_screens.dart';
import 'package:capstone/features/profile/presentation/profile_tab.dart';
import 'package:capstone/features/social/presentation/post_photo.dart';
import 'package:capstone/features/social/presentation/social_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _day(DateTime date) => date.toIso8601String().substring(0, 10);

Streak _streak({
  int days = 0,
  bool recordedToday = false,
  int missed = 0,
  int? next = 3,
}) => (
  days: days,
  recordedToday: recordedToday,
  broken: missed > 0,
  missedDays: missed,
  nextMilestone: next,
);

class _FakeServer {
  final calls = <String>[];
  final meals = <Map<String, Object?>>[];
  var down = false;
  Map<String, String>? tipQuery;
  String? foodQuery;
  final notifications = <Map<String, Object?>>[];
  final posts = <Map<String, Object?>>[];
  final crews = <Map<String, Object?>>[];
  final crewPosts = <Map<String, Object?>>[];
  final members = <Map<String, Object?>>[
    {'userId': 1, 'nickname': '테스터', 'role': 'LEADER', 'mine': true},
  ];
  Map<String, Object?> mine = {'crew': null, 'role': null, 'applied': null};
  Map<String, Object?> streak = {
    'days': 0,
    'recordedToday': false,
    'broken': true,
    'missedDays': 2,
    'nextMilestone': 3,
  };

  MockClient get client => MockClient((request) async {
    final path = request.url.path;
    calls.add('${request.method} $path');
    Object body = <Object>[];
    if (down) return _json({'message': '서버 점검 중이에요'}, 503);
    if (path == '/auth/login') return _json({'accessToken': 't'}, 201);
    if (path == '/users/me') {
      return _json({'id': 1, 'email': 'a@b.com', 'nickname': '테스터'});
    }
    if (RegExp(r'^/users/\d+$').hasMatch(path)) {
      body = {
        'id': int.parse(path.split('/').last),
        'nickname': '다른사람',
        'hasPhoto': false,
        'crewName': '러닝',
      };
    }
    if (RegExp(r'^/posts/users/\d+$').hasMatch(path)) {
      final id = int.parse(path.split('/').last);
      body = [
        for (final p in posts)
          if (p['userId'] == id) p,
      ];
    }
    if (path == '/streak') body = streak;
    // 서버처럼 기록한 날 수 × 5P
    if (path == '/points') {
      body = {
        'balance': meals.isEmpty ? 0 : 5,
        'history': [
          if (meals.isNotEmpty)
            {
              'date': meals.first['recordedDate'],
              'amount': 5,
              'reason': '식단 기록',
            },
        ],
      };
    }
    if (path == '/ai/tip') {
      tipQuery = request.url.queryParameters;
      body = {
        'title': meals.isEmpty ? '오늘 식단을 기록해 보세요' : '단백질이 70g 부족해요',
        'body': '계란이나 두부를 더해 보세요',
        'source': 'rule',
      };
    }
    if (path == '/shop/recommendations') {
      final product = {
        'id': 3,
        'name': '서버 추천 샐러드',
        'type': '샐러드',
        'price': 5900,
        'seller': '컬리',
        'productUrl': 'https://example.com/3',
      };
      body = [
        {'product': product, 'reason': '단백질이 부족해서 골랐어요'},
      ];
    }
    if (path == '/foods') {
      foodQuery = request.url.queryParameters['q'];
      body = [
        {
          'name': '김치찌개',
          'unit': 'g',
          'calories': 61,
          'carbs': 2.98,
          'protein': 3.77,
          'fat': 3.75,
          'serving': 400,
        },
      ];
    }
    if (path == '/crews' && request.method == 'GET') body = crews;
    if (path == '/crews' && request.method == 'POST') {
      final crew = {
        'goal': '',
        'intro': '',
        ...jsonDecode(request.body) as Map<String, Object?>,
        'id': 1,
        'members': 1,
        'status': 'JOINED',
      };
      crews.add(crew);
      mine = {'crew': crew, 'role': 'LEADER', 'applied': null};
      return _json(crew, 201);
    }
    if (path == '/crews/me') body = mine;
    if (path == '/crews/me/members') body = members;
    if (path == '/crews/me/applicants') body = <Object>[];
    if (path.startsWith('/crews/me/members/') && request.method == 'DELETE') {
      members.removeWhere((m) => path.endsWith('/${m['userId']}'));
      return _json({}, 200);
    }
    if (path == '/crews/me/application' && request.method == 'DELETE') {
      crews.first['status'] = null;
      mine = {'crew': null, 'role': null, 'applied': null};
      return _json({}, 200);
    }
    if (RegExp(r'^/crews/\d+$').hasMatch(path) && request.method == 'GET') {
      body = {
        ...crews.first,
        'leader': '대장',
        'streak': 3,
        'photoPostIds': <int>[],
      };
    }
    if (RegExp(r'^/crews/\d+/apply$').hasMatch(path)) {
      final crew = crews.first;
      crew['status'] = 'PENDING';
      mine = {
        'crew': null,
        'role': null,
        'applied': {'id': crew['id'], 'name': crew['name']},
      };
      return _json({}, 201);
    }
    if (path == '/posts/crew') body = crewPosts;
    if (path == '/posts' && request.method == 'GET') body = posts;
    if (path == '/posts' && request.method == 'POST') {
      final row = {
        ...jsonDecode(request.body) as Map<String, Object?>,
        'id': 10 + posts.length,
        'userId': 1,
        'author': '테스터',
        'mine': true,
        'likes': 0,
        'liked': false,
        'commentCount': 0,
        'hasPhoto': false,
        'createdAt': DateTime.now().toUtc().toIso8601String(),
      };
      posts.insert(0, row);
      return _json(row, 201);
    }
    if (RegExp(r'^/posts/\d+/photo$').hasMatch(path)) body = {};
    if (RegExp(r'^/posts/\d+/like$').hasMatch(path)) {
      body = {'liked': true, 'likes': 1};
    }
    if (RegExp(r'^/posts/\d+/comments/\d+$').hasMatch(path)) {
      return _json({}, 200);
    }
    if (path.startsWith('/posts/') && path.endsWith('/comments')) {
      if (request.method == 'POST') {
        return _json({
          ...jsonDecode(request.body) as Map<String, Object?>,
          'id': 9,
          'userId': 1,
          'author': '테스터',
          'createdAt': DateTime.now().toUtc().toIso8601String(),
          'mine': true,
        }, 201);
      }
      body = [
        {
          'id': 8,
          'userId': 102,
          'author': '다른사람',
          'text': '맛있어 보여요',
          'createdAt': DateTime.now().toUtc().toIso8601String(),
          'mine': false,
        },
      ];
    }
    if (path == '/notifications' && request.method == 'GET') {
      body = notifications;
    }
    if (request.method == 'DELETE' && path.startsWith('/notifications/')) {
      notifications.removeWhere((n) => '/notifications/${n['id']}' == path);
      body = <String, Object?>{};
    }
    if (path == '/notifications/read') {
      for (final n in notifications) {
        n['isRead'] = true;
      }
      body = <String, Object?>{};
    }
    if (path == '/meals' && request.method == 'GET') body = meals;
    if (path == '/meals' && request.method == 'POST') {
      final meal = {
        ...jsonDecode(request.body) as Map<String, Object?>,
        'id': 9,
      };
      meals.add(meal);
      streak = {
        'days': 1,
        'recordedToday': true,
        'broken': false,
        'missedDays': 0,
        'nextMilestone': 3,
      };
      body = meal;
    }
    if (request.method == 'DELETE') body = {'ok': true};
    return _json(body);
  });

  static http.Response _json(Object body, [int status = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), status);
}

Future<_FakeServer> _signIn(WidgetTester tester) async {
  tester.view.physicalSize = const Size(402, 874);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final server = _FakeServer();
  apiClient = server.client;
  await login((email: 'a@b.com', password: 'abcd1234'));
  server.calls.clear();
  return server;
}

Future<void> _openHome(WidgetTester tester) async {
  await tester.pumpWidget(const MaterialApp(home: MainShell()));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    resetUserData();
    await logout();
  });

  test('today is the Korean date', () {
    expect(todayKst(DateTime.utc(2026, 11, 26, 15)), DateTime(2026, 11, 27));
    expect(
      todayKst(DateTime.utc(2026, 11, 26, 14, 59)),
      DateTime(2026, 11, 26),
    );
  });

  test('hero follows the streak', () {
    for (final (missed, stage) in [(1, 1), (2, 2), (3, 3), (10, 3)]) {
      expect(
        heroLook(_streak(missed: missed)).mascot,
        endsWith('missed$stage.svg'),
      );
    }
    final before = heroLook(_streak(days: 6, next: 7));
    expect(before.title, '오늘도 기록하면 7일이에요');
    expect(before.subtitle, '금빛 테두리까지 1일 남았어요');
    final mealOnly = heroLook(_streak(days: 7, recordedToday: true, next: 14));
    expect(mealOnly.title, mealOnlyTitle);
    expect(mealOnly.mascot, endsWith('home_mascot_gold.svg'));
    expect(
      heroLook(
        _streak(days: 7, recordedToday: true, next: 14),
        weightToday: true,
      ).mascot,
      endsWith('home_mascot_done_gold.svg'),
    );
    expect(heroLook(_streak()).caption, '첫 기록을 기다리고 있어요');
  });

  test('week record marks recorded days and today', () {
    final today = DateTime(2026, 11, 27); // 금요일
    HomeMeal meal(String kcal) =>
        (type: '아침', values: ['밥', kcal, '0', '0', '0']);
    final week = weekRecord(today, {
      DateTime(2026, 11, 23): {'아침': meal('300')}, // 월
      DateTime(2026, 11, 25): {'아침': meal('500')}, // 수
      DateTime(2026, 11, 20): {'아침': meal('900')}, // 지난주
    });
    expect(week.days, [true, false, true, false, null, false, false]);
    expect(week.averageCalories, 400);
    expect(weekRecord(today, {}).averageCalories, isNull);
    expect(
      recentWeights({
        for (var d = 1; d <= 9; d++) DateTime(2026, 11, d): 70.0 + d,
      }),
      [73, 74, 75, 76, 77, 78, 79],
    );
  });

  test('weight trend uses only records inside the period', () {
    final end = DateTime(2026, 11, 27);
    final start = DateTime(2026, 11, 21);
    final trend = weightTrend(
      {
        DateTime(2026, 11, 20): 90, // 기간 전
        DateTime(2026, 11, 21): 74,
        DateTime(2026, 11, 24): 72,
        DateTime(2026, 11, 27): 71,
        DateTime(2026, 11, 28): 100, // 미래
      },
      start,
      end,
    )!;
    expect(trend.points.map((p) => p.$1), [0, .5, 1]);
    expect((trend.top, trend.bottom), (74, 71));
    expect(trend.change, -3);
    expect(trend.average, 72.3);
    expect(weightTrend({end: 70}, start, end), isNull);
  });

  testWidgets('frozen popup shows once, saving a meal melts the hero', (
    tester,
  ) async {
    final server = await _signIn(tester);
    await _openHome(tester);
    expect(find.text('물방울이 얼었어요'), findsOneWidget);
    await tester.tap(find.text('기록하러 가기'));
    await tester.pumpAndSettle();

    expect(find.textContaining('얼음이 차오르고 있어요'), findsOneWidget);
    await tester.tap(find.text('아침'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '샐러드');
    await tester.pump();
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();

    expect(server.calls, containsAllInOrder(['POST /meals', 'GET /streak']));
    expect(server.meals.single['recordedDate'], _day(todayKst()));
    expect(find.textContaining(mealOnlyTitle), findsOneWidget);
    // AI 한마디는 저장 뒤 다시 받아 오고, 하루 목표를 함께 보낸다.
    expect(find.text('단백질이 70g 부족해요'), findsOneWidget);
    expect(server.tipQuery?.keys, containsAll(['calories', 'protein']));
    expect(find.text('1 / 4끼'), findsOneWidget);
    // 하루 첫 식단에 5P가 쌓이고 홈 칩에 바로 보인다.
    expect(find.text('5P'), findsOneWidget);
    // [보강·하우정] 저장 완료 안내를 보여 준 뒤 마스코트 코치 카드가 올라온다
    expect(find.text('물어보기'), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('단백질이 70g 부족해요'), findsNWidgets(2)); // 홈 말풍선 + 카드
    // '추천 보기'를 누르면 카드가 내려가고 쇼핑 탭으로 간다
    await tester.tap(find.text('추천 보기'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      3,
    );
  });

  testWidgets('the coach card asks the coach with the new tip', (tester) async {
    final server = await _signIn(tester);
    (await SharedPreferences.getInstance()).setBool(frozenNoticeKey, true);
    await _openHome(tester);
    await tester.tap(find.text('아침'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '샐러드');
    await tester.pump();
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    await tester.tap(find.text('물어보기'));
    await tester.pumpAndSettle();
    expect(find.byType(AiChatScreen), findsOneWidget);
    expect(find.textContaining('계란이나 두부를 더해 보세요'), findsWidgets);
    expect(server.calls, contains('POST /meals'));
  });

  testWidgets('picking a food from the DB fills the meal fields', (
    tester,
  ) async {
    final server = await _signIn(tester);
    await _openHome(tester);
    await tester.tap(find.text('기록하러 가기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('아침'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('음식 DB에서 찾기'));
    await tester.pumpAndSettle();
    expect(server.foodQuery, '');
    // 처음에는 1인분(400g) 기준으로 보여 준다
    expect(find.textContaining('1인분 400g · 244kcal'), findsOneWidget);
    // 먹은 양 200g이면 100g당 값의 두 배(61 -> 122)
    await tester.enterText(find.widgetWithText(TextField, '1인분'), '200');
    await tester.pump();
    expect(find.textContaining('200g · 122kcal'), findsOneWidget);
    await tester.tap(find.text('김치찌개'));
    await tester.pumpAndSettle();

    final fields = [
      for (final field in tester.widgetList<TextField>(find.byType(TextField)))
        field.controller!.text,
    ];
    expect(fields, containsAllInOrder(['김치찌개', '122', '6', '8', '8']));
  });

  testWidgets(
    'records tab AI recommendation uses the server tip and my numbers',
    (tester) async {
      tester.view.physicalSize = const Size(402, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final server = await _signIn(tester);
      (await SharedPreferences.getInstance()).setBool(frozenNoticeKey, true);
      await _openHome(tester);
      await tester.tap(find.text('기록'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('오늘 남은 영양소로 식단 추천 받기'));
      await tester.pumpAndSettle();

      expect(server.calls, contains('GET /ai/tip'));
      expect(find.text('오늘 식단을 기록해 보세요'), findsOneWidget); // 서버 문장
      // 아직 먹은 것이 없으니 남은 칼로리가 하루 목표 그대로다.
      expect(find.text('${thousands(calorieGoal)} kcal'), findsOneWidget);
      // 상품은 쇼핑탭과 같은 추천 API에서 온다(고정 예시 상품이 아님)
      expect(server.calls, contains('GET /shop/recommendations'));
      expect(find.text('서버 추천 샐러드'), findsOneWidget);
      expect(find.text('단백질이 부족해서 골랐어요'), findsOneWidget);
      expect(find.textContaining('곤약밥'), findsNothing);
    },
  );

  group('pinned headers', () {
    Future<void> signedInHome(WidgetTester tester) async {
      tester.view.physicalSize = const Size(402, 874);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _signIn(tester);
      (await SharedPreferences.getInstance()).setBool(frozenNoticeKey, true);
      await _openHome(tester);
    }

    testWidgets('home header stays on top after scrolling', (tester) async {
      await signedInHome(tester);
      final before = tester.getTopLeft(find.byTooltip('알림')).dy;

      await tester.drag(find.text('오늘 식단 기록'), const Offset(0, -600));
      await tester.pumpAndSettle();

      expect(tester.getTopLeft(find.byTooltip('알림')).dy, before);
    });

    testWidgets('records title and week stay on top after scrolling', (
      tester,
    ) async {
      await signedInHome(tester);
      await tester.tap(find.text('기록'));
      await tester.pumpAndSettle();
      final before = tester.getTopLeft(find.byTooltip('날짜 선택')).dy;

      await tester.drag(find.text('아침').last, const Offset(0, -600));
      await tester.pumpAndSettle();

      expect(tester.getTopLeft(find.byTooltip('날짜 선택')).dy, before);
      expect(find.byTooltip('다음 주'), findsOneWidget);
    });
  });

  group('social posts', () {
    Map<String, Object?> post(int id, String author, {required bool mine}) => {
      'id': id,
      'userId': mine ? 1 : 100 + id,
      'author': author,
      'mine': mine,
      'caption': '$author의 점심',
      'meal': '점심',
      'visibility': '공개',
      'crew': false,
      'likes': 3,
      'liked': false,
      'commentCount': 4,
      'hasPhoto': false,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    };

    Future<_FakeServer> openSocial(
      WidgetTester tester,
      List<Map<String, Object?>> rows, {
      SocialView view = SocialView.feed,
      List<Map<String, Object?>> crews = const [],
      Map<String, Object?>? mine,
      List<Map<String, Object?>> crewPosts = const [],
      List<Map<String, Object?>> members = const [],
    }) async {
      tester.view.physicalSize = const Size(402, 874);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final server = await _signIn(tester);
      server.posts.addAll(rows);
      server.crews.addAll(crews);
      if (mine != null) server.mine = mine;
      server.crewPosts.addAll(crewPosts);
      server.members.addAll(members);
      (await SharedPreferences.getInstance()).setBool(frozenNoticeKey, true);
      await tester.pumpWidget(
        MaterialApp(home: MainShell(initialSocialView: view)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('소셜'));
      await tester.pumpAndSettle();
      return server;
    }

    Finder tiles() => find.bySemanticsLabel('식단 게시물 보기');

    testWidgets('the feed shows server posts instead of the samples', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await openSocial(tester, [
        post(1, '테스터', mine: true),
        post(2, '다른사람', mine: false),
      ]);

      expect(tiles(), findsNWidgets(2)); // 예시 15장은 보이지 않는다
      semantics.dispose();
    });

    testWidgets('pulling the feed down loads posts again', (tester) async {
      final semantics = tester.ensureSemantics();
      final server = await openSocial(tester, [post(2, '다른사람', mine: false)]);
      final before = server.calls.where((c) => c == 'GET /posts').length;

      await tester.fling(tiles().first, const Offset(0, 400), 1000);
      await tester.pumpAndSettle();

      expect(server.calls.where((c) => c == 'GET /posts').length, before + 1);
      semantics.dispose();
    });

    testWidgets(
      'liking and commenting on someone else\'s post hits the server',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final server = await openSocial(tester, [post(2, '다른사람', mine: false)]);

        await tester.tap(tiles().first);
        await tester.pumpAndSettle();
        expect(find.text('다른사람'), findsWidgets); // 작성자 이름
        expect(server.calls, contains('GET /posts/2/comments'));

        await tester.tap(find.bySemanticsLabel(RegExp('^좋아요')).first);
        await tester.pumpAndSettle();
        expect(server.calls, contains('POST /posts/2/like'));
        semantics.dispose();
      },
    );

    testWidgets('a comment shows its time and the post owner can delete it', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final server = await openSocial(tester, [post(3, '테스터', mine: true)]);

      await tester.tap(tiles().first);
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel(RegExp('^댓글 보기')).first);
      await tester.pumpAndSettle();

      expect(find.textContaining('방금 전'), findsWidgets); // 댓글 옆 시간
      await tester.tap(find.text('삭제').last); // 내 글의 댓글은 지울 수 있다
      await tester.pumpAndSettle();
      await tester.tap(find.text('삭제하기'));
      await tester.pumpAndSettle();

      expect(server.calls, contains('DELETE /posts/3/comments/8'));
      expect(find.text('맛있어 보여요'), findsNothing);
      semantics.dispose();
    });

    testWidgets('a crew certification needs a photo', (tester) async {
      final crew = {
        'id': 5,
        'name': '러닝 크루',
        'goal': '',
        'intro': '',
        'maxMembers': 5,
        'members': 1,
        'status': 'JOINED',
      };
      final server = await openSocial(
        tester,
        [],
        view: SocialView.crew,
        mine: {'crew': crew, 'role': 'LEADER', 'applied': null},
      );

      await tester.tap(find.text('오늘 식단 인증하기'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '점심 인증');
      await tester.pump();
      await tester.tap(find.text('업로드'));
      await tester.pumpAndSettle();

      expect(find.text('크루 인증은 식단 사진이 필요해요.'), findsOneWidget);
      expect(server.calls, isNot(contains('POST /posts')));
    });

    testWidgets('applying to a crew goes to the server and waits', (
      tester,
    ) async {
      final server = await openSocial(
        tester,
        [],
        view: SocialView.explore,
        crews: [
          {
            'id': 5,
            'name': '칼로리 컷어스',
            'goal': '-5kg',
            'intro': '',
            'maxMembers': 5,
            'members': 3,
            'status': null,
          },
        ],
      );
      expect(find.text('칼로리 컷어스'), findsOneWidget);

      await tester.tap(find.text('참가 신청'));
      await tester.pumpAndSettle();

      expect(server.calls, contains('POST /crews/5/apply'));
      expect(find.text('신청 취소'), findsOneWidget);

      await tester.tap(find.text('신청 취소'));
      await tester.pumpAndSettle();

      expect(server.calls, contains('DELETE /crews/me/application'));
      expect(find.text('참가 신청'), findsOneWidget);
    });

    testWidgets('tapping a crew shows a preview and can apply from it', (
      tester,
    ) async {
      final server = await openSocial(
        tester,
        [],
        view: SocialView.explore,
        crews: [
          {
            'id': 5,
            'name': '칼로리 컷어스',
            'goal': '-5kg',
            'intro': '같이 빼요',
            'maxMembers': 5,
            'members': 3,
            'status': null,
          },
        ],
      );

      await tester.tap(find.text('칼로리 컷어스'));
      await tester.pumpAndSettle();
      expect(server.calls, contains('GET /crews/5'));
      expect(find.text('크루장 대장 · 3/5명'), findsOneWidget);
      expect(find.text('전원 인증 3일 연속'), findsOneWidget);

      await tester.tap(find.text('참가 신청'));
      await tester.pumpAndSettle();
      expect(server.calls, contains('POST /crews/5/apply'));
    });

    testWidgets('creating a crew saves it and I become the leader', (
      tester,
    ) async {
      final server = await openSocial(tester, [], view: SocialView.explore);

      // 크루가 하나도 없으면 빈 화면 안내의 [첫 크루 만들기]로 만든다
      await tester.ensureVisible(find.text('첫 크루 만들기'));
      await tester.tap(find.text('첫 크루 만들기'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, '러닝 크루');
      await tester.tap(find.widgetWithText(FilledButton, '크루 생성'));
      await tester.pumpAndSettle();

      expect(server.calls, contains('POST /crews'));
      expect(find.text('러닝 크루'), findsWidgets);
      expect(find.textContaining('크루장'), findsOneWidget);
    });

    testWidgets(
      'the crew feed comes from the crew posts API, not the global feed',
      (tester) async {
        final crew = {
          'id': 5,
          'name': '러닝 크루',
          'goal': '',
          'intro': '',
          'maxMembers': 5,
          'members': 2,
          'status': 'JOINED',
        };
        final server = await openSocial(
          tester,
          [], // 전체 피드에는 크루 글이 없다(100개 밖으로 밀려난 상황)
          view: SocialView.crew,
          mine: {'crew': crew, 'role': 'MEMBER', 'applied': null},
          crewPosts: [
            {...post(7, '크루원', mine: false), 'crew': true, 'crewId': 5},
          ],
        );

        expect(server.calls, contains('GET /posts/crew'));
        expect(find.textContaining('크루원의 점심'), findsWidgets);
      },
    );

    testWidgets('the feed mixes my posts and others, newest first', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      // 내 글(1번)이 다른 사람 글(2번)보다 먼저 올라왔다
      await openSocial(tester, [
        post(1, '테스터', mine: true),
        post(2, '다른사람', mine: false),
      ]);

      await tester.tap(tiles().first);
      await tester.pumpAndSettle();

      expect(find.textContaining('다른사람의 점심'), findsWidgets);
      semantics.dispose();
    });

    testWidgets('the crew main shows the server streak and weekly reward', (
      tester,
    ) async {
      final crew = {
        'id': 5,
        'name': '러닝 크루',
        'goal': '-5kg',
        'intro': '',
        'maxMembers': 5,
        'members': 2,
        'status': 'JOINED',
      };
      await openSocial(
        tester,
        [],
        view: SocialView.crew,
        mine: {
          'crew': crew,
          'role': 'LEADER',
          'applied': null,
          'streak': 3,
          'certifiedToday': [1],
          'weekReward': 45,
        },
        members: [
          {'userId': 2, 'nickname': '크루원', 'role': 'MEMBER', 'mine': false},
        ],
      );

      expect(find.text('크루와 함께 연속 3일'), findsOneWidget);
      expect(find.text('이번 주 45 / 300P'), findsOneWidget);
    });

    testWidgets('pulling down the crew main reloads it from the server', (
      tester,
    ) async {
      final crew = {
        'id': 5,
        'name': '러닝 크루',
        'goal': '',
        'intro': '',
        'maxMembers': 5,
        'members': 1,
        'status': 'JOINED',
      };
      final server = await openSocial(
        tester,
        [],
        view: SocialView.crew,
        mine: {'crew': crew, 'role': 'LEADER', 'applied': null},
      );
      final before = server.calls.where((c) => c == 'GET /crews/me').length;

      await tester.fling(find.text('러닝 크루'), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();

      expect(
        server.calls.where((c) => c == 'GET /crews/me').length,
        greaterThan(before),
      );
    });

    testWidgets('a member taps the headcount to see everyone in the crew', (
      tester,
    ) async {
      final crew = {
        'id': 5,
        'name': '러닝 크루',
        'goal': '',
        'intro': '',
        'maxMembers': 5,
        'members': 2,
        'status': 'JOINED',
      };
      await openSocial(
        tester,
        [],
        view: SocialView.crew,
        mine: {'crew': crew, 'role': 'MEMBER', 'applied': null},
        members: [
          {'userId': 2, 'nickname': '크루원', 'role': 'MEMBER', 'mine': false},
        ],
      );

      await tester.tap(find.text('2/5명 · 크루원'));
      await tester.pumpAndSettle();

      expect(find.text('크루원 목록'), findsOneWidget);
      expect(find.text('크루장'), findsOneWidget); // 크루장이 맨 위
      expect(find.text('추방하기'), findsNothing); // 크루원은 추방할 수 없다
    });

    testWidgets('the leader edits the crew info', (tester) async {
      final crew = {
        'id': 5,
        'name': '러닝 크루',
        'goal': '-5kg',
        'intro': '',
        'maxMembers': 5,
        'members': 1,
        'status': 'JOINED',
      };
      final server = await openSocial(
        tester,
        [],
        view: SocialView.crew,
        mine: {'crew': crew, 'role': 'LEADER', 'applied': null},
      );

      await tester.tap(find.byTooltip('크루 메뉴'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('크루 정보 수정'));
      await tester.pumpAndSettle();

      expect(find.text('러닝 크루'), findsWidgets); // 기존 값이 채워져 있다
      await tester.enterText(find.byType(TextFormField).first, '아침 러닝');
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();

      expect(server.calls, contains('PATCH /crews/me'));
      expect(find.text('크루 정보를 수정했어요.'), findsOneWidget);
    });

    testWidgets('the leader confirms before kicking a member', (tester) async {
      final crew = {
        'id': 5,
        'name': '러닝 크루',
        'goal': '',
        'intro': '',
        'maxMembers': 5,
        'members': 2,
        'status': 'JOINED',
      };
      final server = await openSocial(
        tester,
        [],
        view: SocialView.crew,
        mine: {'crew': crew, 'role': 'LEADER', 'applied': null},
      );
      server.members.add({
        'userId': 2,
        'nickname': '크루원',
        'role': 'MEMBER',
        'mine': false,
      });

      await tester.tap(find.byTooltip('크루 메뉴'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('크루원 목록'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('추방하기'));
      await tester.pumpAndSettle();

      expect(find.text('크루원님을 추방하시겠습니까?'), findsOneWidget);
      expect(server.calls, isNot(contains('DELETE /crews/me/members/2')));

      await tester.tap(find.text('추방하기').last);
      await tester.pumpAndSettle();

      expect(server.calls, contains('DELETE /crews/me/members/2'));
      expect(find.text('크루원님을 추방했어요.'), findsOneWidget);
    });

    testWidgets('the comment count comes from the server before opening', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await openSocial(tester, [post(2, '다른사람', mine: false)]);

      await tester.tap(tiles().first);
      await tester.pumpAndSettle();
      expect(
        find.bySemanticsLabel('댓글 보기, 1'),
        findsOneWidget,
      ); // 목록을 받으면 서버 목록 수
      semantics.dispose();
    });

    testWidgets('a photo is uploaded after the post is created', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final server = await openSocial(tester, []);
      pickPostPhoto = (_) async => base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
      );

      await tester.tap(find.byTooltip('게시물 올리기'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('사진 추가'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('앨범에서 고르기'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '사진 점심');
      await tester.pump();
      await tester.tap(find.text('업로드'));
      await tester.pumpAndSettle();

      expect(
        server.calls,
        containsAllInOrder(['POST /posts', 'PUT /posts/10/photo']),
      );
      semantics.dispose();
    });

    testWidgets('tapping the author opens their profile with their posts', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await openSocial(tester, [post(2, '다른사람', mine: false)]);

      await tester.tap(tiles().first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('다른사람').first);
      await tester.pumpAndSettle();

      expect(find.text('러닝 크루'), findsOneWidget);
      expect(find.text('게시물 1'), findsOneWidget);
      expect(tiles(), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('the camera badge uploads a profile photo', (tester) async {
      final server = await openSocial(tester, []);
      pickPostPhoto = (_) async => base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
      );
      await tester.tap(find.text('프로필'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('테스터').first);
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.photo_camera));
      await tester.pumpAndSettle();
      await tester.tap(find.text('앨범에서 고르기'));
      await tester.pumpAndSettle();

      expect(server.calls, contains('PUT /users/me/photo'));
      expect(find.text('프로필 사진을 바꿨어요'), findsOneWidget);
    });

    testWidgets('uploading a post saves it on the server', (tester) async {
      final semantics = tester.ensureSemantics();
      final server = await openSocial(tester, []);
      expect(tiles(), findsNothing);

      await tester.tap(find.byTooltip('게시물 올리기'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '오늘 점심');
      await tester.pump();
      await tester.tap(find.text('업로드'));
      await tester.pumpAndSettle();

      expect(server.calls, contains('POST /posts'));
      expect(server.posts.single['caption'], '오늘 점심');
      expect(tiles(), findsOneWidget);
      semantics.dispose();
    });
  });

  group('notifications', () {
    Map<String, Object?> note(int id, String title, {bool isRead = false}) => {
      'id': id,
      'title': title,
      'body': '오늘 아침 식단을 기록했어요',
      // 한국 시간 오늘 낮 12시 = UTC 03:00
      'createdAt': '${_day(todayKst())}T03:00:00.000Z',
      'isRead': isRead,
    };

    Future<_FakeServer> openAlerts(
      WidgetTester tester,
      List<Map<String, Object?>> rows,
    ) async {
      tester.view.physicalSize = const Size(402, 874);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final server = await _signIn(tester);
      server.notifications.addAll(rows);
      // 끊김 팝업이 알림 아이콘을 덮지 않게 이미 본 것으로 둔다.
      (await SharedPreferences.getInstance()).setBool(frozenNoticeKey, true);
      await _openHome(tester);
      await tester.tap(find.byTooltip('알림'));
      await tester.pumpAndSettle();
      return server;
    }

    testWidgets('shows the server notifications grouped by day', (
      tester,
    ) async {
      await openAlerts(tester, [note(1, '식단 기록으로 5P를 받았어요')]);

      expect(find.text('오늘'), findsOneWidget);
      expect(find.text('식단 기록으로 5P를 받았어요'), findsOneWidget);
      expect(find.text('오후 12:00'), findsOneWidget);
      // 예시 알림은 보이지 않는다.
      expect(find.text('기록이 끊겨 물방울이 얼었어요'), findsNothing);
    });

    testWidgets('tapping a crew application opens the applicants page', (
      tester,
    ) async {
      await openAlerts(tester, [
        {...note(1, '크루 가입 신청'), 'link': 'crew/applicants'},
      ]);

      await tester.tap(find.text('크루 가입 신청'));
      await tester.pumpAndSettle();

      expect(find.text('신청 중인 크루원'), findsOneWidget);
    });

    testWidgets('each kind of notification gets its own icon', (tester) async {
      await openAlerts(tester, [
        note(1, '좋아요'),
        note(2, '댓글'),
        note(3, '불꽃'),
        note(4, '크루 가입 수락'),
        note(5, '3일 연속 기록!'),
        note(6, '식단 기록으로 5P를 받았어요'),
      ]);
      final assets = [
        for (final w in tester.widgetList<SvgPicture>(find.byType(SvgPicture)))
          '${(w.bytesLoader as SvgAssetLoader).assetName}',
      ];
      expect(
        assets,
        containsAll([
          'assets/images/social_like.svg',
          'assets/images/social_comment.svg',
          'assets/images/social_flame.svg',
          'assets/images/home_alert_3.svg',
          'assets/images/home_alert_1.svg',
          'assets/images/home_alert_0.svg',
        ]),
      );
    });

    testWidgets('swiping deletes it on the server too', (tester) async {
      final server = await openAlerts(tester, [note(1, '식단 기록으로 5P를 받았어요')]);

      await tester.drag(find.text('식단 기록으로 5P를 받았어요'), const Offset(-500, 0));
      await tester.pumpAndSettle();

      expect(server.calls, contains('DELETE /notifications/1'));
      expect(server.notifications, isEmpty);
      expect(find.text('아직 알림이 없어요'), findsOneWidget);
    });

    testWidgets('"모두 읽음" marks them read on the server', (tester) async {
      final server = await openAlerts(tester, [note(1, '식단 기록으로 5P를 받았어요')]);

      await tester.tap(find.text('모두 읽음'));
      await tester.pumpAndSettle();

      expect(server.calls, contains('PATCH /notifications/read'));
      expect(server.notifications.single['isRead'], true);
    });

    testWidgets('the home bell dot follows unread server notifications', (
      tester,
    ) async {
      final server = await _signIn(tester);
      server.notifications.add(note(1, '식단 기록으로 5P를 받았어요', isRead: true));
      await _openHome(tester);

      expect(unreadNotifier.value, false); // 모두 읽은 상태

      server.notifications.add(note(2, '3일 연속 기록!'));
      await refreshUnread();
      expect(unreadNotifier.value, true);
    });
  });

  group('photo analysis', () {
    final original = photoToMealValues;
    tearDown(() => photoToMealValues = original);

    Future<void> openPhotoChoice(WidgetTester tester) async {
      await _signIn(tester);
      await _openHome(tester);
      await tester.tap(find.text('기록하러 가기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('아침'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('사진'));
      await tester.pumpAndSettle();
    }

    List<String> fields(WidgetTester tester) => [
      for (final field in tester.widgetList<TextField>(find.byType(TextField)))
        field.controller!.text,
    ];

    testWidgets('a photo fills the five fields as an estimate', (tester) async {
      bool? asked;
      photoToMealValues = (camera) async {
        asked = camera;
        return ['김치찌개', '350', '30', '15', '18'];
      };
      await openPhotoChoice(tester);
      await tester.tap(find.text('앨범에서 고르기'));
      await tester.pumpAndSettle();

      expect(asked, false);
      expect(
        fields(tester),
        containsAllInOrder(['김치찌개', '350', '30', '15', '18']),
      );
      expect(find.text('AI 분석 결과로 채웠어요. 맞는지 확인하고 고쳐 주세요.'), findsOneWidget);
    });

    testWidgets(
      '[보강·하우정] an analyzed photo shows its thumbnail and food name',
      (tester) async {
        photoToMealValues = (camera) async {
          pickedMealPhoto = Uint8List.fromList([1, 2, 3]);
          return ['김치찌개', '350', '30', '15', '18'];
        };
        await openPhotoChoice(tester);
        await tester.tap(find.text('앨범에서 고르기'));
        await tester.pumpAndSettle();

        expect(find.text('AI 분석 완료 · 김치찌개'), findsOneWidget);
        expect(find.byType(Image), findsWidgets);
        await tester.pump(const Duration(seconds: 1)); // 강조가 끝나게
      },
    );

    testWidgets('[보강·하우정] the analyzed photo is saved as the meal photo', (
      tester,
    ) async {
      final bytes = Uint8List.fromList([1, 2, 3]);
      photoToMealValues = (camera) async {
        pickedMealPhoto = bytes;
        return ['김치찌개', '350', '30', '15', '18'];
      };
      final server = _FakeServer();
      await openPhotoChoice(tester);
      server.calls.clear();
      apiClient = server.client;
      await tester.tap(find.text('앨범에서 고르기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();

      expect(
        server.calls,
        containsAllInOrder(['POST /meals', 'PUT /meals/9/photo']),
      );
      expect(mealPhotoIds[(todayKst(), '아침')], 9);
      expect(mealPhotoCache[(todayKst(), '아침')], bytes);
      await tester.pump(const Duration(seconds: 12)); // 코치 카드가 내려가게
    });

    testWidgets('a failed analysis keeps the fields and says why', (
      tester,
    ) async {
      photoToMealValues = (_) async =>
          throw const ApiException('음식을 알아보지 못했어요. 직접 입력해 주세요.', 422);
      await openPhotoChoice(tester);
      await tester.tap(find.text('사진 찍기'));
      await tester.pumpAndSettle();

      expect(find.text('음식을 알아보지 못했어요. 직접 입력해 주세요.'), findsOneWidget);
      expect(fields(tester).first, '');
    });

    test(
      'analyzeFoodPhoto sends the bytes as multipart under name image',
      () async {
        http.Request? sent;
        apiClient = MockClient((request) async {
          sent = request;
          return http.Response(
            jsonEncode({
              'foodName': '김치찌개',
              'calories': 350,
              'carbs': 30,
              'protein': 15,
              'fat': 18,
            }),
            201,
            headers: {'content-type': 'application/json'},
          );
        });

        final values = await analyzeFoodPhoto(Uint8List.fromList([1, 2, 3]));

        expect(values, ['김치찌개', '350', '30', '15', '18']);
        expect(sent!.method, 'POST');
        expect(sent!.url.path, '/ai/food');
        expect(
          sent!.headers['content-type'],
          startsWith('multipart/form-data'),
        );
        final body = latin1.decode(sent!.bodyBytes).toLowerCase();
        expect(body, contains('name="image"'));
        expect(body, contains('filename="photo.jpg"'));
        // 종류(JPG/PNG)는 서버가 파일 내용으로 판별하므로 Content-Type은 확인하지 않는다.
      },
    );
  });

  testWidgets('popup is not repeated while the streak stays broken', (
    tester,
  ) async {
    await _signIn(tester);
    (await SharedPreferences.getInstance()).setBool(frozenNoticeKey, true);
    await _openHome(tester);
    expect(find.text('물방울이 얼었어요'), findsNothing);
  });

  testWidgets('load failure offers a retry', (tester) async {
    final server = await _signIn(tester);
    server
      ..down = true
      ..streak = {'days': 3, 'recordedToday': false, 'broken': false};
    await _openHome(tester);
    expect(find.text('서버 점검 중이에요'), findsOneWidget);
    expect(find.text('연속 기록을 불러오지 못했어요'), findsOneWidget);

    server.down = false;
    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();
    expect(find.text('연속으로 기록 중'), findsOneWidget);
    expect(find.text('다시 시도'), findsNothing);
  });

  testWidgets('deleting a meal removes every record of that slot', (
    tester,
  ) async {
    final server = await _signIn(tester);
    server.streak = {'days': 1, 'recordedToday': true, 'broken': false};
    for (final id in [1, 2]) {
      server.meals.add({
        'id': id,
        'mealType': '아침',
        'foodName': '죽 $id',
        'calories': 100,
        'carbs': 1.4,
        'protein': 1,
        'fat': 1,
        'recordedDate': _day(todayKst()),
      });
    }
    await _openHome(tester);
    await tester.tap(find.text('기록'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('죽 2'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('식단 삭제'));
    await tester.tap(find.text('식단 삭제'));
    await tester.pumpAndSettle();
    if (find.text('삭제').evaluate().isNotEmpty) {
      await tester.tap(find.text('삭제'));
      await tester.pumpAndSettle();
    }
    expect(server.calls.where((c) => c.startsWith('DELETE')), [
      'DELETE /meals/2',
      'DELETE /meals/1',
    ]);
    expect(find.text('죽 1'), findsNothing);
    expect(find.text('죽 2'), findsNothing);
  });
}
