import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../profile/presentation/profile_tab.dart';

// 쇼핑 탭은 서버 상품·AI 추천·모의 결제를 쓰는 shop/ 화면이다(예전 가짜 쇼핑 화면은 정리하며 지웠다).
import '../../shop/presentation/shop_tab.dart';

import '../../social/presentation/social_tab.dart';

import '../../records/presentation/records_tab.dart';

import '../../../core/api/auth_api.dart';
import '../../../core/api/record_api.dart';
import '../../../core/state/my_posts.dart';
import '../../../core/state/shop_recs.dart';
import '../../../core/navigation/app_routes.dart';
import '../../../core/state/user_data.dart';
import '../../../core/state/body_metrics.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_overlays.dart';
import '../../../core/widgets/app_screen_frame.dart';
import 'home_detail_screens.dart';
import 'home_record_sheets.dart';
import 'home_meal_sheet.dart';
import 'ai_chat_screen.dart';
import 'home_hero_state.dart';
import 'meal_next_step.dart';

class HomeDashboardScreen extends StatelessWidget {
  const HomeDashboardScreen({super.key});

  @override
  Widget build(BuildContext context) => const MainShell();
}

/// 하단 탭바를 본문(AppScreenFrame·ShopPage 등)과 같은 최대 폭 402로 가운데 정렬한다.
Widget _maxWidth402(Widget child) => Center(
  heightFactor: 1,
  child: ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 402),
    child: child,
  ),
);

class MainShell extends StatefulWidget {
  const MainShell({
    this.initialIndex = 0,
    this.initialSocialView = SocialView.feed,
    super.key,
  });
  final int initialIndex;
  final SocialView initialSocialView;
  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  late int _index = widget.initialIndex;
  // 로그인했으면 서버 기록을, 아니면(개발자 지름길) 예시 값을 보여 준다.
  final bool _online = signedIn;
  late DateTime _today = _online ? todayKst() : DateTime(2026, 10, 21);

  // 프로필에서 고친 값이 홈에도 보이도록 따로 복사해 두지 않는다.
  HomeMetrics get _metrics => (
    height: double.tryParse(userProfile['height']!) ?? 175,
    weight: double.tryParse(userProfile['weight']!) ?? 74,
    goal: double.tryParse(userProfile['goal']!) ?? 68,
  );

  late final _weights = <DateTime, double>{
    if (!_online) _today: _metrics.weight,
  };

  // 게시물 작성 화면도 같은 기록을 읽도록 전역 맵을 그대로 쓴다
  late final _mealsByDate = recordedMeals
    ..clear()
    ..addAll({
      if (!_online)
        _today: {
          '아침': (type: '아침', values: ['그릭 요거트 & 사과', '320', '40', '18', '6']),
          '점심': (type: '점심', values: ['현미곤약밥 & 소불고기', '620', '70', '35', '18']),
        },
    });

