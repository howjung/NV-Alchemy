import 'dart:convert';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

import 'moderation.dart';
import 'my_posts.dart';

// 서버 연동 전, 프로필과 쇼핑이 함께 쓰는 사용자 데이터. 기기에 저장해 앱을 다시 켜도 유지한다.
// 배송지는 [이름, 받는 분, 연락처, 주소, 상세 주소] 순서다. 처음에는 비어 있고 사용자가 직접 등록한다.
// 예전 버전이 넣어 두던 예시 배송지·카드. 기기에 저장돼 있으면 불러올 때 지운다
const _oldSeedAddress = [
  '집',
  '홍길동',
  '010-1234-5678',
  '서울특별시 강남구 테헤란로 123',
  '101동 1001호',
];
const _oldSeedCard = '신한카드 ···· 1234';
const _seedProfile = {
  'name': '홍길동',
  'gender': '남성',
  'age': '25',
  'height': '175',
  'weight': '74',
  'startWeight': '77.3',
  'goal': '68',
  'calories': '2442',
  'activity': '보통 활동',
  'food': '혼합', // 선호 식단을 고르기 전 기본값(제안값)
};
const _key = 'user_data_v1';

final userAddresses = <List<String>>[];
final userCards = <String>[];
final userProfile = Map<String, String>.of(_seedProfile);

/// 소수점이 없으면 정수로 적는다(74.0 → 74).
String numText(double v) => v % 1 == 0 ? v.toInt().toString() : v.toString();

final userAlerts = [true, true, true];

/// 날짜별 식단 기록(끼니 → [음식명, 칼로리, 탄, 단, 지]). 홈이 채우고, 게시물 작성이 오늘 기록을 불러올 때 읽는다.
final recordedMeals =
    <DateTime, Map<String, ({String type, List<String> values})>>{};

/// [보강·하우정] 식단 사진(날짜·끼니별). 시트에서 고른 사진은 저장할 때 서버에 올리고,
/// 크루 인증의 [불러오기]가 사진이 있는 식단 번호로 받아 온다.
final mealPhotoDrafts = <(DateTime, String), Uint8List>{};
final mealPhotoIds = <(DateTime, String), int>{};
final mealPhotoCache = <(DateTime, String), Uint8List>{};

/// 처음 상태로 되돌린다(테스트·로그아웃에서 쓴다).
void resetUserData() {
  recordedMeals.clear();
  mealPhotoDrafts.clear();
  mealPhotoIds.clear();
  mealPhotoCache.clear();
  userAddresses.clear();
  userCards.clear();
  userProfile
    ..clear()
    ..addAll(_seedProfile);
  userAlerts
    ..clear()
    ..addAll([true, true, true]);
  resetMyPosts();
  resetModeration();
}

/// 앱 시작 때 저장된 값을 읽는다. 저장소를 못 쓰면 처음 값으로 시작한다.
Future<void> loadUserData() async {
  try {
    final raw = (await SharedPreferences.getInstance()).getString(_key);
    if (raw == null) return;
    final data = jsonDecode(raw) as Map<String, dynamic>;
    userAddresses
      ..clear()
      ..addAll([
        for (final a in data['addresses'] as List) List<String>.from(a as List),
      ])
      ..removeWhere((a) => a.join() == _oldSeedAddress.join());
    userCards
      ..clear()
      ..addAll(List<String>.from(data['cards'] as List))
      ..remove(_oldSeedCard);
    userProfile.addAll(Map<String, String>.from(data['profile'] as Map));
    userAlerts
      ..clear()
      ..addAll(List<bool>.from(data['alerts'] as List));
  } catch (_) {
    resetUserData();
  }
}

/// 값이 바뀐 뒤 부른다. 실패해도 화면 동작에는 영향이 없다.
Future<void> saveUserData() async {
  try {
    await (await SharedPreferences.getInstance()).setString(
      _key,
      jsonEncode({
        'addresses': userAddresses,
        'cards': userCards,
        'profile': userProfile,
        'alerts': userAlerts,
      }),
    );
  } catch (_) {}
}
