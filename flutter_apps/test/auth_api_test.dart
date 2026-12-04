import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:capstone/core/api/auth_api.dart';
import 'package:capstone/core/state/user_data.dart';

http.Response _json(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status);

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    resetUserData();
    await logout();
  });

  Future<String?> token() async =>
      (await SharedPreferences.getInstance()).getString(tokenKey);

  test(
    'sign up saves token, converts values, does not sign up twice',
    () async {
      final calls = <String>[];
      var failPatch = true;
      apiClient = MockClient((request) async {
        calls.add('${request.method} ${request.url.path}');
        if (request.method == 'POST') return _json({'accessToken': 't'}, 201);
        expect(request.headers['Authorization'], 'Bearer t');
        expect(jsonDecode(request.body)['gender'], '여');
        expect(jsonDecode(request.body)['birthDate'], '2001-03-05');
        if (failPatch) return _json({'message': '실패'}, 500);
        return _json({'email': 'a@b.com', 'nickname': '테스터', 'gender': '여'});
      });
      Future<void> run() => signUp(
        (email: 'a@b.com', password: 'abcd1234'),
        nickname: '테스터',
        male: false,
        birthday: DateTime(2001, 3, 5),
      );
      await expectLater(run(), throwsA(isA<ApiException>()));
      failPatch = false;
      await run();
      expect(calls, [
        'POST /auth/signup',
        'PATCH /users/me',
        'PATCH /users/me',
      ]);
      expect(await token(), 't');
      expect(userProfile['gender'], '여성');
      expect(userProfile['email'], 'a@b.com');
      // 기본 배송지는 학교, 받는 분은 가입한 닉네임
      expect(userAddresses, [
        ['학교', '테스터', '', '경기도 성남시 중원구 광명로 377', '신구대학교'],
      ]);
    },
  );

  test('server messages are shown, list or text', () async {
    for (final message in [
      '틀렸어요',
      ['틀렸어요', '둘째'],
    ]) {
      apiClient = MockClient((_) async => _json({'message': message}, 400));
      await expectLater(
        login((email: 'a@b.com', password: 'x')),
        throwsA(
          isA<ApiException>().having((e) => e.message, 'message', '틀렸어요'),
        ),
      );
    }
    expect(await token(), isNull);
  });

  test('login reads alert settings from the server', () async {
    apiClient = MockClient((request) async {
      if (request.url.path == '/auth/login') return _json({'accessToken': 't'});
      return _json({
        'email': 'a@b.com',
        'nickname': '테스터',
        'alertMeal': false,
        'alertCrew': true,
        'dailyCalorieGoal': 1800,
      });
    });
    await login((email: 'a@b.com', password: 'abcd1234'));
    expect(userAlerts.take(2), [false, true]);
    expect(userProfile['calories'], '1800');
  });

  test('password change sends current and new password', () async {
    late Map<String, dynamic> body;
    apiClient = MockClient((request) async {
      expect(
        '${request.method} ${request.url.path}',
        'PATCH /users/me/password',
      );
      body = jsonDecode(request.body) as Map<String, dynamic>;
      return _json({});
    });
    await changePassword('old12345', 'new12345');
    expect(body, {'currentPassword': 'old12345', 'newPassword': 'new12345'});
  });

  test('failed account deletion keeps the token', () async {
    SharedPreferences.setMockInitialValues({tokenKey: 't'});
    apiClient = MockClient((_) async => throw http.ClientException('down'));
    await expectLater(deleteAccount('abcd1234'), throwsA(isA<ApiException>()));
    expect(await token(), 't');
    apiClient = MockClient((_) async => _json({'deleted': true}));
    await deleteAccount('abcd1234');
    expect(await token(), isNull);
  });

  test('restoreSession: 토큰으로 로그인 복구, 401이면 토큰 삭제, 서버 불통이면 유지', () async {
    expect(await restoreSession(), isFalse); // 토큰 없음

    SharedPreferences.setMockInitialValues({tokenKey: 't'});
    apiClient = MockClient(
      (_) async => _json({'id': 3, 'email': 'a@b.com', 'nickname': '복구'}),
    );
    expect(await restoreSession(), isTrue);
    expect(signedIn, isTrue);
    expect(userProfile['name'], '복구');

    signedIn = false;
    apiClient = MockClient((_) async => throw Exception('offline'));
    expect(await restoreSession(), isFalse);
    expect(await token(), 't');

    apiClient = MockClient((_) async => _json({'message': '만료'}, 401));
    expect(await restoreSession(), isFalse);
    expect(await token(), isNull);
  });

  test('sendInquiry posts the content', () async {
    SharedPreferences.setMockInitialValues({tokenKey: 't'});
    Object? body;
    apiClient = MockClient((request) async {
      expect(request.url.path, '/inquiries');
      body = jsonDecode(request.body);
      return _json({'id': 1}, 201);
    });
    await sendInquiry('문의합니다');
    expect(body, {'content': '문의합니다'});
  });
}