  var _mealIds = <MealSlot, List<int>>{};
  late Streak? _streak = _online
      ? null
      : (
          days: 6,
          recordedToday: false,
          broken: false,
          missedDays: 0,
          nextMilestone: 7,
        );
  // 서버 기록을 읽기 전에는 저장하지 않는다(있는 기록을 새로 만들 수 있다).
  late bool _loaded = !_online;
  String? _loadError;
  bool _needsLogin = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    pointsNotifier.value = null; // 다른 계정의 잔액이 남지 않게
    shopRecs.clear(); // 다른 계정의 추천도 남지 않게
    unreadNotifier.value = !_online; // 서버 알림은 불러온 뒤에 점을 켠다
    if (_online) _load();
  }

  Future<void> _load() async {
    setState(() {
      _loaded = false;
      _loadError = null;
    });
    try {
      final today = todayKst();
      final records = await fetchRecords();
      final streak = await fetchStreak();
      if (!mounted) return;
      setState(() {
        _today = today;
        _mealsByDate
          ..clear()
          ..addAll(records.meals);
        _mealIds = records.mealIds;
        mealPhotoIds
          ..clear()
          ..addAll(records.photoIds);
        _weights
          ..clear()
          ..addAll(records.weights);
        _syncWeight();
        _streak = streak;
        _loaded = true;
      });
      _refreshTip();
      _refreshPoints();
      loadPosts().catchError((_) {}); // 피드는 없어도 앱을 쓸 수 있어서 실패하면 그대로 둔다
      await _announceFrozen(streak);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _needsLogin = e.status == 401;
        _loadError = _needsLogin ? '로그인이 만료됐어요' : e.message;
      });
    } catch (_) {
      if (mounted) setState(() => _loadError = '기록을 불러오지 못했어요');
    }
  }

  AiTip? _tip;

  /// 포인트는 없어도 화면을 쓸 수 있어서, 실패하면 칩에 '···P'를 둔다.
  Future<void> _refreshPoints() async {
    try {
      await refreshPoints();
    } catch (_) {}
    try {
      await refreshUnread(); // 알림 점도 같이 맞춘다. 실패하면 그대로 둔다
    } catch (_) {}
  }

  /// AI 한마디는 없어도 화면을 쓸 수 있어서, 실패하면 이전 문구를 그대로 둔다.
  Future<void> _refreshTip() async {
    try {
      final tip = await fetchTip();
      if (!mounted) return;
      setState(() {
        _tip = tip;
        _tipFresh = true;
        if (_coachArmed) _coach = tip; // 카드가 떠 있거나 곧 뜨면 Gemini 문구로 바꾼다
      });
    } catch (_) {}
  }

  // [보강·하우정] 식단 저장 뒤 마스코트 코치 카드. 저장 완료 토스트를 2초 보여 준 뒤 올리고 8초 뒤 내린다
  bool _tipFresh = false; // 마지막 저장 뒤에 받은 한마디인지
  bool _coachArmed = false; // 카드가 떠 있거나 곧 뜬다
  AiTip? _coach; // 내려가는 동안에도 내용을 그리도록 숨길 때 지우지 않는다
  bool _coachShown = false;
  String _coachMeal = '';
  bool _coachCrew = false;
  Timer? _coachTimer;

  void _armCoach(
    AiTip content, {
    required String mealType,
    required bool crew,
  }) {
    _coachTimer?.cancel();
    _coachArmed = true;
    _coach = content;
    _coachMeal = mealType;
    _coachCrew = crew;
    _coachTimer = Timer(const Duration(seconds: 2), () {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(_shellContext)?.hideCurrentSnackBar();
      setState(() => _coachShown = true);
      _coachTimer = Timer(const Duration(seconds: 8), _hideCoach);
    });
  }

  void _hideCoach() {
    _coachTimer?.cancel();
    _coachArmed = false;
    if (mounted && _coachShown) setState(() => _coachShown = false);
  }

  late BuildContext _shellContext = context;

  @override
  void dispose() {
    _coachTimer?.cancel();
    super.dispose();
  }

  HeroLook get _look => heroLook(
    _streak,
    weightToday: _online && _weights.containsKey(_today),
    failed: _loadError != null,
  );

  Widget _coachCard() => Positioned(
    left: 12,
    right: 12,
    bottom: 12,
    child: IgnorePointer(
      ignoring: !_coachShown,
      child: AnimatedSlide(
        offset: _coachShown ? Offset.zero : const Offset(0, 1.3),
        duration: const Duration(milliseconds: 420),
        curve: _coachShown ? Curves.easeOutBack : Curves.easeInCubic,
        child: AnimatedOpacity(
          opacity: _coachShown ? 1 : 0,
          duration: const Duration(milliseconds: 250),
          // 올라오기 전(2초 대기)에는 그리지 않는다
          child: _coach == null || (_coachArmed && !_coachShown)
              ? const SizedBox.shrink()
              : Dismissible(
                  key: ValueKey(_coach!.title),
                  direction: DismissDirection.down,
                  onDismissed: (_) => setState(() {
                    _coachShown = false;
                    _coach = null;
                  }),
                  child: _CoachCard(
                    tip: _coach!,
                    mascot: _look.mascot,
                    onClose: _hideCoach,
                    onCertify: _coachCrew
                        ? () {
                            _hideCoach();
                            certifyMeal(context, _coachMeal);
                          }
                        : null,
                    onAsk: () {
                      _hideCoach();
                      Navigator.push<void>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => AiChatScreen(
                            mascot: _look.mascot,
                            tip: _tipFresh ? _tip : null,
                            onOpenShop: () => setState(() => _index = 3),
                          ),
                        ),
                      );
                    },
                    onShop: () {
                      _hideCoach();
                      setState(() {
                        _aiOnlyRequest++;
                        _index = 3;
                      });
                    },
                  ),
                ),
        ),
      ),
    ),
  );

  /// 연속 기록이 끊기면 한 번만 안내한다(H7). 다시 이어지면 다음 끊김에 또 알린다.
  Future<void> _announceFrozen(Streak streak) async {
    final prefs = await SharedPreferences.getInstance();
    if (!streak.broken) {
      await prefs.remove(frozenNoticeKey);
      return;
    }
    if (prefs.getBool(frozenNoticeKey) ?? false) return;
    await prefs.setBool(frozenNoticeKey, true);
    if (!mounted) return;
    if (await showFrozenPopup(context) && mounted) setState(() => _index = 0);
  }

  /// 서버에 저장한 뒤 화면에 반영한다. 실패하면 안내 문구를 돌려준다.
  // shortcut: 저장에 실패하면 입력한 시트는 이미 닫혀 다시 입력해야 한다. 잦으면 시트 안에서 저장
  Future<String?> _write(
    Future<void> Function() request,
    VoidCallback apply,
  ) async {
    if (!_online) {
      setState(apply);
      return null;
    }
    if (!_loaded) return '기록을 불러온 뒤에 저장할 수 있어요';
    if (_saving) return '앞의 기록을 저장하는 중이에요';
    _saving = true;
    try {
      await request();
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return '저장하지 못했어요. 다시 시도해 주세요';
    } finally {
      _saving = false;
    }
    if (!mounted) return null;
    // 지난 기록 기준 AI 문구는 숨기고(PRD 6: 불러오는 중엔 숨김) 새 문구를 받는다. Gemini 응답이 몇 초 걸린다
    setState(() {
      apply();
      _tip = null;
    });
    _tipFresh = false;
    _refreshTip();
    try {
      final streak = await fetchStreak();
      if (!mounted) return null;
      setState(() => _streak = streak);
      _refreshPoints();
      await _announceFrozen(streak);
    } catch (_) {} // 저장은 됐다. 연속 기록은 다음에 불러올 때 맞춰진다.
    return null;
  }

  Future<String?> _saveMeal(DateTime date, HomeMeal meal) async {
    final slot = (date, meal.type);
    final ids = _mealIds[slot];
    if (_online && ids == null && date != todayKst()) {
      if (date == _today) _load(); // 앱을 켜 둔 채 날짜가 바뀐 경우
      return '새 식단은 오늘 날짜에만 기록할 수 있어요';
    }
    int? created;
    final photo = mealPhotoDrafts.remove(slot); // [보강·하우정] 시트에서 분석한 사진
    var photoSaved = false;
    return _write(
      () async {
        if (ids == null) {
          created = await createMealRecord(date, meal);
        } else {
          await updateMealRecord(ids.last, meal);
        }
        if (photo == null) return;
        try {
          await uploadMealPhoto(created ?? ids!.last, photo);
          photoSaved = true;
        } catch (_) {} // 식단은 저장됐다. 사진만 크루 인증에서 못 불러온다
      },
      () {
        (_mealsByDate[date] ??= {})[meal.type] = meal;
        if (created case final id?) _mealIds[slot] = [id];
        if (photo != null && (photoSaved || !_online)) {
          mealPhotoCache[slot] = photo;
          if (_online) mealPhotoIds[slot] = created ?? ids!.last;
        }
        shopRecs.markStale(); // 오늘 식단이 바뀌어 추천을 다음에 볼 때 다시 받는다
      },
    );
  }

  Future<String?> _deleteMeal(DateTime date, String type) => _write(
    () async {
      // 같은 끼니에 여러 건이 있으면 모두 지운다. 하나만 지우면 이전 것이 다시 보인다.
      final ids = _mealIds[(date, type)] ?? <int>[];
      while (ids.isNotEmpty) {
        await deleteMealRecord(ids.last);
        ids.removeLast();
      }
    },
    () {
      _mealIds.remove((date, type));
      mealPhotoIds.remove((date, type));
      mealPhotoCache.remove((date, type));
      final meals = _mealsByDate[date];
      meals?.remove(type);
      if (meals != null && meals.isEmpty) _mealsByDate.remove(date);
      shopRecs.markStale();
    },
  );

  /// 현재 체중은 오늘까지의 기록 중 날짜가 가장 늦은 것이다(미래 날짜는 빼고).
  void _syncWeight() {
    final dates = _weights.keys.where((d) => !d.isAfter(_today));
    if (dates.isEmpty) return;
    final latest = dates.reduce((a, b) => a.isAfter(b) ? a : b);
    userProfile['weight'] = numText(_weights[latest]!);
    // 시작 체중은 가장 오래된 기록(다른 기기에서 로그인해도 예시값이 남지 않게)
    final first = dates.reduce((a, b) => a.isBefore(b) ? a : b);
    userProfile['startWeight'] = numText(_weights[first]!);
  }

  Future<String?> _saveWeight(DateTime date, double weight) async =>
      date.isAfter(_today)
      ? '미래 날짜에는 체중을 기록할 수 없어요'
      : _write(() => saveWeightRecord(date, weight), () {
          _weights[date] = weight;
          _syncWeight();
        });

  Future<String?> _updateHomeMetrics(HomeMetrics metrics) {
    final weightChanged = metrics.weight != _metrics.weight;
    return _write(
      () async {
        await updateProfile({
          'heightCm': metrics.height,
          'targetWeight': metrics.goal,
        });
        if (weightChanged) await saveWeightRecord(_today, metrics.weight);
      },
      () {
        userProfile['height'] = numText(metrics.height);
        userProfile['goal'] = numText(metrics.goal);
        if (weightChanged) {
          _weights[_today] = metrics.weight;
          _syncWeight();
        }
      },
    );
  }

  /// 서버 기록을 아직 못 읽었으면 화면 아래에 상태를 알린다.
  Widget _withSyncBar(Widget tabs) => Column(
    children: [
      Expanded(child: tabs),
      if (!_loaded)
        Material(
          color: const Color(0xFFF0F5F3),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 8, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _loadError ?? '기록을 불러오는 중이에요. 처음에는 1분쯤 걸릴 수 있어요',
                    style: const TextStyle(
                      color: AppTheme.primary,
                      fontSize: 13,
                    ),
                  ),
                ),
                if (_loadError == null)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                else
                  TextButton(
                    onPressed: _needsLogin ? _signInAgain : _load,
                    child: Text(_needsLogin ? '다시 로그인' : '다시 시도'),
                  ),
              ],
            ),
          ),
        ),
    ],
  );

  Future<void> _signInAgain() async {
    await logout();
    if (!mounted) return;
    Navigator.pushNamedAndRemoveUntil(context, AppRoutes.login, (_) => false);
  }

  /// 최근 7일(오늘 포함) 중 식단을 기록한 날의 하루 칼로리 합.
  List<int> _weekCalories() => [
    for (var i = 0; i < 7; i++)
      if (_mealsByDate[DateUtils.addDaysToDate(_today, -i)] case final meals?
          when meals.isNotEmpty)
        meals.values.fold(
          0,
          (sum, m) => sum + (int.tryParse(m.values[1]) ?? 0),
        ),
  ];

  // 늘리면 쇼핑 탭이 "AI 추천 상품만 보기"를 켠다(식단 저장 뒤 [추천 보기])
  var _aiOnlyRequest = 0;

  /// 식단 저장 뒤 다음 행동을 마스코트 코치 카드로 알린다. 오늘 식단 기준.
  /// [보강·하우정] 민재 '다음 행동'(부족한 영양 → 추천, 크루 → 인증)과 하우정 코치 카드를 합침:
  /// 처음엔 앱이 계산한 부족 영양을 보여 주고, Gemini 한마디가 오면 그 문구로 바꾼다.
  void _mealDone(BuildContext context, String mealType, String done) {
    showAppToast(context, done);
    final gap = todayMealGap(_mealsByDate[_today] ?? const {});
    final tip = _tipFresh ? _tip : null;
    _armCoach(
      tip ??
          (gap == null
              ? (title: done, body: '오늘 목표에 맞게 잘 먹고 있어요')
              : (
                  title: '${gap.name} ${gap.grams}g 부족해요',
                  body: '다음 끼니에서 채워 보세요',
                )),
      mealType: mealType,
      crew: _online && inCrew.value,
    );
  }

  @override
  Widget build(BuildContext context) => AppScreenFrame(
    figmaName: 'Antifreeze 메인',
    // Keep tab snackbars within the app frame.
    child: ScaffoldMessenger(
      child: Scaffold(
        backgroundColor: Colors.white,
        body: Builder(
          builder: (context) {
            _shellContext = context; // 탭 토스트와 같은 ScaffoldMessenger
            return Stack(children: [_tabs(), _coachCard()]);
          },
        ),
        // 넓은 화면(크롬)에서도 본문과 같은 최대 폭(402)으로 가운데에 둔다
        bottomNavigationBar: _maxWidth402(_navBar()),
      ),
    ),
  );

  Widget _tabs() => _withSyncBar(
    IndexedStack(
      index: _index,
      children: [
        _HomeTab(
          online: _online,
          metrics: _metrics,
          onMetricsChanged: _updateHomeMetrics,
          onWeightSaved: (weight) => _saveWeight(_today, weight),
          yesterdayWeight: _online
              ? _weights[DateUtils.addDaysToDate(_today, -1)]
              : 68.5,
          date: _today,
          look: _look,
          streakDays: _streak?.days,
          tip: _tip,
          meals: _mealsByDate[_today] ?? const {},
          // 로그인 전 예시 화면은 Figma 예시 그림을 그대로 쓴다.
          week: _online ? weekRecord(_today, _mealsByDate) : null,
          weightTrend: _online ? recentWeights(_weights) : null,
          onMealSaved: (meal) => _saveMeal(_today, meal),
          onOpenShop: () => setState(() => _index = 3),
          onMealDone: _mealDone,
        ),
        RecordsTab(
          onOpenShop: () => setState(() => _index = 3),
          onMealDone: _mealDone,
          today: _today,
          height: _online ? _metrics.height : 172,
          defaultWeight: _online ? _metrics.weight : 68.2,
          weights: _weights,
          onWeightSaved: _saveWeight,
          mealsByDate: _mealsByDate,
          onMealSaved: _saveMeal,
          onMealDeleted: _deleteMeal,
        ),
        SocialTab(initialView: widget.initialSocialView),
        // 쇼핑 탭을 처음 열 때 추천을 불러온다(앱이 켜질 때 Gemini를 부르지 않게)
        // AI 패널의 남은 양이 홈 화면과 같은 숫자가 되도록 같은 오늘 식단을 넘긴다
        ShopTab(
          active: _index == 3,
          aiOnlyRequest: _aiOnlyRequest,
          todayMeals: _online ? (_mealsByDate[_today] ?? const {}) : const {},
        ),
        // 주문 · 구독 내역은 프로필에서 OrderHistoryScreen(/shop/orders)으로 연다
        ProfileTab(
          weights: _online ? _weights : null,
          today: _today,
          dayCalories: _online ? _weekCalories() : null,
        ),
      ],
    ),
  );

  Widget _navBar() => NavigationBar(
    height: 72,
    backgroundColor: Colors.white,
    indicatorColor: const Color(0xFFE4F2F4),
    selectedIndex: _index,
    labelTextStyle: WidgetStateProperty.resolveWith(
      (states) => TextStyle(
        fontSize: 11,
        fontWeight: states.contains(WidgetState.selected)
            ? FontWeight.w700
            : FontWeight.w400,
      ),
    ),
    onDestinationSelected: (value) => setState(() => _index = value),
    destinations: const [
      NavigationDestination(
        icon: Icon(Icons.home_outlined),
        selectedIcon: Icon(Icons.home),
        label: '홈',
      ),
      NavigationDestination(
        icon: Icon(Icons.calendar_month_outlined),
        selectedIcon: Icon(Icons.calendar_month),
        label: '기록',
      ),
      NavigationDestination(
        icon: Icon(Icons.groups_outlined),
        selectedIcon: Icon(Icons.groups),
        label: '소셜',
      ),
      NavigationDestination(
        icon: Icon(Icons.shopping_bag_outlined),
        selectedIcon: Icon(Icons.shopping_bag),
        label: '쇼핑',
      ),
      NavigationDestination(
        icon: Icon(Icons.person_outline),
        selectedIcon: Icon(Icons.person),
        label: '프로필',
      ),
    ],
  );
}

