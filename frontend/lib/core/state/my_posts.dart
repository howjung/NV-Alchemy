import 'package:flutter/foundation.dart';

import '../../features/social/presentation/post_detail_screen.dart';
import '../api/auth_api.dart';
import '../api/record_api.dart';
import 'avatars.dart';
import 'moderation.dart';

/// 게시물 하나. 소셜 탭과 프로필의 게시물 관리가 함께 쓴다.
/// 로그인하면 서버에 저장되고, 로그인 전(예시 화면)은 앱 실행 중에만 유지된다.
class MyPost {
  const MyPost({
    required this.id,
    required this.caption,
    required this.meal,
    required this.visibility,
    required this.crew,
    this.time = '방금 전',
    this.crewId,
    this.crewName,
  });

  /// 내 글은 음수(서버 번호의 반대 부호), 남의 서버 글은 1000 + 서버 번호,
  /// Figma 샘플은 0~14라서 서로 겹치지 않는다.
  final int id;
  final String time;

  /// 올릴 때 속해 있던 크루(서버 글만). 크루 피드는 내 크루의 인증 글만 보여 준다.
  final int? crewId;

  /// 크루 인증 글이면 그 크루 이름(서버 글만).
  final String? crewName;

  /// 상세 화면의 시간 줄. 크루 인증 글이면 어느 크루의 인증인지 붙인다.
  String get timeLabel => crewName == null ? time : '$time · $crewName 인증';
  final String caption;
  final String meal;
  final String visibility; // 공개 / 비공개 / 크루만 공개
  final bool crew; // 크루 식단 인증으로 올렸는지

  MyPost copyWith({
    String? caption,
    String? visibility,
    bool? crew,
    String? meal,
  }) => MyPost(
    id: id,
    caption: caption ?? this.caption,
    meal: meal ?? this.meal,
    visibility: visibility ?? this.visibility,
    crew: crew ?? this.crew,
    time: time,
    crewId: crewId,
    crewName: crewName,
  );
}

const meals = ['아침', '점심', '저녁', '간식'];

final myPosts = ValueNotifier<List<MyPost>>([]);

/// 게시물 번호별 사진. 로그인 전에 올린 글과, 서버에서 한 번 받은 사진을 기억한다.
final postPhotos = <int, Uint8List>{};

/// 서버에 사진이 있는 게시물 번호.
final photoPosts = <int>{};

/// 서버에서 받은 남의 공개 글. 로그인 전에는 비어 있다.
final otherPosts = ValueNotifier<List<MyPost>>([]);

/// 남의 서버 글 번호의 시작. 내 글(음수), 샘플(0~14)과 겹치지 않는다.
const otherBase = 1000;

/// 게시물 번호에 해당하는 서버 번호. 로그인 전이거나 샘플이면 null.
int? serverIdOf(int post) {
  if (!signedIn) return null;
  if (post < 0) return -post;
  return post >= otherBase ? post - otherBase : null;
}

/// '방금 전'·'N분 전'·'N시간 전'·'M월 D일'(한국 시간).
String relativeTime(DateTime at) {
  final kst = at.toUtc().add(const Duration(hours: 9));
  final diff = DateTime.now()
      .toUtc()
      .add(const Duration(hours: 9))
      .difference(kst);
  if (diff.inMinutes < 1) return '방금 전';
  if (diff.inHours < 1) return '${diff.inMinutes}분 전';
  if (diff.inDays < 1) return '${diff.inHours}시간 전';
  return '${kst.month}월 ${kst.day}일';
}

/// 내 크루의 인증 글(내 글 + 크루원 글). 전체 피드는 최근 100개만이라 크루 글이 밀려나서 따로 받는다.
final crewPosts = ValueNotifier<List<MyPost>>([]);

/// 서버 글 하나를 앱 글로 옮기고, 작성자·사진·좋아요 상태를 기억한다.
MyPost postFromServer(ServerPost r) {
  final id = r.mine ? -r.id : otherBase + r.id;
  // shortcut: 지워진 글의 번호가 남아도 사진을 받을 때만 쓰여서 무해
  if (r.hasPhoto) photoPosts.add(id);
  if (!r.mine) serverAuthors[id] = r.author;
  postAuthorIds[id] = r.userId;
  if (r.authorHasPhoto) photoUsers.add(r.userId);
  postStore.seed(
    id,
    likes: r.likes,
    liked: r.liked,
    commentCount: r.commentCount,
  );
  return MyPost(
    id: id,
    caption: r.caption,
    meal: r.meal,
    visibility: r.visibility,
    crew: r.crew,
    time: relativeTime(r.createdAt),
    crewId: r.crewId,
    crewName: r.crewName,
  );
}

