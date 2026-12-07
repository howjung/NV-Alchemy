import 'package:flutter/foundation.dart';

/// 로그인한 나의 서버 번호(GET /users/me). 로그인 전이면 null.
int? myUserId;

/// 프로필 사진이 있는 사용자 번호. 서버 응답의 hasPhoto를 받을 때마다 채운다.
final photoUsers = <int>{};

/// 한 번 받은 프로필 사진(사용자 번호별).
final avatarPhotos = <int, Uint8List>{};

/// 프로필 사진이 바뀌면 1씩 커진다. 아바타가 이 값을 듣고 다시 그린다.
final avatarVersion = ValueNotifier<int>(0);

/// 게시물 번호 → 글쓴이 서버 번호(작성자를 눌러 프로필로 갈 때 쓴다).
final postAuthorIds = <int, int>{};

/// 로그아웃·다른 계정 가입 때 비운다.
void resetAvatars() {
  myUserId = null;
  photoUsers.clear();
  avatarPhotos.clear();
  postAuthorIds.clear();
}