class _HomeTab extends StatefulWidget {
  const _HomeTab({
    required this.online,
    required this.metrics,
    required this.onMetricsChanged,
    required this.onWeightSaved,
    required this.yesterdayWeight,
    required this.date,
    required this.look,
    required this.streakDays,
    required this.tip,
    required this.meals,
    required this.week,
    required this.weightTrend,
    required this.onMealSaved,
    required this.onOpenShop,
    required this.onMealDone,
  });

  final WeekRecord? week;
  final MealDone onMealDone;
  final List<double>? weightTrend;
  final bool online;
  final DateTime date;
  final HeroLook look;
  final int? streakDays;
  final AiTip? tip;
  final Map<String, HomeMeal> meals;
  final Future<String?> Function(HomeMeal) onMealSaved;
  final Future<String?> Function(double) onWeightSaved;
  final double? yesterdayWeight;
  final VoidCallback onOpenShop;

  final HomeMetrics metrics;
  final Future<String?> Function(HomeMetrics) onMetricsChanged;

  @override
  State<_HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<_HomeTab> {
  HomeMetrics get _metrics => widget.metrics;

  Map<String, HomeMeal> get _meals => widget.meals;

  /// 저장 결과를 알린다. 서버 저장은 오래 걸릴 수 있어 먼저 안내한다.
  Future<void> _save(
    Future<String?> Function() save, [
    String? done,
    String? mealType, // 식단이면 저장 뒤 다음 행동(부족한 영양·크루 인증)을 알린다
  ]) async {
    if (widget.online) showAppToast(context, '저장하는 중이에요');
    _tipPending = widget.online;
    final error = await save();
    if (!mounted) return;
    if (error != null) _tipPending = false;
    if (error == null && mealType != null) {
      return widget.onMealDone(context, mealType, done!);
    }
    final message = error ?? done ?? (widget.online ? '저장했어요' : null);
    if (message != null) showAppToast(context, message);
  }

  // [보강·하우정] 홈에서 저장한 뒤 새 AI 한마디가 오면 맨 위로 올라가 마스코트 반응을 보여 준다(코치 카드는 셸이 띄운다)
  bool _tipPending = false;
  final _scroll = ScrollController();

  @override
  void didUpdateWidget(covariant _HomeTab old) {
    super.didUpdateWidget(old);
    if (!_tipPending || widget.tip == null || identical(widget.tip, old.tip)) {
      return;
    }
    _tipPending = false;
    if (_scroll.hasClients && _scroll.offset > 0) {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 650),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _recordMeal(String type) async {
    final meal = await showHomeSheet<HomeMeal>(
      context,
      HomeMealSheet(initialType: type, meals: _meals, date: widget.date),
    );
    if (!mounted || meal == null) return;
    await _save(
      () => widget.onMealSaved(meal),
      '${meal.type} 식단을 기록했어요',
      meal.type,
    );
  }

  Future<void> _recordWeight() async {
    final weight = await showHomeSheet<double>(
      context,
      WeightRecordSheet(
        weight: _metrics.weight,
        date: widget.online ? widget.date : null,
        previous: widget.yesterdayWeight,
      ),
    );
    if (mounted && weight != null) {
      await _save(() => widget.onWeightSaved(weight));
    }
  }

  Future<void> _editInfo() async {
    final metrics = await showHomeSheet<HomeMetrics>(
      context,
      HomeInfoSheet(metrics: _metrics),
    );
    if (mounted && metrics != null) {
      await _save(() => widget.onMetricsChanged(metrics));
    }
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      _scrollView(),
      // 날짜·연속 기록·포인트·알림은 스크롤해도 맨 위에 남긴다. 위쪽 색은 하늘색과 같아 처음엔 이어져 보인다.
      Positioned(
        top: 0,
        left: 0,
        right: 0,
        child: _HomeHeader(
          date: widget.date,
          days: widget.streakDays,
          color: widget.look.sky,
        ),
      ),
    ],
  );

  Widget _scrollView() => CustomScrollView(
    controller: _scroll,
    slivers: [
      SliverToBoxAdapter(
        child: _HomeHero(
          date: widget.date,
          look: widget.look,
          days: widget.streakDays,
          tip: widget.tip,
          sample: !widget.online,
          onOpenShop: widget.onOpenShop,
          meals: _meals,
        ),
      ),
      SliverToBoxAdapter(
        child: _MealsSection(
          onRecordWeight: _recordWeight,
          onRecordMeal: _recordMeal,
          meals: _meals,
        ),
      ),
      SliverToBoxAdapter(
        child: _DashboardDetails(
          metrics: _metrics,
          onEditInfo: _editInfo,
          meals: _meals,
          week: widget.week,
          weightTrend: widget.weightTrend,
        ),
      ),
    ],
  );
}

class _HomeHeader extends StatelessWidget {
  const _HomeHeader({
    required this.date,
    required this.days,
    required this.color,
  });

