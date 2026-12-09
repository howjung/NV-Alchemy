import 'package:flutter/foundation.dart';

import 'shop_recs.dart';
import 'user_data.dart';

// 선호 식단 방식(프로필 "AI 추천 설정")을 쇼핑 추천과 기본 카테고리에 반영한다.
// 값은 지금처럼 이 기기(userProfile['food'])에만 저장하고, 추천을 받을 때마다 서버에 함께 보낸다.

/// 추천 API의 diet 값. 완제품 위주 → ready, 밀키트 위주 → mealkit, 그 밖(혼합) → mixed.
String dietParam([String? style]) => switch (style ?? userProfile['food']) {
  '완제품 위주' => 'ready',
  '밀키트 위주' => 'mealkit',
  _ => 'mixed',
};

/// 쇼핑 탭의 기본 카테고리. 밀키트 위주만 밀키트로 열고, 나머지는 전체 상품(null).
/// 완제품(식재료·간식)은 카테고리 하나로 고를 수 없어 추천 순서로만 반영한다.
String? shopDefaultCategory([String? style]) =>
    dietParam(style) == 'mealkit' ? '밀키트' : null;

/// 선호 식단이 바뀔 때마다 늘어난다. 쇼핑 탭이 듣고 기본 카테고리를 다시 맞춘다.
final foodStyleVersion = ValueNotifier<int>(0);

/// 프로필에서 선호 식단을 바꾼 뒤 부른다. 추천은 다음에 볼 때 이 설정으로 다시 계산한다.
void foodStyleChanged() {
  shopRecs.markStale(); // 먼저 표시해야 쇼핑 탭이 알림을 받고 바로 다시 받는다
  foodStyleVersion.value++;
}
