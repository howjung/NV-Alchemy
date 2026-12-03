import '../state/avatars.dart';
import 'auth_api.dart';

// 크루의 서버 요청.

typedef ServerCrew = ({
  int id,
  String name,
  String goal,
  String intro,
  int maxMembers,
  int members,
  String? status, // 탐색 목록에서만: JOINED(가입 완료)·PENDING(신청 대기)·null
});

/// 내 크루와 역할(LEADER·MEMBER). 크루가 없으면 crew가 null이고, 신청 중이면 applied에 그 크루가 온다.
typedef MyCrew = ({
  ServerCrew? crew,
  String? role,
  ({int id, String name})? applied,
  int streak, // 크루와 함께 연속 N일(가입 멤버 2명 이상일 때만 센다)
  List<int> certifiedToday, // 오늘 크루 인증한 크루원 userId
  int weekReward, // 이번 주 받은 크루 리워드(최대 300P)
});

typedef CrewMember = ({
  int userId,
  String nickname,
  String role,
  bool mine,
  bool hasPhoto,
});

typedef Applicant = ({int userId, String nickname});

ServerCrew _crew(Map<String, dynamic> row) => (
  id: row['id'] as int,
  name: row['name'] as String,
  goal: row['goal'] as String,
  intro: row['intro'] as String? ?? '',
  maxMembers: row['maxMembers'] as int,
  members: row['members'] as int,
  status: row['status'] as String?,
);

Future<List<ServerCrew>> fetchCrews([String query = '']) async => [
  for (final row in await send(
    'GET',
    '/crews?q=${Uri.encodeQueryComponent(query)}',
  ) as List)
    _crew(row as Map<String, dynamic>),
];

Future<MyCrew> fetchMyCrew() async {
  final data = await send('GET', '/crews/me');
  final crew = data['crew'] as Map<String, dynamic>?;
  final applied = data['applied'] as Map<String, dynamic>?;
  return (
    crew: crew == null ? null : _crew(crew),
    role: data['role'] as String?,
    applied: applied == null
        ? null
        : (id: applied['id'] as int, name: applied['name'] as String),
    streak: data['streak'] as int? ?? 0,
    certifiedToday: [
      for (final id in data['certifiedToday'] as List? ?? const []) id as int,
    ],
    weekReward: data['weekReward'] as int? ?? 0,
  );
}

/// 크루 정보 수정(크루장만).
Future<void> updateCrewRecord({
  required String name,
  required String goal,
  required String intro,
  required int maxMembers,
}) async => send('PATCH', '/crews/me', {
  'name': name,
  'goal': goal,
  'intro': intro,
  'maxMembers': maxMembers,
});

Future<void> createCrewRecord({
  required String name,
  required String goal,
  required String intro,
  required int maxMembers,
}) async => send('POST', '/crews', {
  'name': name,
  'goal': goal,
  'intro': intro,
  'maxMembers': maxMembers,
});

Future<void> applyCrewRecord(int id) async => send('POST', '/crews/$id/apply');

Future<void> cancelApplyRecord() async =>
    send('DELETE', '/crews/me/application');

Future<void> deleteCrewRecord() async => send('DELETE', '/crews/me');

Future<void> leaveCrewRecord() async => send('DELETE', '/crews/me/membership');

Future<List<CrewMember>> fetchMembers() async {
  final rows = [
    for (final row in await send('GET', '/crews/me/members') as List)
      (
        userId: row['userId'] as int,
        nickname: row['nickname'] as String,
        role: row['role'] as String,
        mine: row['mine'] as bool,
        hasPhoto: row['hasPhoto'] as bool? ?? false,
      ),
  ];
  photoUsers.addAll([
    for (final m in rows)
      if (m.hasPhoto) m.userId,
  ]);
  return rows;
}

Future<void> kickMember(int userId) async =>
    send('DELETE', '/crews/me/members/$userId');

Future<List<Applicant>> fetchApplicants() async => [
  for (final row in await send('GET', '/crews/me/applicants') as List)
    (userId: row['userId'] as int, nickname: row['nickname'] as String),
];

Future<void> acceptApplicant(int userId) async =>
    send('POST', '/crews/me/applicants/$userId/accept');

Future<void> rejectApplicant(int userId) async =>
    send('DELETE', '/crews/me/applicants/$userId');

/// 가입 전 크루 미리보기. photoPostIds는 최근 공개 인증 글(사진은 `/posts/:id/photo`).
typedef CrewPreview = ({
  String name,
  String goal,
  String intro,
  int members,
  int maxMembers,
  String? leader,
  int streak,
  List<int> photoPostIds,
});

Future<CrewPreview> fetchCrewPreview(int id) async {
  final row = await send('GET', '/crews/$id') as Map<String, dynamic>;
  return (
    name: row['name'] as String,
    goal: row['goal'] as String? ?? '',
    intro: row['intro'] as String? ?? '',
    members: row['members'] as int,
    maxMembers: row['maxMembers'] as int,
    leader: row['leader'] as String?,
    streak: row['streak'] as int? ?? 0,
    photoPostIds: [for (final id in row['photoPostIds'] as List) id as int],
  );
}