  final DateTime date;
  final int? days; // 아직 모르면 null
  final Color color;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: color,
    child: SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 12, 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '${date.month}월 ${date.day}일 '
                '${'월화수목금토일'[date.weekday - 1]}요일',
                style: const TextStyle(color: AppTheme.muted, fontSize: 13),
              ),
            ),
            _HeaderPill(
              icon: Icons.water_drop_outlined,
              label: '${days ?? '-'}',
            ),
            const SizedBox(width: 8),
            InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () => Navigator.pushNamed(context, AppRoutes.points),
              child: ValueListenableBuilder(
                valueListenable: pointsNotifier,
                builder: (_, points, _) =>
                    _HeaderPill(label: pointsLabel(points)),
              ),
            ),
            ValueListenableBuilder(
              valueListenable: unreadNotifier,
              builder: (context, unread, _) => IconButton(
                tooltip: '알림',
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => NotificationsScreen(
                      unread: unread,
                      onRead: () => unreadNotifier.value = false,
                    ),
                  ),
                ),
                icon: Badge(
                  isLabelVisible: unread,
                  backgroundColor: AppTheme.primary,
                  child: const Icon(
                    Icons.notifications_none,
                    color: AppTheme.primary,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _HomeHero extends StatefulWidget {
  const _HomeHero({
    required this.date,
    required this.look,
    required this.days,
    required this.tip,
    required this.sample,
    required this.onOpenShop,
    required this.meals,
  });
  final VoidCallback onOpenShop;
  final Map<String, HomeMeal> meals; // 오늘 식단(누르면 하는 말에 쓴다)

  final DateTime date;
  final HeroLook look;
  final int? days; // 아직 모르면 null
  final AiTip? tip; // 아직 못 받았으면 null
  final bool sample; // 로그인 전 예시 화면

  @override
  State<_HomeHero> createState() => _HomeHeroState();
}

class _HomeHeroState extends State<_HomeHero>
    with SingleTickerProviderStateMixin {
  // [보강·하우정] 새 AI 한마디가 오면 마스코트가 통통 튀고 말풍선이 살짝 커졌다 돌아온다
  late final _bounce = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didUpdateWidget(covariant _HomeHero old) {
    super.didUpdateWidget(old);
    if (widget.tip != null && !identical(widget.tip, old.tip)) {
      _bounce.forward(from: 0);
    }
  }

  // [보강·하우정] 마스코트를 누르면 튀면서 오늘 상태에 맞는 한마디를 잠깐 보여 준다. 누를 때마다 다음 말
  int _pokes = 0;
  String? _poke;
  Timer? _pokeTimer;

  /// 누르면 하는 말. 서버를 부르지 않고 오늘 식단·연속 기록으로 만든다.
  List<String> get _pokeLines {
    final missing = homeMealTypes
        .take(3)
        .where((type) => !widget.meals.containsKey(type))
        .toList();
    return [
      if (missing.isNotEmpty)
        '오늘 ${missing.first} 아직이에요!'
      else
        '세 끼 다 기록했어요, 최고예요!',
      if ((widget.days ?? 0) > 0) '${widget.days}일째 함께하고 있어요!',
      '톡! 간지러워요',
      if (!widget.sample) '길게 누르면 AI 코치와 이야기해요',
    ];
  }

  void _onPoke() {
    final lines = _pokeLines;
    _bounce.forward(from: 0);
    _pokeTimer?.cancel();
    setState(() => _poke = lines[_pokes++ % lines.length]);
    _pokeTimer = Timer(const Duration(milliseconds: 2500), () {
      if (mounted) setState(() => _poke = null);
    });
  }

  void _openCoach() => Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => AiChatScreen(
        mascot: widget.look.mascot,
        tip: widget.tip,
        onOpenShop: widget.onOpenShop,
      ),
    ),
  );

  @override
  void dispose() {
    _pokeTimer?.cancel();
    _bounce.dispose();
    super.dispose();
  }

  /// 두 번 튀고(두 번째는 작게) 착지할 때 살짝 납작해진다
  Widget _bouncy(Widget child, {double height = 22, bool squash = true}) =>
      AnimatedBuilder(
        animation: _bounce,
        child: child,
        builder: (context, child) {
          final t = _bounce.value;
          final hop = t < .55
              ? math.sin(math.pi * t / .55)
              : .35 * math.sin(math.pi * (t - .55) / .45);
          final land = squash && t > 0 && t < 1
              ? .08 * math.max(0, 1 - ((t - .55).abs() / .08))
              : 0.0;
          return Transform.translate(
            offset: Offset(0, -height * hop),
            child: Transform.scale(
              scaleX: 1 + land,
              scaleY: 1 - land,
              alignment: Alignment.bottomCenter,
              child: child,
            ),
          );
        },
      );

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 593,
    child: Stack(
      children: [
        ColoredBox(color: widget.look.sky, child: const SizedBox.expand()),
        Positioned(
          top: 249,
          left: 0,
          right: 0,
          bottom: 0,
          child: ColoredBox(color: widget.look.water),
        ),
        Positioned(
          top: 242,
          left: 0,
          right: 0,
          child: SvgPicture.asset(
            widget.look.wave,
            height: 21,
            fit: BoxFit.fill,
          ),
        ),
        Positioned(
          bottom: -4,
          left: 0,
          right: 0,
          child: SvgPicture.asset(
            'assets/images/home_shore.svg',
            height: 18,
            fit: BoxFit.fill,
          ),
        ),
        Positioned(
          top: 132,
          left: 0,
          right: 0,
          child: Column(
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '${widget.days ?? '-'}',
                      style: const TextStyle(fontSize: 56),
                    ),
                    const TextSpan(text: ' 일째', style: TextStyle(fontSize: 20)),
                  ],
                ),
                style: const TextStyle(
                  color: AppTheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                widget.look.caption,
                style: const TextStyle(color: AppTheme.muted, fontSize: 13),
              ),
            ],
          ),
        ),
        // Figma의 캐릭터는 화면 가운데에서 오른쪽으로 9 옮겨 있다. 다 언 모습은 더 크다.
        Positioned(
          top: widget.look.size.height > 220 ? 259 : 270,
          left: 18,
          right: 0,
          child: Center(
            child: Semantics(
              button: true,
              label: '마스코트 누르기',
              child: GestureDetector(
                key: const ValueKey('hero-mascot'),
                onTap: _onPoke,
                onLongPress: widget.sample ? null : _openCoach,
                child: _bouncy(
                  SvgPicture.asset(
                    widget.look.mascot,
                    width: widget.look.size.width,
                    height: widget.look.size.height,
                  ),
                ),
              ),
            ),
          ),
        ),
        // 누르면 마스코트 위에 잠깐 뜨는 한마디
        Positioned(
          top: 226,
          left: 40,
          right: 40,
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: _poke == null ? 0 : 1,
              duration: const Duration(milliseconds: 200),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _poke ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppTheme.primary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        // 불러오는 중이라 AI 문구도 상태 문구도 없으면 빈 말풍선을 띄우지 않는다
        if (widget.sample ||
            widget.tip != null ||
            widget.look.title.isNotEmpty ||
            widget.look.subtitle.isNotEmpty)
          Positioned(
            left: 52,
            right: 52,
            bottom: 15,
            // 로그인하면 말풍선을 눌러 AI 식단 코치와 대화한다
            child: Semantics(
              button: !widget.sample,
              label: widget.sample ? null : 'AI 식단 코치와 대화하기',
              child: GestureDetector(
                onTap: widget.sample ? null : _openCoach,
                child: _bouncy(
                  height: 6,
                  squash: false,
                  Container(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      border: Border.all(
                        color: const Color(0xFF5A4BFF),
                        width: 1.4,
                      ),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // PRD 6: AI 응답이 없으면(불러오는 중·실패) AI 부분을 숨긴다.
                        // 로그인 전 예시 화면은 Figma 문구를 그대로 쓴다.
                        if (widget.sample || widget.tip != null) ...[
                          _AiBadge(chat: !widget.sample),
                          const SizedBox(height: 3),
                          Text(
                            widget.tip?.title ?? '단백질이 53g 부족해요',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppTheme.primary,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            widget.tip?.body ?? '저녁에 계란이나 두부를 더해 보세요',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppTheme.muted,
                              fontSize: 11,
                              height: 1.2,
                            ),
                          ),
                          const Divider(height: 8),
                        ],
                        // 아래 줄은 연속 기록 상태(Figma Hero 상태 문구)를 보여 준다.
                        Text(
                          widget.sample
                              ? '오늘도 기록하면 7일이에요 · 금빛 테두리까지 1일'
                              : [
                                  widget.look.title,
                                  widget.look.subtitle,
                                ].where((t) => t.isNotEmpty).join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFF7D8C86),
                            fontSize: 9.5,
                            height: 1.2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class _HeaderPill extends StatelessWidget {
  const _HeaderPill({required this.label, this.icon});
  final String label;
  final IconData? icon;
  @override
  Widget build(BuildContext context) => Container(
    height: 32,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: const Color(0xFFE1ECEA)),
    ),
    child: Row(
      children: [
        if (icon != null) ...[
          Icon(icon, size: 17, color: AppTheme.muted),
          const SizedBox(width: 4),
        ],
        Text(
          label,
          style: const TextStyle(
            color: AppTheme.primary,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );
}

class _AiBadge extends StatelessWidget {
  const _AiBadge({this.chat = false});
  final bool chat; // 눌러서 대화할 수 있으면 안내를 붙인다
  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFFEEEDFC),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        chat ? '✦ AI 한마디 · 물어보기 ›' : '✦ AI 한마디',
        style: TextStyle(
          color: Color(0xFF5146D9),
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}

class _MealsSection extends StatelessWidget {
  const _MealsSection({
    required this.onRecordWeight,
    required this.onRecordMeal,
    required this.meals,
  });
  final ValueChanged<String> onRecordMeal;
  final Map<String, HomeMeal> meals;
  final VoidCallback onRecordWeight;
  @override
  Widget build(BuildContext context) => Container(
    color: Colors.white,
    padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
    child: Column(
      children: [
        Row(
          children: [
            const Expanded(child: Text('오늘 식단 기록', style: _sectionTitle)),
            Text(
              '${meals.length} / 4끼',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: homeMealTypes
              .map(
                (meal) => Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: InkWell(
                      onTap: () => onRecordMeal(meal),
                      borderRadius: BorderRadius.circular(17),
                      child: Container(
                        height: 72,
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0F5F3),
                          borderRadius: BorderRadius.circular(17),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              width: 25,
                              height: 25,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: const Color(0xFFC6DCD5),
                                ),
                              ),
                              child: Icon(
                                meals.containsKey(meal)
                                    ? Icons.check
                                    : Icons.add,
                                size: 17,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              meal,
                              style: const TextStyle(
                                color: AppTheme.muted,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 12),
        InkWell(
          onTap: onRecordWeight,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            height: 46,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: const Color(0xFFF0F5F3),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Row(
              children: [
                Icon(Icons.water_drop, color: Color(0xFF48B9C9), size: 17),
                SizedBox(width: 12),
                Expanded(child: Text('체중')),
                Text('기록하기 ›', style: TextStyle(fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class _DashboardDetails extends StatelessWidget {
  const _DashboardDetails({
    required this.metrics,
    required this.onEditInfo,
    required this.meals,
    required this.week,
    required this.weightTrend,
  });
  final Map<String, HomeMeal> meals;
  final WeekRecord? week; // null이면 예시 화면
  final List<double>? weightTrend; // null이면 예시 그래프
  int _total(int index) => meals.values.fold(
    0,
    (sum, meal) => sum + (int.tryParse(meal.values[index]) ?? 0),
  );
  final HomeMetrics metrics;
  final VoidCallback onEditInfo;
  @override
  Widget build(BuildContext context) => Container(
    color: Colors.white,
    padding: const EdgeInsets.fromLTRB(15, 8, 15, 34),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(child: Text('남은 칼로리', style: _sectionTitle)),
            TextButton(onPressed: onEditInfo, child: const Text('내 정보 ›')),
          ],
        ),
        const SizedBox(height: 17),
        Row(
          children: [
            SizedBox(
              width: 70,
              height: 70,
              child: CircularProgressIndicator(
                value: (_total(1) / calorieGoal).clamp(0.0, 1.0),
                strokeWidth: 8,
                backgroundColor: Color(0xFFDDE9E5),
              ),
            ),
            SizedBox(width: 18),
            // [보강·하우정] 섭취량이 네 자리면 문구가 넘쳤다: 남은 폭 안에서 그린다
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: MaterialLocalizations.of(context).formatDecimal(
                            (calorieGoal - _total(1)).clamp(0, calorieGoal),
                          ),
                          style: const TextStyle(fontSize: 30),
                        ),
                        TextSpan(
                          text: '  kcal',
                          style: TextStyle(fontSize: 14, color: AppTheme.muted),
                        ),
                      ],
                    ),
                    style: TextStyle(
                      color: AppTheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    // [보강·하우정] 비어 있던 섭취량 숫자를 채운다(큰 숫자는 남은 칼로리)
                    '섭취 ${MaterialLocalizations.of(context).formatDecimal(_total(1))} · 목표 ${MaterialLocalizations.of(context).formatDecimal(calorieGoal)} kcal',
                    style: TextStyle(color: AppTheme.muted, fontSize: 12),
                  ),
                ],
              ),
            ),
          ],
        ),
        SizedBox(height: 22),
        Row(
          children: [
            Expanded(
              child: _Macro(
                label: '탄수화물',
                value: '${_total(2)} / ${macroGoals.carbs}g',
                progress: (_total(2) / macroGoals.carbs).clamp(0.0, 1.0),
              ),
            ),
            SizedBox(width: 14),
            Expanded(
              child: _Macro(
                label: '단백질',
                value: '${_total(3)} / ${macroGoals.protein}g',
                progress: (_total(3) / macroGoals.protein).clamp(0.0, 1.0),
              ),
            ),
            SizedBox(width: 14),
            Expanded(
              child: _Macro(
                label: '지방',
                value: '${_total(4)} / ${macroGoals.fat}g',
                progress: (_total(4) / macroGoals.fat).clamp(0.0, 1.0),
              ),
            ),
          ],
        ),
        SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: _MetricBox(
                label: '키',
                value: formatMetric(metrics.height),
                unit: 'cm',
              ),
            ),
            SizedBox(width: 8),
            Expanded(
              child: _MetricBox(
                label: '현재 체중',
                value: formatMetric(metrics.weight),
                unit: 'kg',
              ),
            ),
            SizedBox(width: 8),
            Expanded(
              child: _MetricBox(
                label: '목표',
                value: formatMetric(metrics.goal),
                unit: 'kg',
              ),
            ),
          ],
        ),
        SizedBox(height: 28),
        Row(
          children: [
            Expanded(child: Text('이번 주 기록', style: _sectionTitle)),
            Text(switch (week) {
              null => '평균 1,980 kcal',
              (averageCalories: final int kcal, days: _) =>
                '평균 ${MaterialLocalizations.of(context).formatDecimal(kcal)} kcal',
              _ => '기록 없음',
            }, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
          ],
        ),
        SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final (i, label) in '월화수목금토일'.split('').indexed)
              // 오늘 아직 기록하지 않았으면 테두리만(Figma 예시의 금요일).
              switch (week?.days[i] ??
                  const [true, true, true, true, null, false, false][i]) {
                null => _Day(label, true, outlined: true),
                final bool done => _Day(label, done),
              },
          ],
        ),
        SizedBox(height: 28),
        Row(
          children: [
            Expanded(child: Text('체중 변화', style: _sectionTitle)),
            Text(
              '목표까지 ${formatMetric(metrics.goal - metrics.weight)}kg',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
            ),
          ],
        ),
        SizedBox(height: 14),
        SizedBox(
          height: 92,
          width: double.infinity,
          child: weightTrend != null && weightTrend!.length < 2
              ? const DecoratedBox(
                  decoration: BoxDecoration(
                    color: Color(0xFFF0F5F3),
                    borderRadius: BorderRadius.all(Radius.circular(14)),
                  ),
                  child: Center(
                    child: Text(
                      '체중을 두 번 이상 기록하면 그래프가 보여요',
                      style: TextStyle(color: AppTheme.muted, fontSize: 12),
                    ),
                  ),
                )
              : CustomPaint(
                  painter: _WeightChartPainter(weightTrend, metrics.goal),
                ),
        ),
      ],
    ),
  );
}

class _Macro extends StatelessWidget {
  const _Macro({
    required this.label,
    required this.value,
    required this.progress,
  });
  final double progress;
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(color: AppTheme.muted, fontSize: 11)),
      const SizedBox(height: 3),
      Text(
        value,
        style: const TextStyle(
          color: AppTheme.primary,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 9),
      LinearProgressIndicator(
        value: progress,
        minHeight: 5,
        borderRadius: BorderRadius.circular(3),
        color: AppTheme.accent,
        backgroundColor: const Color(0xFFDDE9E5),
      ),
    ],
  );
}

class _MetricBox extends StatelessWidget {
  const _MetricBox({
    required this.label,
    required this.value,
    required this.unit,
  });
  final String label;
  final String value;
  final String unit;
  @override
  Widget build(BuildContext context) => Container(
    height: 70,
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
    decoration: BoxDecoration(
      color: const Color(0xFFF0F5F3),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: AppTheme.muted,
            fontSize: 11,
            height: 1,
          ),
        ),
        const SizedBox(height: 6),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: value,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  height: 1,
                ),
              ),
              TextSpan(
                text: unit,
                style: const TextStyle(
                  fontSize: 10,
                  color: AppTheme.muted,
                  height: 1,
                ),
              ),
            ],
          ),
          style: const TextStyle(color: AppTheme.primary),
        ),
      ],
    ),
  );
}

