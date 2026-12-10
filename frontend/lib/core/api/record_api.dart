import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../features/home/presentation/home_meal_sheet.dart';
import '../state/body_metrics.dart';
import 'auth_api.dart';

// 식단·체중·연속 기록·공지의 서버 요청.

typedef Streak = ({
  int days,
  bool recordedToday,
  bool broken,
  int missedDays,
  int? nextMilestone,
});

/// 날짜와 끼니. 앱은 끼니마다 하나를 보여 준다.
typedef MealSlot = (DateTime, String);

typedef Records = ({
  Map<DateTime, Map<String, HomeMeal>> meals,
  Map<MealSlot, List<int>> mealIds,
  Map<MealSlot, int> photoIds, // 사진이 있는 식단 번호(끼니마다 마지막 것)
  Map<DateTime, double> weights,
});

typedef Notice = (String title, String date, String body);

/// 오늘(한국 시간) 날짜. 서버가 식단 날짜를 이 기준으로 검사한다.
DateTime todayKst([DateTime? now]) {
  final korea = (now ?? DateTime.now()).toUtc().add(const Duration(hours: 9));
  return DateTime(korea.year, korea.month, korea.day);
}

String _day(DateTime date) => date.toIso8601String().substring(0, 10);

String _whole(Object? value) => ((value as num?) ?? 0).round().toString();

Map<String, Object> _mealBody(HomeMeal meal) => {
  'mealType': meal.type,
  'foodName': meal.values[0],
  'calories': int.tryParse(meal.values[1]) ?? 0,
  'carbs': int.tryParse(meal.values[2]) ?? 0,
  'protein': int.tryParse(meal.values[3]) ?? 0,
  'fat': int.tryParse(meal.values[4]) ?? 0,
};

Future<Records> fetchRecords() async {
  final mealRows = await send('GET', '/meals') as List;
  final weightRows = await send('GET', '/weights') as List;
  final meals = <DateTime, Map<String, HomeMeal>>{};
  final mealIds = <MealSlot, List<int>>{};
  final photoIds = <MealSlot, int>{};
  // 서버는 날짜·번호 순서로 주므로 같은 끼니가 여러 개면 마지막 것을 보여 준다.
  for (final row in mealRows) {
    final date = DateTime.parse(row['recordedDate'] as String);
    final type = row['mealType'] as String;
    (meals[date] ??= {})[type] = (
      type: type,
      values: [
        row['foodName'] as String,
        _whole(row['calories']),
        _whole(row['carbs']),
        _whole(row['protein']),
        _whole(row['fat']),
      ],
    );
    (mealIds[(date, type)] ??= []).add(row['id'] as int);
    if (row['hasPhoto'] == true) photoIds[(date, type)] = row['id'] as int;
  }
  return (
    meals: meals,
    mealIds: mealIds,
    photoIds: photoIds,
    weights: {
      for (final row in weightRows)
        DateTime.parse(row['recordedDate'] as String): (row['weight'] as num)
            .toDouble(),
    },
  );
}

/// 만든 식단의 서버 번호를 돌려준다.
Future<int> createMealRecord(DateTime date, HomeMeal meal) async {
  final row = await send('POST', '/meals', {
    ..._mealBody(meal),
    'recordedDate': _day(date),
  });
  return row['id'] as int;
}

Future<void> updateMealRecord(int id, HomeMeal meal) async =>
    send('PATCH', '/meals/$id', _mealBody(meal));

Future<void> deleteMealRecord(int id) async => send('DELETE', '/meals/$id');

/// [보강·하우정] 식단 사진 올리기(5MB 넘으면 서버가 413).
Future<void> uploadMealPhoto(int id, Uint8List bytes) async => send(
  'PUT',
  '/meals/$id/photo',
  null,
  http.MultipartFile.fromBytes('image', bytes, filename: 'photo.jpg'),
);

/// 같은 날 다시 저장하면 서버가 마지막 값으로 덮어쓴다.
Future<void> saveWeightRecord(DateTime date, double weight) async =>
    send('POST', '/weights', {'weight': weight, 'recordedDate': _day(date)});

Future<Streak> fetchStreak() async {
  final data = await send('GET', '/streak');
  final broken = data['broken'] as bool;
  return (
    days: data['days'] as int,
    recordedToday: data['recordedToday'] as bool,
    broken: broken,
    // missedDays가 없는 이전 서버는 하루 놓친 것으로 본다.
    missedDays: data['missedDays'] as int? ?? (broken ? 1 : 0),
    nextMilestone: data['nextMilestone'] as int?,
  );
}

Future<List<Notice>> fetchNotices() async => [
  for (final row in await send('GET', '/notices') as List)
    (
      row['title'] as String,
      (row['date'] as String).replaceAll('-', '.'),
      row['body'] as String,
    ),
];