/// 서버의 게시물을 받아 내 글·남의 글·좋아요 상태를 맞춘다.
Future<void> loadPosts() async {
  final rows = await fetchPosts();
  myPosts.value = [
    for (final r in rows)
      if (r.mine) postFromServer(r),
  ];
  otherPosts.value = [
    for (final r in rows)
      if (!r.mine) postFromServer(r),
  ];
}

Future<void> loadCrewPosts() async {
  final rows = await fetchPosts('/posts/crew');
  crewPosts.value = [for (final r in rows) postFromServer(r)];
}

/// 크루에 가입했는지(또는 크루장인지). "크루만 공개" 선택 가능 여부에 쓴다.
final inCrew = ValueNotifier<bool>(false);

var _nextId = -1;

/// 로그인하면 서버에 먼저 저장하고(실패하면 [ApiException]), 아니면 앱 안에만 둔다.
Future<void> addMyPost({
  required String caption,
  required String meal,
  required String visibility,
  required bool crew,
  Uint8List? photo,
}) async {
  final serverId = signedIn
      ? await createPostRecord(
          caption: caption,
          meal: meal,
          visibility: visibility,
          crew: crew,
        )
      : null;
  if (serverId != null && photo != null) {
    try {
      await uploadPostPhoto(serverId, photo);
    } catch (_) {
      // 사진 없이 올라간 글이 남지 않게 지운다
      deletePostRecord(serverId).catchError((_) {});
      throw const ApiException('사진을 올리지 못했어요. 다시 시도해 주세요.');
    }
  }
  final id = serverId == null ? _nextId-- : -serverId;
  if (photo != null) {
    postPhotos[id] = photo;
    if (serverId != null) photoPosts.add(id);
  }
  myPosts.value = [
    MyPost(
      id: id,
      caption: caption,
      meal: meal,
      visibility: visibility,
      crew: crew,
    ),
    ...myPosts.value,
  ];
  // 서버가 정한 크루 번호를 받아 온다(크루 피드가 쓴다)
  if (serverId != null) {
    loadPosts().catchError((_) {});
    loadCrewPosts().catchError((_) {});
  }
}

// 화면은 바로 바꾸고 서버 저장은 뒤에서 한다. 실패하면 서버 값으로 되돌린다.
void _syncOrReload(Future<void> Function() save) =>
    save().catchError((_) => loadPosts().catchError((_) {}));

void updateMyPost(int id, {String? caption, String? visibility, String? meal}) {
  myPosts.value = [
    for (final p in myPosts.value)
      p.id == id
          ? p.copyWith(caption: caption, visibility: visibility, meal: meal)
          : p,
  ];
  final serverId = serverIdOf(id);
  if (serverId != null) {
    _syncOrReload(
      () => updatePostRecord(
        serverId,
        caption: caption,
        visibility: visibility,
        meal: meal,
      ),
    );
  }
}

void deleteMyPost(int id) {
  postPhotos.remove(id);
  photoPosts.remove(id);
  myPosts.value = [
    for (final p in myPosts.value)
      if (p.id != id) p,
  ];
  final serverId = serverIdOf(id);
  if (serverId != null) _syncOrReload(() => deletePostRecord(serverId));
}

/// 크루를 떠나거나 삭제하면 크루 인증 글은 크루와의 연결이 끊긴다.
/// "크루만 공개" 글은 볼 사람이 없으므로 비공개로 바꾼다.
void detachCrewPosts() {
  for (final p in myPosts.value.where(
    (p) => p.crew && p.visibility == '크루만 공개',
  )) {
    final serverId = serverIdOf(p.id);
    if (serverId != null) {
      _syncOrReload(() => updatePostRecord(serverId, visibility: '비공개'));
    }
  }
  myPosts.value = [
    for (final p in myPosts.value)
      p.crew
          ? p.copyWith(
              crew: false,
              visibility: p.visibility == '크루만 공개' ? '비공개' : p.visibility,
            )
          : p,
  ];
}

void resetMyPosts() {
  myPosts.value = [];
  otherPosts.value = [];
  crewPosts.value = [];
  postPhotos.clear();
  photoPosts.clear();
  inCrew.value = false;
  _nextId = -1;
}
