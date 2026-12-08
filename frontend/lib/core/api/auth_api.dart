import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../state/avatars.dart';
import '../state/input_rules.dart';
import '../state/shop_cart.dart';
import '../state/user_data.dart';

// 서버 주소. 바꿀 때: flutter run --dart-define=API_URL=http://주소:3000
const _baseUrl = String.fromEnvironment(
  'API_URL',
  defaultValue: 'http://localhost:3000',
);
// shortcut: 토큰을 평문 저장소에 둔다. 출시 전에 flutter_secure_storage로 교체
const tokenKey = 'access_token';
// 연속 기록이 끊겼다는 안내를 이미 보여 줬는지
const frozenNoticeKey = 'frozen_notice_shown';

/// 로그인한 상태인지. 아니면(개발자 지름길) 화면은 예시 값을 보여 준다.
// shortcut: 앱을 다시 켜면 로그인 화면부터라 메모리에만 둔다. 자동 로그인을 넣으면 토큰으로 판단
var signedIn = false;

/// 가입 화면에서 온보딩으로 넘기는 계정 정보.
typedef Account = ({String email, String password});

/// 화면에 그대로 보여줄 수 있는 오류.
class ApiException implements Exception {
  const ApiException(this.message, [this.status]);
  final String message;
  final int? status; // 서버에 닿지 못하면 null
}

@visibleForTesting
http.Client apiClient = http.Client();

// 가입은 됐는데 내 정보 저장이 실패했거나 뒤로 갔다 온 경우, 다시 가입하지 않는다.
Account? _signedUp;

