import 'dart:ui';

import '../../../core/api/record_api.dart';
import 'home_meal_sheet.dart';

/// 홈 히어로의 모습(Figma `Hero` 상태). 놓친 날이 많을수록 얼음색이 되고 물방울이 언다.
typedef HeroLook = ({
  String caption,
  String title,
  String subtitle,
  String mascot,
  Size size,
  Color sky,
  Color water,
  String wave,
});

const _dir = 'assets/images';
const _normalSky = Color(0xFFE3F4F4);
const _normalWater = Color(0xFFB4E1E4);
const _goldDays = 7; // 금빛 테두리 보상
const mealOnlyTitle = '좋아요, 하나 남았어요'; // 식단만 하고 체중이 남은 상태

/// [streak]가 null이면 불러오는 중이거나 실패([failed])한 상태다.
/// [weightToday]는 오늘 체중을 기록했는지(식단까지 하면 "기록 완료").
HeroLook heroLook(
  Streak? streak, {
  bool weightToday = false,
  bool failed = false,
}) {
  HeroLook normal(
    String caption,
    String title,
    String subtitle, {
    String mascot = 'home_mascot',
    Size size = const Size(179, 205),
  }) => (
    caption: caption,
    title: title,
    subtitle: subtitle,
    mascot: '$_dir/$mascot.svg',
    size: size,
    sky: _normalSky,
    water: _normalWater,
    wave: '$_dir/home_wave.svg',
  );

  if (streak == null) {
    return normal(failed ? '연속 기록을 불러오지 못했어요' : '연속 기록을 불러오는 중', '', '');
  }
  final (:days, :recordedToday, :broken, :missedDays, :nextMilestone) = streak;

  if (broken) {
    final stage = missedDays.clamp(1, 3);
    return (
      caption: '다시 시작할 수 있어요',
      title: ['어제 기록을 놓쳤어요', '얼음이 차오르고 있어요', '물방울이 꽁꽁 얼었어요'][stage - 1],
      subtitle: [
        '오늘 기록하면 바로 따뜻해져요',
        '지금 기록하면 금방 녹일 수 있어요',
        '기록 한 번이면 녹기 시작해요. 괜찮아요',
      ][stage - 1],
      mascot: '$_dir/home_mascot_missed$stage.svg',
      size: stage == 3 ? const Size(197, 236) : const Size(179, 206),
      sky: const [
        Color(0xFFE6F1F6),
        Color(0xFFE4EEF5),
        Color(0xFFEDF3F8),
      ][stage - 1],
      water: const [
        Color(0xFFC3DEEA),
        Color(0xFFB8D2E3),
        Color(0xFFD5E3EE),
      ][stage - 1],
      wave: '$_dir/home_wave_missed$stage.svg',
    );
  }

  final gold = days >= _goldDays;
  if (recordedToday && weightToday) {
    return normal(
      '오늘 기록 완료',
      '오늘 기록 완료! 연속 $days일',
      '내일도 같이 이어가요',
      mascot: gold ? 'home_mascot_done_gold' : 'home_mascot_done',
      size: const Size(180, 206),
    );
  }
  final plain = gold ? 'home_mascot_gold' : 'home_mascot';
  if (recordedToday) {
    return normal(
      '오늘 기록 완료',
      mealOnlyTitle,
      '체중까지 기록하면 오늘 기록 완료예요',
      mascot: plain,
    );
  }
  if (days == 0) {
    // Figma에 없는 처음 사용자 상태(제안 문구).
    return normal('첫 기록을 기다리고 있어요', '오늘 식단을 기록해 보세요', '기록하면 1일째가 돼요');
  }
  final reward = nextMilestone == _goldDays ? '금빛 테두리' : '다음 보상';
  return normal(
    '연속으로 기록 중',
    '오늘도 기록하면 ${days + 1}일이에요',
    nextMilestone == null ? '' : '$reward까지 ${nextMilestone - days}일 남았어요',
    mascot: plain,
  );
}

/// 이번 주(월~일) 기록. 요일마다 식단 기록 여부와, 기록한 날의 평균 칼로리.
/// [days]는 기록함(true)·안 함(false)·오늘 아직(null).
typedef WeekRecord = ({List<bool?> days, int? averageCalories});

WeekRecord weekRecord(
  DateTime today,
  Map<DateTime, Map<String, HomeMeal>> mealsByDate,
) {
  final monday = DateTime(
    today.year,
    today.month,
    today.day - today.weekday + 1,
  );
  final totals = <int>[];
  final days = <bool?>[];
  for (var i = 0; i < 7; i++) {
    final meals =
        mealsByDate[DateTime(monday.year, monday.month, monday.day + i)];
    final recorded = meals != null && meals.isNotEmpty;
    if (recorded) {
      totals.add(
        meals.values.fold(
          0,
          (sum, m) => sum + (int.tryParse(m.values[1]) ?? 0),
        ),
      );
    }
    days.add(recorded || i + 1 != today.weekday ? recorded : null);
  }
  return (
    days: days,
    averageCalories: totals.isEmpty
        ? null
        : (totals.reduce((a, b) => a + b) / totals.length).round(),
  );
}

/// 그래프에 그릴 최근 체중(오래된 것부터, 최대 7개).
List<double> recentWeights(Map<DateTime, double> weights) {
  final dates = weights.keys.toList()..sort();
  return [
    for (final d in dates.skip(dates.length > 7 ? dates.length - 7 : 0))
      weights[d]!,
  ];
}