class _Day extends StatelessWidget {
  const _Day(this.label, this.done, {this.outlined = false});
  final String label;
  final bool done;
  final bool outlined;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text(label, style: const TextStyle(color: AppTheme.muted, fontSize: 11)),
      const SizedBox(height: 8),
      Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: outlined
              ? Colors.white
              : done
              ? const Color(0xFF49B8C8)
              : const Color(0xFFF0F5F3),
          shape: BoxShape.circle,
          border: outlined
              ? Border.all(color: const Color(0xFFBBD9D0), width: 1.5)
              : null,
        ),
        child: Icon(
          Icons.water_drop,
          size: 17,
          color: done
              ? outlined
                    ? const Color(0xFFBBD9D0)
                    : Colors.white
              : Colors.transparent,
        ),
      ),
    ],
  );
}

class _WeightChartPainter extends CustomPainter {
  const _WeightChartPainter(this.weights, this.goal);
  final List<double>? weights; // null이면 Figma 예시 곡선
  final double goal;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(14)),
      Paint()..color = const Color(0xFFF0F5F3),
    );
    final line = Paint()
      ..color = const Color(0xFF42B4C5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2;
    final goalLine = Paint()
      ..color = const Color(0xFFB9D9D5)
      ..strokeWidth = 1;
    final weights = this.weights;
    final Path curve;
    final Offset last;
    var goalY = size.height - 18;
    if (weights == null) {
      curve = Path()
        ..moveTo(0, 18)
        ..cubicTo(
          size.width * .28,
          26,
          size.width * .62,
          56,
          size.width * .91,
          59,
        );
      last = Offset(size.width * .91, 59);
    } else {
      // 체중과 목표가 모두 보이도록 위아래 범위를 잡는다(위·아래 14 여백).
      final values = [...weights, goal];
      final top = values.reduce((a, b) => a > b ? a : b);
      final bottom = values.reduce((a, b) => a < b ? a : b);
      final span = top - bottom == 0 ? 1 : top - bottom;
      double y(double v) => 14 + (top - v) / span * (size.height - 28);
      double x(int i) =>
          12 + i * (size.width * .91 - 12) / (weights.length - 1);
      curve = Path()..moveTo(x(0), y(weights[0]));
      for (var i = 1; i < weights.length; i++) {
        curve.lineTo(x(i), y(weights[i]));
      }
      last = Offset(x(weights.length - 1), y(weights.last));
      goalY = y(goal);
    }
    final fill = Path.from(curve)
      ..lineTo(last.dx, size.height)
      ..lineTo(weights == null ? 0 : 12, size.height)
      ..close();
    canvas.drawPath(fill, Paint()..color = const Color(0xFFD8ECEB));
    canvas.drawPath(curve, line);
    canvas.drawLine(Offset(0, goalY), Offset(size.width, goalY), goalLine);
    canvas.drawCircle(last, 5, Paint()..color = Colors.white);
    canvas.drawCircle(last, 5, line..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_WeightChartPainter old) =>
      old.goal != goal || !listEquals(old.weights, weights);
}

