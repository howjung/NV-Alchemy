import 'dart:convert';
import 'dart:typed_data';

import 'package:capstone/core/api/auth_api.dart';
import 'package:capstone/core/state/user_data.dart';
import 'package:capstone/features/social/presentation/crew_preview_screen.dart';
import 'package:capstone/features/social/presentation/post_detail_screen.dart';
import 'package:capstone/features/social/presentation/social_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

// 시연 품질: 피드 새로고침 실패 안내, 크루 미리보기 사진을 한 번만 받기.

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

// 1×1 PNG
final _png = Uint8List.fromList(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
  ),
);

void main() {
  late List<http.Request> requests;
  late bool postsFail;

  setUp(() {
    SharedPreferences.setMockInitialValues({'access_token': 't'});
    resetUserData();
    resetPostStore();
    signedIn = true;
    requests = [];
    postsFail = false;
    apiClient = MockClient((request) async {
      requests.add(request);
      final path = request.url.path;
      if (path == '/posts') {
        return postsFail ? _json({'message': '오류'}, 500) : _json([]);
      }
      if (path == '/crews/1') {
        return _json({
          'name': '아침 샐러드 크루',
          'goal': '',
          'intro': '',
          'members': 3,
          'maxMembers': 10,
          'leader': '김민지',
          'streak': 2,
          'photoPostIds': [5, 6],
        });
      }
      if (path.startsWith('/posts/') && path.endsWith('/photo')) {
        return http.Response.bytes(_png, 200);
      }
      if (path == '/crews' || path == '/crews/me/applications') {
        return _json([]);
      }
      return _json({'message': 'not found'}, 404);
    });
  });

  tearDown(() => signedIn = false);

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: home));
    await tester.pumpAndSettle();
  }

  int photoCalls() => requests
      .where(
        (r) =>
            r.url.path.startsWith('/posts/') && r.url.path.endsWith('/photo'),
      )
      .length;

  testWidgets('피드를 당겨서 새로고침하다 실패하면 "불러오지 못했어요" 알림', (tester) async {
    await pump(
      tester,
      const Scaffold(body: SocialTab(initialView: SocialView.feed)),
    );
    postsFail = true;
    // 글이 없으면 빈 화면 안내가 보인다(당겨서 새로고침은 그대로)
    await tester.drag(find.text('아직 게시물이 없어요'), const Offset(0, 500));
    await tester.pump(); // 당겨서 새로고침 시작
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(requests.where((r) => r.url.path == '/posts'), hasLength(1));
    expect(find.text('불러오지 못했어요'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5)); // 알림이 사라지게
  });

  testWidgets('피드 새로고침이 성공하면 알림이 없다', (tester) async {
    await pump(
      tester,
      const Scaffold(body: SocialTab(initialView: SocialView.feed)),
    );
    // 글이 없으면 빈 화면 안내가 보인다(당겨서 새로고침은 그대로)
    await tester.drag(find.text('아직 게시물이 없어요'), const Offset(0, 500));
    await tester.pump(); // 당겨서 새로고침 시작
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(requests.where((r) => r.url.path == '/posts'), hasLength(1));
    expect(find.text('불러오지 못했어요'), findsNothing);
  });

  testWidgets('크루 미리보기: 화면을 다시 그리거나 다시 열어도 사진은 한 번씩만 받는다', (tester) async {
    late StateSetter rebuild;
    var tick = 0;
    await pump(
      tester,
      StatefulBuilder(
        builder: (context, setState) {
          rebuild = setState;
          return Column(
            children: [
              Text('tick $tick'),
              const Expanded(
                child: CrewPreviewScreen(crewId: 1, action: '가입 신청'),
              ),
            ],
          );
        },
      ),
    );
    expect(photoCalls(), 2); // 사진 2장

    for (var i = 0; i < 3; i++) {
      rebuild(() => tick++);
      await tester.pumpAndSettle();
    }
    expect(find.text('tick 3'), findsOneWidget);
    expect(photoCalls(), 2);

    // 화면을 닫았다 다시 열어도 받은 사진을 다시 쓴다
    await tester.pumpWidget(const SizedBox());
    await pump(tester, const CrewPreviewScreen(crewId: 1, action: '가입 신청'));
    expect(photoCalls(), 2);
  });
}