/// 식약처 음식 DB의 음식 하나. 영양 값은 모두 100g(또는 100ml)당이다.
typedef Food = ({
  String name,
  String unit,
  double calories,
  double carbs,
  double protein,
  double fat,

  /// 1인분 양(g 또는 ml). 식약처 DB의 식품중량.
  double serving,
});

/// 이름에 [query]가 들어간 음식(서버가 최대 20개). 비우면 이름순 앞쪽을 준다.
Future<List<Food>> searchFoods(String query) async => [
  for (final row in await send(
    'GET',
    '/foods?q=${Uri.encodeQueryComponent(query)}',
  ) as List)
    (
      name: row['name'] as String,
      unit: row['unit'] as String,
      calories: (row['calories'] as num).toDouble(),
      carbs: (row['carbs'] as num).toDouble(),
      protein: (row['protein'] as num).toDouble(),
      fat: (row['fat'] as num).toDouble(),
      serving: (row['serving'] as num? ?? 100).toDouble(),
    ),
];

/// 음식 사진을 서버가 분석한 [이름, 칼로리, 탄수화물, 단백질, 지방]. 수치는 추정치다.
// 바이트로 보낸다: 웹에는 파일 경로가 없어 MultipartFile.fromPath를 쓸 수 없다.
Future<List<String>> analyzeFoodPhoto(Uint8List bytes) async {
  final row = await send(
    'POST',
    '/ai/food',
    null,
    http.MultipartFile.fromBytes(
      'image',
      bytes,
      filename: 'photo.jpg',
    ), // 종류는 서버가 내용으로 판별
  );
  return [
    row['foodName'] as String,
    _whole(row['calories']),
    _whole(row['carbs']),
    _whole(row['protein']),
    _whole(row['fat']),
  ];
}

/// 서버 알림 하나. 시각은 서버가 UTC로 준다.
typedef AppNotification = ({
  int id,
  String title,
  String body,
  DateTime createdAt,
  bool isRead,
  String? link, // 누르면 갈 곳(서버가 정한다). 없으면 이동하지 않는다
});

/// 홈 알림 아이콘의 점. 로그인 전(예시 알림)은 켜 둔다.
final unreadNotifier = ValueNotifier<bool>(true);

Future<List<AppNotification>> fetchNotifications() async => [
  for (final row in await send('GET', '/notifications') as List)
    (
      id: row['id'] as int,
      title: row['title'] as String,
      body: row['body'] as String,
      createdAt: DateTime.parse(row['createdAt'] as String),
      isRead: row['isRead'] as bool,
      link: row['link'] as String?,
    ),
];

/// 서버의 읽지 않은 알림이 있는지 보고 홈 점을 맞춘다.
Future<void> refreshUnread() async =>
    unreadNotifier.value = (await fetchNotifications()).any((n) => !n.isRead);

Future<void> readNotification(int id) async =>
    send('PATCH', '/notifications/$id/read');

Future<void> readAllNotifications() async =>
    send('PATCH', '/notifications/read');

Future<void> deleteNotification(int id) async =>
    send('DELETE', '/notifications/$id');

/// 서버의 피드 게시물 하나(공개 글 + 내 글).
typedef ServerPost = ({
  int id,
  int userId, // 글쓴이 서버 번호
  String author,
  bool authorHasPhoto,
  bool mine,
  String caption,
  String meal,
  String visibility,
  bool crew,
  int? crewId,
  String? crewName,
  int likes,
  bool liked,
  int commentCount,
  bool hasPhoto,
  DateTime createdAt,
});

typedef ServerComment = ({
  int id,
  int userId,
  String author,
  String text,
  DateTime createdAt,
  bool authorHasPhoto,
  bool mine,
});

ServerComment _comment(Map<String, dynamic> row) => (
  id: row['id'] as int,
  userId: row['userId'] as int,
  author: row['author'] as String,
  text: row['text'] as String,
  createdAt: DateTime.parse(row['createdAt'] as String),
  authorHasPhoto: row['authorHasPhoto'] as bool? ?? false,
  mine: row['mine'] as bool? ?? false,
);

Future<List<ServerPost>> fetchPosts([String path = '/posts']) async => [
  for (final row in await send('GET', path) as List)
    (
      id: row['id'] as int,
      userId: row['userId'] as int,
      author: row['author'] as String,
      authorHasPhoto: row['authorHasPhoto'] as bool? ?? false,
      mine: row['mine'] as bool,
      caption: row['caption'] as String,
      meal: row['meal'] as String,
      visibility: row['visibility'] as String,
      crew: row['crew'] as bool,
      crewId: row['crewId'] as int?,
      crewName: row['crewName'] as String?,
      likes: row['likes'] as int,
      liked: row['liked'] as bool,
      commentCount: row['commentCount'] as int,
      hasPhoto: row['hasPhoto'] as bool,
      createdAt: DateTime.parse(row['createdAt'] as String),
    ),
];