const _sectionTitle = TextStyle(
  color: AppTheme.primary,
  fontSize: 18,
  fontWeight: FontWeight.w700,
);

/// [보강·하우정] 저장 뒤 화면 아래에서 올라오는 마스코트 코치 카드. 아래로 밀거나 7초 뒤 내려간다.
class _CoachCard extends StatelessWidget {
  const _CoachCard({
    required this.tip,
    required this.mascot,
    required this.onAsk,
    required this.onShop,
    required this.onClose,
    this.onCertify,
  });

  final VoidCallback? onCertify; // 크루원이면 방금 끼니로 크루 인증
  final AiTip tip;
  final String mascot;
  final VoidCallback onAsk;
  final VoidCallback onShop;
  final VoidCallback onClose;

  static const _violet = Color(0xFF5146D9);

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    elevation: 6,
    shadowColor: const Color(0x335146D9),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(20),
      side: const BorderSide(color: Color(0xFF5A4BFF), width: 1.4),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 카드가 올라올 때 마스코트가 한 번 통 튄다
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 700),
            curve: Curves.elasticOut,
            builder: (context, v, child) =>
                Transform.scale(scale: .6 + .4 * v, child: child),
            child: SvgPicture.asset(
              mascot,
              width: 48,
              height: 48,
              excludeFromSemantics: true,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '✦ AI 코치',
                  style: TextStyle(
                    color: _violet,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  tip.title,
                  style: const TextStyle(
                    color: AppTheme.primary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  tip.body,
                  style: const TextStyle(color: AppTheme.muted, fontSize: 12),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    FilledButton(
                      onPressed: onAsk,
                      style: FilledButton.styleFrom(
                        backgroundColor: _violet,
                        visualDensity: VisualDensity.compact,
                      ),
                      child: const Text('물어보기'),
                    ),
                    OutlinedButton(
                      onPressed: onShop,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _violet,
                        side: const BorderSide(color: _violet),
                        visualDensity: VisualDensity.compact,
                      ),
                      child: const Text('추천 보기'),
                    ),
                    if (onCertify != null) ...[
                      OutlinedButton(
                        onPressed: onCertify,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _violet,
                          side: const BorderSide(color: _violet),
                          visualDensity: VisualDensity.compact,
                        ),
                        child: const Text('크루 인증'),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: '닫기',
            onPressed: onClose,
            icon: const Icon(Icons.close, size: 18, color: AppTheme.muted),
          ),
        ],
      ),
    ),
  );
}
