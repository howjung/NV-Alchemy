import 'package:flutter/foundation.dart';

/// 소셜 탭 밖에서 크루 인증 글을 올리면 늘린다(식단 저장 뒤 [크루에 인증하기]).
/// 소셜 탭이 듣고 내 크루(연속 인증 수·이번 주 리워드·오늘 인증·인증 글)를 서버에서 다시 받는다.
final crewRefresh = ValueNotifier<int>(0);

void requestCrewRefresh() => crewRefresh.value++;