/// 사진처럼 JSON이 아닌 응답의 바이트. 실패하면 null.
Future<Uint8List?> getBytes(String path) async {
  final token = (await SharedPreferences.getInstance()).getString(tokenKey);
  try {
    final response = await apiClient
        .get(
          Uri.parse('$_baseUrl$path'),
          headers: {if (token != null) 'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 70));
    return response.statusCode == 200 ? response.bodyBytes : null;
  } catch (_) {
    return null;
  }
}

/// 서버 요청. 성공하면 응답(JSON의 객체나 목록)을 돌려주고, 실패하면 [ApiException].
Future<dynamic> send(
  String method,
  String path, [
  Map<String, Object?>? body,
  http.MultipartFile? file,
]) async {
  final token = (await SharedPreferences.getInstance()).getString(tokenKey);
  final uri = Uri.parse('$_baseUrl$path');
  final http.BaseRequest request;
  if (file != null) {
    request = http.MultipartRequest(method, uri)..files.add(file);
  } else {
    final json = http.Request(method, uri);
    if (body != null) {
      json.headers['Content-Type'] = 'application/json';
      json.body = jsonEncode(body);
    }
    request = json;
  }
  if (token != null) request.headers['Authorization'] = 'Bearer $token';
  final int status;
  final Object? data;
  try {
    final response = await apiClient
        .send(request)
        .then(http.Response.fromStream)
        // 무료 서버가 잠들어 있으면 깨어나는 데 1분쯤 걸린다.
        .timeout(const Duration(seconds: 70));
    status = response.statusCode;
    data = jsonDecode(utf8.decode(response.bodyBytes));
  } catch (_) {
    throw const ApiException('서버에 연결할 수 없어요.');
  }
  if (status < 400 && data != null) return data;
  // 입력 검사 오류는 message가 목록으로 온다.
  final message = data is Map ? data['message'] : null;
  throw ApiException(switch (message) {
    final String text => text,
    [final String first, ...] => first,
    _ => '요청을 처리하지 못했어요.',
  }, status);
}

Future<void> _saveToken(dynamic response) async {
  await (await SharedPreferences.getInstance()).setString(
    tokenKey,
    response['accessToken'] as String,
  );
  signedIn = true;
}

/// 서버의 내 정보를 앱에서 쓰는 형식으로 옮긴다. 서버에 없는 값은 그대로 둔다.
Future<void> _applyUser(Map<String, dynamic> user) async {
  final birth = DateTime.tryParse(user['birthDate'] as String? ?? '');
  myUserId = user['id'] as int?;
  if (user['hasPhoto'] == true && myUserId != null) photoUsers.add(myUserId!);
  userProfile['email'] = user['email'] as String;
  userProfile['name'] = user['nickname'] as String;
  if (user['phone'] case final String phone) userProfile['phone'] = phone;
  if (user['gender'] case final String gender) {
    userProfile['gender'] = '$gender성';
  }
  if (birth != null) userProfile['age'] = '${ageOf(birth)}';
  if (user['heightCm'] case final num height) {
    userProfile['height'] = numText(height.toDouble());
  }
  if (user['targetWeight'] case final num goal) {
    userProfile['goal'] = numText(goal.toDouble());
  }
  // 목표 칼로리를 한 번도 저장하지 않았으면 null이고, 그때는 기기 값(권장값)을 쓴다
  if (user['dailyCalorieGoal'] case final int goal) {
    userProfile['calories'] = '$goal';
  }
  // 알림 설정 0: 식단 기록, 1: 크루 활동, 2: 배송(주문·배송 알림). 서버가 알림함에서 거른다
  if (user['alertMeal'] case final bool on) userAlerts[0] = on;
  if (user['alertCrew'] case final bool on) userAlerts[1] = on;
  if (user['alertShop'] case final bool on) userAlerts[2] = on;
  await saveUserData();
}

Future<void> login(Account account) async {
  await _saveToken(
    await send('POST', '/auth/login', {
      'email': account.email,
      'password': account.password,
    }),
  );
  await _applyUser(await send('GET', '/users/me'));
}

/// 가입한 뒤 온보딩에서 받은 프로필을 저장한다.
Future<void> signUp(
  Account account, {
  required String nickname,
  required bool male,
  required DateTime birthday,
  String? phone,
}) async {
  if (_signedUp != account) {
    await _saveToken(
      await send('POST', '/auth/signup', {
        'email': account.email,
        'password': account.password,
        'nickname': nickname,
      }),
    );
    _signedUp = account;
  }
  await _applyUser(
    await send('PATCH', '/users/me', {
      'nickname': nickname,
      'gender': male ? '남' : '여',
      'birthDate': birthday.toIso8601String().substring(0, 10),
      'phone': ?phone,
    }),
  );
  // 기본 배송지는 학교(제안값). 받는 분·연락처는 가입한 사람 정보로 채운다
  if (userAddresses.isEmpty) {
    userAddresses.add([
      '학교',
      nickname,
      phone ?? '',
      '경기도 성남시 중원구 광명로 377',
      '신구대학교',
    ]);
    await saveUserData();
  }
}

/// 앱을 다시 켜거나 웹을 새로고침했을 때 저장된 토큰으로 로그인 상태를 되살린다.
/// 토큰이 없거나 만료됐으면 false(만료된 토큰은 지운다). 서버에 못 닿으면 false지만 토큰은 남긴다.
Future<bool> restoreSession() async {
  final prefs = await SharedPreferences.getInstance();
  if (prefs.getString(tokenKey) == null) return false;
  try {
    final user = await send('GET', '/users/me');
    signedIn = true;
    await _applyUser(user as Map<String, dynamic>);
    return true;
  } on ApiException catch (e) {
    if (e.status == 401) await logout();
    return false;
  }
}

Future<void> logout() async {
  _signedUp = null;
  resetAvatars();
  shopCart.clear(); // 다음 사용자에게 장바구니 배지가 남지 않게
  signedIn = false;
  final prefs = await SharedPreferences.getInstance();
  await prefs.remove(tokenKey);
  await prefs.remove(frozenNoticeKey);
}

/// 내 정보 수정. 바꿀 항목만 보낸다.
Future<void> updateProfile(Map<String, Object> changes) async =>
    send('PATCH', '/users/me', changes);

/// 비밀번호 찾기 1단계: 가입한 이메일이면 서버가 6자리 코드를 메일로 보낸다.
Future<void> requestPasswordReset(String email) async =>
    send('POST', '/auth/password-reset', {'email': email});

/// 비밀번호 찾기 2단계: 코드가 맞으면 새 비밀번호로 바뀐다. 틀리면 [ApiException].
Future<void> confirmPasswordReset(String email, String code, String next) async =>
    send('POST', '/auth/password-reset/confirm', {
      'email': email,
      'code': code,
      'newPassword': next,
    });

/// 고객센터 1:1 문의 접수.
Future<void> sendInquiry(String content) async =>
    send('POST', '/inquiries', {'content': content});

/// 비밀번호 변경. 현재 비밀번호가 틀리면 [ApiException].
Future<void> changePassword(String current, String next) async => send(
  'PATCH',
  '/users/me/password',
  {'currentPassword': current, 'newPassword': next},
);

/// 서버 계정을 삭제한다. 실패하면 예외를 던지고 토큰을 남긴다.
/// 서버가 [password]로 본인 확인을 한 뒤 지운다.
Future<void> deleteAccount(String password) async {
  // 로그인 없이 들어온 경우(개발용 지름길)에는 지울 서버 계정이 없다.
  if ((await SharedPreferences.getInstance()).getString(tokenKey) == null) {
    return;
  }
  await send('DELETE', '/users/me', {'password': password});
  await logout();
}