/// 만든 게시물의 서버 번호.
Future<int> createPostRecord({
  required String caption,
  required String meal,
  required String visibility,
  required bool crew,
}) async {
  final row = await send('POST', '/posts', {
    'caption': caption,
    'meal': meal,
    'visibility': visibility,
    'crew': crew,
  });
  return row['id'] as int;
}

/// 사진은 글을 만든 뒤 따로 올린다(서버가 10MB까지 받는다).
typedef UserProfileInfo = ({
  int id,
  String nickname,
  bool hasPhoto,
  String? crewName,
});

/// 다른 사람의 공개 프로필(닉네임·사진 여부·소속 크루).
Future<UserProfileInfo> fetchUserProfile(int id) async {
  final row = await send('GET', '/users/$id');
  return (
    id: row['id'] as int,
    nickname: row['nickname'] as String,
    hasPhoto: row['hasPhoto'] as bool? ?? false,
    crewName: row['crewName'] as String?,
  );
}

Future<void> uploadProfilePhoto(Uint8List bytes) async => send(
  'PUT',
  '/users/me/photo',
  null,
  http.MultipartFile.fromBytes('image', bytes, filename: 'photo.jpg'),
);

Future<void> uploadPostPhoto(int id, Uint8List bytes) async => send(
  'PUT',
  '/posts/$id/photo',
  null,
  http.MultipartFile.fromBytes('image', bytes, filename: 'photo.jpg'),
);

Future<void> updatePostRecord(
  int id, {
  String? caption,
  String? visibility,
  String? meal,
}) async => send('PATCH', '/posts/$id', {
  'caption': ?caption,
  'visibility': ?visibility,
  'meal': ?meal,
});

Future<void> deletePostRecord(int id) async => send('DELETE', '/posts/$id');

Future<void> sendFlameRecord(int id) async => send('POST', '/posts/$id/flame');

Future<({bool liked, int likes})> toggleLikeRecord(int id) async {
  final row = await send('POST', '/posts/$id/like');
  return (liked: row['liked'] as bool, likes: row['likes'] as int);
}

Future<List<ServerComment>> fetchComments(int id) async => [
  for (final row in await send('GET', '/posts/$id/comments') as List)
    _comment(row as Map<String, dynamic>),
];

Future<ServerComment> addCommentRecord(int id, String text) async =>
    _comment(await send('POST', '/posts/$id/comments', {'text': text}));

Future<void> deleteCommentRecord(int postId, int commentId) async =>
    send('DELETE', '/posts/$postId/comments/$commentId');

/// 홈 AI 한마디. 숫자(title)는 서버가 계산하고, 제안(body)은 Gemini가 쓴다.
typedef AiTip = ({String title, String body});

typedef Points = ({
  int balance,
  List<({String date, int amount, String reason})> history,
});

/// 홈 칩·프로필·포인트 내역이 같이 보는 잔액. 로그인 전이거나 아직 못 받았으면 null.
final pointsNotifier = ValueNotifier<Points?>(null);

Future<void> refreshPoints() async {
  final data = await send('GET', '/points');
  pointsNotifier.value = (
    balance: data['balance'] as int,
    history: [
      for (final row in data['history'] as List)
        (
          date: row['date'] as String,
          amount: row['amount'] as int,
          reason: row['reason'] as String,
        ),
    ],
  );
}

/// 포인트 칩 글자. 로그인 전은 Figma 예시값. 아직 못 받았으면(불러오는 중·실패) '···P'
String pointsLabel(Points? points) => !signedIn
    ? '2,500P'
    : points == null
    ? '···P'
    : '${thousands(points.balance)}P';

String thousands(int v) =>
    v.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

/// 식단 채팅 한 번. [messages]는 최근 대화(role: user|model)이고 마지막이 사용자 질문이다.
/// 서버는 대화를 저장하지 않아서 매번 최근 10개를 같이 보낸다.
Future<({String reply, int remaining})> askAiChat(
  List<({String role, String text})> messages,
) async {
  final macros = macroGoals;
  final recent = messages.length > 10
      ? messages.sublist(messages.length - 10)
      : messages;
  final data = await send('POST', '/ai/chat', {
    'goal': {
      'calories': calorieGoal,
      'carbs': macros.carbs,
      'protein': macros.protein,
      'fat': macros.fat,
    },
    // 대화는 사용자 질문으로 시작해야 해서 앞쪽 AI 답은 뺀다
    'messages': [
      for (final m in recent.skipWhile((m) => m.role == 'model'))
        {'role': m.role, 'text': m.text},
    ],
  });
  return (reply: data['reply'] as String, remaining: data['remaining'] as int);
}

/// 하루 목표는 프로필 값(활동량 등)으로 앱에서 계산해 보낸다.
Future<AiTip> fetchTip() async {
  final macros = macroGoals;
  final data = await send(
    'GET',
    '/ai/tip?calories=$calorieGoal&carbs=${macros.carbs}'
        '&protein=${macros.protein}&fat=${macros.fat}',
  );
  return (title: data['title'] as String, body: data['body'] as String);
}
