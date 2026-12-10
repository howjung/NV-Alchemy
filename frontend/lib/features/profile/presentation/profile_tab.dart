import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../core/api/auth_api.dart';
import '../../../core/api/record_api.dart';
import '../../../core/api/shop_api.dart' show fetchSubscriptions;
import '../../../core/navigation/app_routes.dart';
import '../../../core/state/input_rules.dart';
import '../../../core/state/moderation.dart';
import '../../../core/state/my_posts.dart';
import '../../../core/state/body_metrics.dart';
import '../../../core/state/food_style.dart';
import '../../../core/state/user_data.dart';
import '../../../core/theme/app_theme.dart';
import '../../social/presentation/post_detail_screen.dart';
import '../../social/presentation/post_moderation.dart';
import '../../social/presentation/post_photo.dart';
import '../../social/presentation/social_tab.dart' show SocialComposeScreen;
import '../../social/presentation/user_avatar.dart';
import '../../../core/state/avatars.dart';
import '../../../core/widgets/app_overlays.dart';
import 'profile_text.dart';

const _green = AppTheme.primary;
const _muted = AppTheme.muted;
const _blue = Color(0xFF49B3C5);
const _small = TextStyle(color: _muted, fontSize: 13);
const _strong = TextStyle(color: _green, fontWeight: FontWeight.bold);
String get _email => userProfile['email'] ?? 'user@antifreeze.com';
const _foodStyles = ['완제품 위주', '밀키트 위주', '혼합'];

enum ProfileView {
  metrics,
  ai,
  account,
  address,
  payment,
  alerts,
  posts,
  blocked,
  notices,
  help,
  terms,
  privacy,
  licenses,
}

/// 기간 안의 체중 기록으로 그릴 그래프 값. 기록이 2개 미만이면 null.
/// [points]의 x는 기간 안 위치(0~1), y는 체중이다.
typedef WeightTrend = ({
  List<(double, double)> points,
  double top,
  double bottom,
  double change,
  double average,
});

WeightTrend? weightTrend(
  Map<DateTime, double> weights,
  DateTime start,
  DateTime end,
) {
  final dates =
      weights.keys.where((d) => !d.isBefore(start) && !d.isAfter(end)).toList()
        ..sort();
  if (dates.length < 2) return null;
  final values = [for (final d in dates) weights[d]!];
  final span = end.difference(start).inDays;
  // 한 자리로 반올림해 표시값과 계산값을 맞춘다.
  double round1(double v) => (v * 10).round() / 10;
  var top = values.reduce((a, b) => a > b ? a : b);
  var bottom = values.reduce((a, b) => a < b ? a : b);
  if (top == bottom) {
    top += .5;
    bottom -= .5;
  }
  return (
    points: [
      for (final d in dates)
        (d.difference(start).inDays / (span == 0 ? 1 : span), weights[d]!),
    ],
    top: top,
    bottom: bottom,
    change: round1(values.last - values.first),
    average: round1(values.reduce((a, b) => a + b) / values.length),
  );
}

class _TrendPainter extends CustomPainter {
  const _TrendPainter(this.trend);
  final WeightTrend trend;

  @override
  void paint(Canvas canvas, Size size) {
    Offset at((double, double) p) => Offset(
      p.$1 * size.width,
      (trend.top - p.$2) / (trend.top - trend.bottom) * size.height,
    );
    final points = trend.points.map(at).toList();
    final line = Path()..moveTo(points.first.dx, points.first.dy);
    for (final p in points.skip(1)) {
      line.lineTo(p.dx, p.dy);
    }
    final fill = Path.from(line)
      ..lineTo(points.last.dx, size.height)
      ..lineTo(points.first.dx, size.height)
      ..close();
    canvas.drawPath(fill, Paint()..color = const Color(0x1A49B3C5));
    final stroke = Paint()
      ..color = const Color(0xFF6AB0C4)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    canvas.drawPath(line, stroke);
    canvas.drawCircle(points.last, 6, Paint()..color = Colors.white);
    canvas.drawCircle(points.last, 6, stroke);
  }

  @override
  bool shouldRepaint(_TrendPainter old) => old.trend != trend;
}

class ProfileTab extends StatefulWidget {
  const ProfileTab({
    this.initialView,
    this.weights,
    this.today,
    this.dayCalories,
    super.key,
  });
  final ProfileView? initialView;
  // 서버 체중 기록. null이면(로그인 전) Figma 예시 그래프를 보여 준다.
  final Map<DateTime, double>? weights;
  final DateTime? today;

  /// 최근 7일 중 식단을 기록한 날의 하루 섭취 칼로리. null이면(로그인 전) 예시 값.
  final List<int>? dayCalories;

  @override
  State<ProfileTab> createState() => _ProfileTabState();
}

class _ProfileTabState extends State<ProfileTab> {
  // 값은 앱 전체가 공유하는 userProfile에 있다(저장·복원).
  String get _name => userProfile['name']!;
  set _name(String v) => userProfile['name'] = v;
  String get _gender => userProfile['gender']!;
  set _gender(String v) => userProfile['gender'] = v;
  String get _age => userProfile['age']!;
  set _age(String v) => userProfile['age'] = v;
  String get _height => userProfile['height']!;
  set _height(String v) => userProfile['height'] = v;
  String get _goal => userProfile['goal']!;
  set _goal(String v) => userProfile['goal'] = v;
  String get _calories => userProfile['calories']!;
  set _calories(String v) => userProfile['calories'] = v;
  String get _activity => userProfile['activity']!;
  set _activity(String v) => userProfile['activity'] = v;
  String get _food => userProfile['food']!;
  set _food(String v) => userProfile['food'] = v;
  bool _monthly = false;
  final _alerts = userAlerts;
  final _addresses = userAddresses;
  final _cards = userCards;

  void _open(ProfileView view) => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => StatefulBuilder(
        builder: (context, refresh) => _detail(context, view, refresh),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (widget.initialView case final view?) {
      return _detail(context, view, setState);
    }
    return ColoredBox(
      color: AppTheme.background,
      child: SafeArea(
        bottom: false,
        child: ListView(
          key: const PageStorageKey('profile'),
          padding: const EdgeInsets.fromLTRB(20, 35, 20, 24),
          children: [
            const Text(
              '프로필',
              style: TextStyle(
                color: _green,
                fontSize: 28,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 20),
            _panel([
              Material(
                type: MaterialType.transparency,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: _avatar(30),
                  title: Text(_name, style: _strong.copyWith(fontSize: 20)),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_email, style: _small),
                      const Text(
                        '신체 지표 · 목표 진행 보기',
                        style: TextStyle(color: AppTheme.accent, fontSize: 12),
                      ),
                    ],
                  ),
                  trailing: const Icon(Icons.chevron_right, color: _muted),
                  onTap: () => _open(ProfileView.metrics),
                ),
              ),
            ]),
            const SizedBox(height: 16),
            _menu([
              ValueListenableBuilder(
                valueListenable: pointsNotifier,
                builder: (context, points, _) => _row(
                  '포인트',
                  () => Navigator.pushNamed(context, AppRoutes.points),
                  icon: Icons.account_balance_wallet_outlined,
                  value: pointsLabel(points),
                ),
              ),
              ValueListenableBuilder<List<MyPost>>(
                valueListenable: myPosts,
                builder: (context, posts, _) => _row(
                  '게시물 관리',
                  () => _open(ProfileView.posts),
                  icon: Icons.photo_library_outlined,
                  value: posts.isEmpty ? null : '${posts.length}개',
                ),
              ),
            ]),
            const SizedBox(height: 24),
            const Text(
              '체중 변화',
              style: TextStyle(
                color: _green,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            _chart(),
            _group('쇼핑', [
              _row(
                '주문 · 구독 내역',
                // 새 주문 · 구독 내역 화면(OrderHistoryScreen, GET /orders)으로 연다
                () => Navigator.pushNamed(context, AppRoutes.orderHistory),
                icon: Icons.receipt_long_outlined,
              ),
              // 배송지 관리·결제 수단은 모의 결제에서 쓰이지 않아 메뉴에서 숨겼다.
              // 화면(ProfileView.address·payment)과 경로(AppRoutes.address·payment)는 남겨 두었다.
            ]),
            _group('설정', [
              _row(
                '프로필 · 신체 지표',
                () => _open(ProfileView.metrics),
                icon: Icons.person_outline,
              ),
              _row(
                'AI 추천 설정',
                () => _open(ProfileView.ai),
                icon: Icons.auto_awesome_outlined,
                value: _food,
              ),
              _row(
                '알림 설정',
                () => _open(ProfileView.alerts),
                icon: Icons.notifications_none,
              ),
              _row(
                '계정 관리',
                () => _open(ProfileView.account),
                icon: Icons.manage_accounts_outlined,
              ),
              _row(
                '차단한 사용자',
                () => _open(ProfileView.blocked),
                icon: Icons.block,
              ),
            ]),
            _group('고객 지원', [
              _row(
                '공지사항',
                () => _open(ProfileView.notices),
                icon: Icons.campaign_outlined,
              ),
              _row(
                '고객센터',
                () => _open(ProfileView.help),
                icon: Icons.headset_mic_outlined,
                subtitle: '자주 묻는 질문 · 1:1 문의',
              ),
            ]),
            _group('약관 및 정보', [
              _row('서비스 이용약관', () => _open(ProfileView.terms)),
              _row('개인정보 처리방침', () => _open(ProfileView.privacy)),
              _row('오픈소스 라이선스', () => _open(ProfileView.licenses)),
              ListTile(
                title: const Text('앱 버전'),
                trailing: const Text('1.0.0', style: _small),
                onTap: () => _toast(context, '최신 버전이에요', tab: true),
              ),
            ]),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: () async {
                if (await showConfirmPopup(
                      context,
                      title: '로그아웃할까요?',
                      message: '언제든 다시 로그인할 수 있어요.',
                      confirmLabel: '로그아웃',
                    ) &&
                    context.mounted) {
                  await logout();
                  if (!context.mounted) return;
                  Navigator.pushNamedAndRemoveUntil(
                    context,
                    AppRoutes.login,
                    (_) => false,
                  );
                }
              },
              child: const Text('로그아웃'),
            ),
            const SizedBox(height: 8),
            Center(child: Text('$_email 계정으로 로그인됨', style: _small)),
          ],
        ),
      ),
    );
  }

  Widget _avatar(double radius) =>
      UserAvatar(label: initialOf(_name), userId: myUserId, radius: radius);

  // 카메라 배지: 사진을 찍거나 골라 서버에 올리고, 올라간 뒤에 바꿔 보여 준다
  Future<void> _changePhoto(BuildContext context) async {
    final id = myUserId;
    if (!signedIn || id == null) {
      _toast(context, '로그인한 뒤 프로필 사진을 바꿀 수 있어요');
      return;
    }
    final camera = await showModalBottomSheet<bool>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: const Text('사진 찍기'),
              onTap: () => Navigator.pop(sheet, true),
            ),
            ListTile(
              title: const Text('앨범에서 고르기'),
              onTap: () => Navigator.pop(sheet, false),
            ),
          ],
        ),
      ),
    );
    if (camera == null) return;
    try {
      final bytes = await pickPostPhoto(camera);
      if (bytes == null) return;
      await uploadProfilePhoto(bytes);
      avatarPhotos[id] = bytes;
      photoUsers.add(id);
      avatarVersion.value++;
      if (context.mounted) _toast(context, '프로필 사진을 바꿨어요');
    } on PlatformException {
      if (context.mounted) _toast(context, '사진을 가져오지 못했어요. 접근 권한을 확인해 주세요');
    } on ApiException catch (e) {
      if (context.mounted) _toast(context, e.message);
    }
  }

  Widget _chart() {
    final weights = widget.weights;
    final today = widget.today;
    if (weights == null || today == null) return _sampleChart();
    // 눈금(주간 7개, 월간 5개)이 기간 양 끝에 맞도록 월간은 4주(29일)로 잡는다.
    final back = _monthly ? 28 : 6;
    final start = DateTime(today.year, today.month, today.day - back);
    final trend = weightTrend(weights, start, today);
    String md(DateTime d) =>
        '${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';
    final ticks = [
      for (var i = back; i >= 0; i -= _monthly ? 7 : 1)
        DateTime(today.year, today.month, today.day - i),
    ];
    return _panel([
      _choices(
        ['주간', '월간'],
        _monthly ? '월간' : '주간',
        (value) => setState(() => _monthly = value == '월간'),
      ),
      const SizedBox(height: 9),
      Text('${md(start)} – ${md(today)}', style: _small),
      const SizedBox(height: 14),
      if (trend == null)
        const SizedBox(
          height: 108,
          child: Center(
            child: Text('이 기간에 체중을 두 번 이상 기록하면 그래프가 보여요', style: _small),
          ),
        )
      else ...[
        Row(
          children: [
            SizedBox(
              width: 34,
              height: 108,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final v in [
                    trend.top,
                    (trend.top + trend.bottom) / 2,
                    trend.bottom,
                  ])
                    Text(
                      // 100.0처럼 소수점이 0이면 떼고 보여 준다
                      numText(double.parse(v.toStringAsFixed(1))),
                      style: _small.copyWith(fontSize: 11),
                    ),
                ],
              ),
            ),
            Expanded(
              child: SizedBox(
                height: 108,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Divider(height: 1, color: AppTheme.border),
                        Divider(height: 1, color: AppTheme.border),
                        Divider(height: 1, color: AppTheme.border),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 6, 8, 6),
                      child: CustomPaint(painter: _TrendPainter(trend)),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.only(left: 25),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final d in ticks)
                Text(
                  d == today ? '오늘' : md(d),
                  style: _small.copyWith(fontSize: 10),
                ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 8),
      const Divider(color: AppTheme.border),
      Row(
        children: [
          Expanded(
            child: _stat(
              '기간 변화',
              trend == null
                  ? '—'
                  : '${trend.change > 0 ? '+' : ''}${numText(trend.change)}kg',
            ),
          ),
          Expanded(
            child: _stat(
              '평균 체중',
              trend == null ? '—' : '${numText(trend.average)}kg',
            ),
          ),
          Expanded(
            child: _stat(
              '목표까지',
              '${numText(double.parse(goalGap.remaining.toStringAsFixed(1)))}kg',
            ),
          ),
        ],
      ),
    ]);
  }

  Widget _sampleChart() => _panel([
    _choices(
      ['주간', '월간'],
      _monthly ? '월간' : '주간',
      (value) => setState(() => _monthly = value == '월간'),
    ),
    const SizedBox(height: 9),
    Text(_monthly ? '09/22 – 10/21' : '10/15 – 10/21', style: _small),
    const SizedBox(height: 14),
    Row(
      children: [
        SizedBox(
          width: 34,
          height: 108,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final label
                  in _monthly
                      ? ['71.2', '69.7', '68.2']
                      : ['69.4', '68.8', '68.2'])
                Text(label, style: _small.copyWith(fontSize: 11)),
            ],
          ),
        ),
        Expanded(
          child: SizedBox(
            height: 108,
            child: Stack(
              fit: StackFit.expand,
              children: [
                const Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Divider(height: 1, color: AppTheme.border),
                    Divider(height: 1, color: AppTheme.border),
                    Divider(height: 1, color: AppTheme.border),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(
                    left: 4,
                    right: 15,
                    top: 3,
                    bottom: 4,
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      SvgPicture.asset(
                        'assets/images/profile_chart_0.svg',
                        fit: BoxFit.fill,
                      ),
                      SvgPicture.asset(
                        'assets/images/profile_chart_1.svg',
                        fit: BoxFit.fill,
                      ),
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: SvgPicture.asset(
                          'assets/images/profile_chart_2.svg',
                          width: 15,
                          height: 15,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
    const SizedBox(height: 12),
    Padding(
      padding: const EdgeInsets.only(left: 25),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (final label
              in _monthly
                  ? ['09/22', '09/29', '10/06', '10/13', '오늘']
                  : [
                      '10/15',
                      '10/16',
                      '10/17',
                      '10/18',
                      '10/19',
                      '10/20',
                      '오늘',
                    ])
            Text(label, style: _small.copyWith(fontSize: 10)),
        ],
      ),
    ),
    const SizedBox(height: 8),
    const Divider(color: AppTheme.border),
    Row(
      children: [
        Expanded(child: _stat('기간 변화', _monthly ? '-3.0kg' : '-1.2kg')),
        Expanded(child: _stat('평균 체중', _monthly ? '69.7kg' : '68.7kg')),
        Expanded(child: _stat('목표까지', '5.2kg')),
      ],
    ),
  ]);

  Widget _detail(BuildContext context, ProfileView view, StateSetter refresh) {
    return switch (view) {
      ProfileView.metrics => _metrics(context, refresh),
      ProfileView.ai => _page(context, 'AI 추천 설정', [
        const Text('선호하는 식단 방식', style: _strong),
        const SizedBox(height: 8),
        _menu([
          for (var index = 0; index < _foodStyles.length; index++)
            ListTile(
              title: Text(_foodStyles[index], style: _strong),
              subtitle: Text(
                ['도시락 · 샐러드처럼 바로 먹는 식단', '간단히 조리하는 식단', '완제품과 밀키트를 함께'][index],
                style: _small,
              ),
              trailing: _food == _foodStyles[index] ? _checkMark : null,
              onTap: () {
                final changed = _food != _foodStyles[index];
                setState(() => _food = _foodStyles[index]);
                refresh(() {});
                saveUserData();
                if (changed) foodStyleChanged(); // 쇼핑 추천·기본 카테고리 다시 맞추기
              },
            ),
        ]),
        const SizedBox(height: 14),
        const Text('쇼핑 AI 추천과 기본 카테고리가 이 설정에 맞춰 바뀌어요.', style: _small),
      ]),
      ProfileView.account => _page(context, '계정 관리', [
        _menu([
          ListTile(
            title: const Text('이메일'),
            trailing: Text(_email, style: _small),
          ),
          _row('비밀번호 변경', () => _password(context)),
        ]),
        const SizedBox(height: 16),
        _menu([_row('회원 탈퇴', () => _withdraw(context))]),
        const SizedBox(height: 10),
        const Text('탈퇴하면 기록과 포인트가 모두 삭제되고 되돌릴 수 없어요.', style: _small),
      ]),
      ProfileView.address => _page(context, '배송지 관리', [
        if (_addresses.isEmpty) _panel([const Text('등록한 배송지가 없어요.')]),
        for (var i = 0; i < _addresses.length; i++) ...[
          _menu([
            _row(
              _addresses[i][0],
              badge: i == 0 ? '기본' : null,
              () => _editAddress(context, refresh, i),
              subtitle:
                  '${_addresses[i][3]} ${_addresses[i][4]}\n${_addresses[i][1]} · ${_addresses[i][2]}',
            ),
          ]),
          const SizedBox(height: 10),
        ],
        const Text('모의 결제에서는 쓰이지 않아요.', style: _small),
      ], trailing: _topAction('추가', () => _editAddress(context, refresh, null))),
      ProfileView.payment => _page(context, '결제 수단', [
        _menu([
          for (var i = 0; i < _cards.length; i++)
            ListTile(
              leading: const Icon(Icons.credit_card, color: _green),
              title: Text(_cards[i]),
              trailing: i == 0
                  ? const Text(
                      '기본',
                      style: TextStyle(
                        color: AppTheme.accent,
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    )
                  : null,
            ),
          if (_cards.isEmpty) const ListTile(title: Text('등록한 결제 수단이 없어요.')),
        ]),
        const SizedBox(height: 14),
        const Text(
          '프로토타입에서는 카드사와 끝 4자리만 저장해요. 실제 앱에서는 결제 대행사(PG) 결제창에서 카드 정보를 입력하고, 앱에는 카드 번호를 저장하지 않아요.',
          style: _small,
        ),
        const SizedBox(height: 6),
        const Text('모의 결제에서는 쓰이지 않아요.', style: _small),
      ], trailing: _topAction('추가', () => _addCard(context, refresh))),
      ProfileView.alerts => _page(context, '알림 설정', [
        _menu([
          for (var i = 0; i < _alerts.length; i++)
            SwitchListTile(
              title: Text(['식단 기록', '크루 활동', '배송'][i], style: _strong),
              subtitle: Text(
                ['기록을 잊지 않도록 알려드려요', '인증 현황, 불꽃, 가입 신청 소식', '주문 · 정기 배송 상태'][i],
                style: _small,
              ),
              value: _alerts[i],
              onChanged: (value) async {
                refresh(() => _alerts[i] = value);
                saveUserData();
                if (!signedIn) return;
                try {
                  await updateProfile({
                    ['alertMeal', 'alertCrew', 'alertShop'][i]: value,
                  });
                } on ApiException catch (e) {
                  refresh(() => _alerts[i] = !value); // 저장 실패면 되돌린다
                  saveUserData();
                  if (context.mounted) _toast(context, e.message);
                }
              },
            ),
        ]),
        const SizedBox(height: 10),
        const Text('끈 알림은 알림함에도 쌓이지 않아요.', style: _small),
        _group('기기 알림', [
          ListTile(
            leading: const Icon(Icons.notifications_none, color: _green),
            title: const Text('기기 알림 권한'),
            trailing: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('허용 필요', style: _small),
                Icon(Icons.chevron_right, size: 20, color: _muted),
              ],
            ),
            onTap: () => _toast(context, '기기 설정에서 알림을 허용해 주세요'),
          ),
        ]),
        const SizedBox(height: 10),
        const Text('권한을 허용하면 앱을 닫아도 알림을 받을 수 있어요.', style: _small),
      ]),
      ProfileView.blocked => _page(context, '차단한 사용자', [
        const SizedBox(height: 12),
        if (blockedUsers.value.isEmpty)
          _panel([
            const Icon(Icons.group_outlined, color: _muted, size: 28),
            const SizedBox(height: 8),
            const Center(child: Text('차단한 사용자가 없어요.')),
          ])
        else
          _menu([
            for (final name in blockedUsers.value)
              ListTile(
                // [보강·하우정] 내 아바타(_avatar)가 아니라 차단한 사람의 첫 글자
                leading: UserAvatar(label: initialOf(name), radius: 18),
                title: Text(name, style: const TextStyle(color: _green)),
                trailing: TextButton(
                  onPressed: () {
                    unblockUser(name);
                    refresh(() {});
                    _toast(context, '$name님의 차단을 해제했어요');
                  },
                  child: const Text('해제'),
                ),
              ),
          ]),
        const SizedBox(height: 12),
        const Center(
          child: Text('차단을 해제하면 그 사용자의 게시물과 댓글이 다시 보여요.', style: _small),
        ),
      ]),
      ProfileView.notices => _page(context, '공지사항', [
        if (signedIn)
          _ServerNotices(builder: (notices) => _noticeList(context, notices))
        else
          _noticeList(context, _notices),
      ]),
      ProfileView.posts => _managePosts(context, refresh),
      ProfileView.help => _help(context),
      ProfileView.terms => _document(context, '서비스 이용약관', terms),
      ProfileView.privacy => _document(context, '개인정보 처리방침', privacy),
      ProfileView.licenses => _document(context, '오픈소스 라이선스', licenses),
    };
  }

  Widget _noticeList(BuildContext context, List<Notice> notices) =>
      notices.isEmpty
      ? const Center(child: Text('아직 공지가 없어요.'))
      : _menu([
          for (final (title, date, body) in notices)
            _row(
              title,
              () => _infoSheet(context, title, date, body),
              subtitle: date,
            ),
        ]);

  Widget _metrics(BuildContext context, StateSetter refresh) {
    final gap = goalGap;
    final remaining = numText(double.parse(gap.remaining.toStringAsFixed(1)));
    // 오늘(로그인 전 예시는 시연 기준일 10월 21일)에서 주 0.5kg 속도로 계산한다.
    final weeks = (gap.remaining / .5).ceil();
    final reach = (widget.today ?? DateTime(2026, 10, 21)).add(
      Duration(days: weeks * 7),
    );
    final macros = macroGoals;
    final energy = [macros.carbs * 4, macros.protein * 4, macros.fat * 9];
    final total = energy.fold(0, (a, b) => a + b);
    final kcal = calorieGoal;
    final days = widget.dayCalories ?? const [677];
    final average = days.isEmpty
        ? null
        : (days.reduce((a, b) => a + b) / days.length).round();
    return _page(
      context,
      '프로필',
      [
        Row(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                _avatar(36),
                Positioned(
                  right: -4,
                  bottom: -4,
                  child: GestureDetector(
                    onTap: () => _changePhoto(context),
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: _blue,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: const Color(0xFFF3F8F7),
                          width: 3,
                        ),
                      ),
                      child: const Icon(
                        Icons.photo_camera,
                        size: 14,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_name, style: _strong.copyWith(fontSize: 22)),
                  Text(_email, style: _small),
                  Text('만 $_age세 · $_gender · ${_height}cm', style: _small),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 26),
        const Text(
          '목표 진행',
          style: TextStyle(
            color: _green,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 9),
        _panel([
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: gap.remaining == 0
                    ? Text('목표 달성', style: _strong.copyWith(fontSize: 26))
                    : Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '${remaining}kg ',
                              style: _strong.copyWith(fontSize: 26),
                            ),
                            TextSpan(
                              text: '${gap.verb} 남음',
                              style: const TextStyle(
                                color: _muted,
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
              ),
              Text(
                '${(goalProgress * 100).round()}%',
                style: const TextStyle(
                  color: AppTheme.accent,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          LinearProgressIndicator(
            value: goalProgress,
            color: _blue,
            backgroundColor: AppTheme.border,
            borderRadius: BorderRadius.circular(5),
            minHeight: 6,
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _labelValue('시작 ', '${userProfile['startWeight']}kg'),
              _labelValue('현재 ', '${userProfile['weight']}kg'),
              _labelValue('목표 ', '${_goal}kg'),
            ],
          ),
          const Divider(color: AppTheme.border),
          if (gap.remaining > 0)
            Text.rich(
              TextSpan(
                style: _small,
                children: [
                  const TextSpan(text: '권장 속도(주 0.5kg)로 가면 약 '),
                  TextSpan(
                    text: '$weeks주 뒤 · ${reach.month}월 ${reach.day}일',
                    style: const TextStyle(
                      color: _green,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const TextSpan(text: ' 전후에 도달해요.'),
                ],
              ),
            )
          else
            const Text('목표 체중에 도달했어요.', style: _small),
        ]),
        const SizedBox(height: 30),
        const Text(
          '나의 신체 지표',
          style: TextStyle(
            color: _green,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 9),
        _panel([
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('BMI', style: _small),
              Text(bmiLabel, style: _small),
            ],
          ),
          Text(
            bmi.toStringAsFixed(1),
            style: const TextStyle(
              color: _green,
              fontSize: 28,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          _bmiScale(),
          const SizedBox(height: 6),
          const Row(
            children: [
              Expanded(
                child: Text(
                  '저체중',
                  style: _bmiLegend,
                  textAlign: TextAlign.center,
                ),
              ),
              Expanded(
                child: Text(
                  '정상 18.5~23',
                  style: _bmiLegend,
                  textAlign: TextAlign.center,
                ),
              ),
              Expanded(
                child: Text(
                  '과체중 23~',
                  style: _bmiLegend,
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ]),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _metricCard(
                '기초대사량',
                _thousands(bmr),
                'kcal',
                '가만히 있어도 쓰는 에너지',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _metricCard(
                '하루 목표 칼로리',
                _thousands(kcal),
                'kcal',
                '활동량 $_activity 기준',
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _metricCard(
                '하루 물 권장량',
                waterLiters.toStringAsFixed(1),
                'L',
                '체중 1kg당 30ml',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _metricCard(
                '최근 7일 평균 섭취',
                average == null ? '-' : _thousands(average),
                'kcal',
                average == null
                    ? '최근 7일 식단 기록이 없어요'
                    : '기록한 ${days.length}일 기준\n${average == kcal ? '목표와 같아요' : '목표보다 ${_thousands((average - kcal).abs())} ${average < kcal ? '적어요' : '많아요'}'}',
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        const Text(
          '하루 권장 영양',
          style: TextStyle(
            color: _green,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 9),
        _panel([
          Row(
            children: [
              for (var i = 0; i < 3; i++) ...[
                if (i > 0) const SizedBox(width: 3),
                Expanded(
                  child: Container(
                    height: 10,
                    decoration: BoxDecoration(
                      color: i == 2 ? const Color(0xFF9AAAA4) : _blue,
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, label, grams) in [
                (0, '탄수화물', macros.carbs),
                (1, '단백질', macros.protein),
                (2, '지방', macros.fat),
              ])
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 7, right: 6),
                        child: CircleAvatar(
                          radius: 4,
                          backgroundColor: i == 2
                              ? const Color(0xFF9AAAA4)
                              : _blue,
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(label, style: _small),
                            Text(
                              '${grams}g',
                              style: _strong.copyWith(fontSize: 17),
                            ),
                            Text(
                              '${total == 0 ? 0 : (energy[i] * 100 / total).round()}%',
                              style: _bmiLegend,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ]),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: Text(
            '모든 수치는 입력한 정보로 계산한 참고값이에요. 질환이 있거나 급격한 체중 변화를 계획한다면 전문가와 상담하세요.',
            style: TextStyle(color: _muted, fontSize: 13, height: 1.5),
          ),
        ),
        const SizedBox(height: 20),
        _menu([
          _row(
            '정보 수정',
            () => _editMetrics(context, refresh),
            icon: Icons.tune,
            subtitle: '닉네임 · 신체 정보 · 활동량 · 목표 칼로리',
          ),
        ]),
      ],
      trailing: TextButton(
        onPressed: () => _editMetrics(context, refresh),
        child: const Text('편집'),
      ),
    );
  }

  // 저체중·정상·과체중 3구간 눈금과 현재 BMI 위치.
  Widget _bmiScale() {
    final v = bmi;
    final idx = v < 18.5 ? 0 : (v < 23 ? 1 : 2);
    final frac = switch (idx) {
      0 => ((v - 14) / 4.5).clamp(0.0, 1.0),
      1 => (v - 18.5) / 4.5,
      _ => ((v - 23) / 9).clamp(0.0, 1.0),
    };
    return LayoutBuilder(
      builder: (context, box) => SizedBox(
        height: 8,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Row(
              children: [
                for (var i = 0; i < 3; i++) ...[
                  if (i > 0) const SizedBox(width: 3),
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: i == idx
                            ? const Color(0x8C49B3C5)
                            : AppTheme.border,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            Positioned(
              left: (box.maxWidth * (idx + frac) / 3 - 2).clamp(
                0.0,
                box.maxWidth - 4,
              ),
              top: -4,
              child: Container(
                width: 4,
                height: 16,
                decoration: BoxDecoration(
                  color: _green,
                  borderRadius: BorderRadius.circular(2),
                  border: Border.all(color: Colors.white, width: 2),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editMetrics(BuildContext context, StateSetter refresh) async {
    final fields = [_name, _age, _height, _goal, _calories];
    var gender = _gender;
    var activity = _activity;
    final form = GlobalKey<FormState>();
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (context) => StatefulBuilder(
          builder: (context, update) => Form(
            key: form,
            child: _page(
              context,
              '정보 수정',
              [
                _group('프로필', [
                  _inlineField(
                    '닉네임',
                    fields[0],
                    (value) => fields[0] = value,
                    check: nicknameError,
                  ),
                ]),
                _group('신체 정보', [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: _choices(
                      ['남성', '여성'],
                      gender,
                      (value) => update(() => gender = value),
                    ),
                  ),
                  _inlineField(
                    '나이',
                    fields[1],
                    (value) => fields[1] = value,
                    unit: '세',
                    numeric: true,
                  ),
                  _inlineField(
                    '키',
                    fields[2],
                    (value) => fields[2] = value,
                    unit: 'cm',
                    numeric: true,
                    check: (v) => rangeError('키', v, heightRange, 'cm'),
                  ),
                  _inlineField(
                    '목표 체중',
                    fields[3],
                    (value) => fields[3] = value,
                    unit: 'kg',
                    numeric: true,
                    check: (v) => rangeError('목표 체중', v, weightRange, 'kg'),
                  ),
                ]),
                _group('활동량', [
                  for (final (item, hint) in [
                    ('비활동적', '운동을 거의 하지 않아요'),
                    ('보통 활동', '주 1~3회 가볍게 움직여요'),
                    ('활동적', '주 4~5회 꾸준히 움직여요'),
                  ])
                    ListTile(
                      title: Text(
                        item,
                        style: const TextStyle(color: _green, fontSize: 16),
                      ),
                      subtitle: Text(hint, style: _small),
                      selected: activity == item,
                      trailing: activity == item ? _checkMark : null,
                      onTap: () => update(() => activity = item),
                    ),
                ]),
                _group('목표 칼로리', [
                  _inlineField(
                    '하루 목표',
                    fields[4],
                    (value) => fields[4] = value,
                    unit: 'kcal',
                    numeric: true,
                  ),
                ]),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
                  child: Text(
                    '현재 체중 ${userProfile['weight']}kg 기준으로 활동량을 바꾸면 자동 계산돼요. 직접 고칠 수도 있어요.',
                    style: _small,
                  ),
                ),
              ],
              back: '프로필',
              trailing: _topAction('저장', () {
                if (form.currentState!.validate()) Navigator.pop(context, true);
              }),
            ),
          ),
        ),
      ),
    );
    if (saved != true || !mounted) return;
    // 서버가 받는 항목(닉네임·성별·키·목표 체중)이 저장된 뒤에 화면에 반영한다.
    // shortcut: 나이·활동량은 이 기기에만 저장(목표 칼로리는 아래에서 보낸다). 서버에 항목이 생기면 함께 보낸다
    if (signedIn) {
      if (context.mounted) _toast(context, '저장하는 중이에요');
      try {
        await updateProfile({
          'nickname': fields[0].trim(),
          'gender': gender.substring(0, 1),
          'heightCm': double.parse(fields[2].trim()),
          'targetWeight': double.parse(fields[3].trim()),
        });
      } on ApiException catch (e) {
        if (context.mounted) _toast(context, e.message);
        return;
      }
      if (!mounted) return;
    }
    if (context.mounted) _toast(context, '저장되었어요');
    // 목표 칼로리를 직접 고치지 않았고 계산 재료가 바뀌었으면 권장 칼로리로 다시 계산한다.
    final recalc =
        fields[4].trim() == _calories &&
        (fields[1].trim() != _age ||
            fields[2].trim() != _height ||
            gender != _gender ||
            activity != _activity);
    setState(() {
      _name = fields[0].trim();
      _age = fields[1].trim();
      _height = fields[2].trim();
      _goal = fields[3].trim();
      _calories = fields[4].trim();
      _gender = gender;
      _activity = activity;
      if (recalc) _calories = recommendedCalories.toString();
    });
    refresh(() {});
    // 목표 칼로리는 권장값 재계산까지 끝난 값을 보낸다(다른 기기에서도 같은 목표)
    final calories = int.tryParse(_calories);
    if (signedIn && calories != null && calories > 0) {
      try {
        await updateProfile({'dailyCalorieGoal': calories});
      } on ApiException catch (e) {
        if (context.mounted) _toast(context, e.message);
      }
    }
  }

  Future<void> _editAddress(
    BuildContext context,
    StateSetter refresh,
    int? index,
  ) async {
    final fields = index == null
        ? ['집', '', '', '', '']
        : List<String>.of(_addresses[index]);
    var makeDefault = index == 0 || _addresses.isEmpty;
    final form = GlobalKey<FormState>();
    final result = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (context) => StatefulBuilder(
          builder: (context, update) => Form(
            key: form,
            child: _page(
              context,
              index == null ? '배송지 추가' : '배송지 수정',
              [
                const Text('배송지 이름', style: _strong),
                const SizedBox(height: 8),
                _choices(
                  ['집', '회사', '기타'],
                  fields[0],
                  (value) => update(() => fields[0] = value),
                ),
                const SizedBox(height: 12),
                _menu([
                  for (var i = 1; i < fields.length; i++)
                    _field(
                      ['', '받는 분', '연락처', '주소', '상세 주소'][i],
                      fields[i],
                      (value) => fields[i] = value,
                      required: i != 4,
                    ),
                ]),
                const SizedBox(height: 10),
                const Text('실제 앱에서는 주소 검색으로 도로명 주소를 입력해요.', style: _small),
                const SizedBox(height: 16),
                _menu([
                  SwitchListTile(
                    title: const Text('기본 배송지로 설정'),
                    value: makeDefault,
                    onChanged: (value) => update(() => makeDefault = value),
                  ),
                ]),
                if (index != null) ...[
                  const SizedBox(height: 16),
                  _menu([
                    ListTile(
                      title: const Center(
                        child: Text(
                          '배송지 삭제',
                          style: TextStyle(color: AppTheme.danger),
                        ),
                      ),
                      onTap: () async {
                        if (await showConfirmPopup(
                              context,
                              title: '배송지를 삭제할까요?',
                              message: '삭제한 배송지는 되돌릴 수 없어요.',
                              confirmLabel: '삭제하기',
                            ) &&
                            context.mounted) {
                          Navigator.pop(context, 'delete');
                        }
                      },
                    ),
                  ]),
                ],
              ],
              back: '배송지',
              trailing: _topAction('저장', () {
                if (form.currentState!.validate()) {
                  Navigator.pop(context, 'save');
                }
              }),
            ),
          ),
        ),
      ),
    );
    if (result == null || !mounted) return;
    if (context.mounted) {
      _toast(context, result == 'save' ? '저장되었어요' : '배송지가 삭제되었어요');
    }
    setState(() {
      if (index != null) _addresses.removeAt(index);
      if (result == 'save') {
        _addresses.insert(
          makeDefault
              ? 0
              : (index == 0 && _addresses.isNotEmpty
                    ? 1
                    : index ?? _addresses.length),
          fields,
        );
      }
    });
    refresh(() {});
  }

  Future<void> _addCard(BuildContext context, StateSetter refresh) async {
    var issuer = '';
    var lastFour = '';
    final form = GlobalKey<FormState>();
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (context) => Form(
          key: form,
          child: _page(
            context,
            '결제 수단 추가',
            [
              _menu([
                _field('카드사', '', (value) => issuer = value),
                _field(
                  '카드 끝 4자리',
                  '',
                  (value) => lastFour = value,
                  numeric: true,
                  validator: (value) => RegExp(r'^\d{4}$').hasMatch(value ?? '')
                      ? null
                      : '숫자 4자리를 입력해 주세요.',
                ),
              ]),
            ],
            back: '결제 수단',
            action: _action('저장', () {
              if (form.currentState!.validate()) Navigator.pop(context, true);
            }),
          ),
        ),
      ),
    );
    if (saved != true || !mounted) return;
    if (context.mounted) _toast(context, '결제 수단이 추가되었어요');
    setState(() => _cards.add('${issuer.trim()} ···· $lastFour'));
    refresh(() {});
  }

  void _password(BuildContext context) {
    final form = GlobalKey<FormState>();
    var current = '';
    var password = '';
    var saving = false;
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (context) => Form(
          key: form,
          child: _page(context, '비밀번호 변경', [
            _menu([
              _field(
                '현재 비밀번호',
                '',
                (value) => current = value,
                secret: true,
                hint: '현재 비밀번호',
              ),
              _field(
                '새 비밀번호',
                '',
                (value) => password = value,
                secret: true,
                hint: '영문, 숫자 포함 8자 이상',
                validator: (value) =>
                    RegExp(r'^(?=.*[A-Za-z])(?=.*\d).{8,}$')
                        .hasMatch(value ?? '')
                    ? null
                    : '영문과 숫자를 포함해 8자 이상 입력해 주세요.',
              ),
              _field(
                '새 비밀번호 확인',
                '',
                (_) {},
                secret: true,
                hint: '한 번 더 입력',
                validator: (value) =>
                    value == password ? null : '새 비밀번호가 일치하지 않아요.',
              ),
            ]),
            const SizedBox(height: 12),
            const Text('다른 서비스와 같은 비밀번호는 피해 주세요.', style: _small),
            const SizedBox(height: 16),
            _action('변경하기', () async {
              if (saving || !form.currentState!.validate()) return;
              if (signedIn) {
                saving = true; // 두 번 눌러도 한 번만 보낸다
                try {
                  await changePassword(current, password);
                } on ApiException catch (e) {
                  if (context.mounted) _toast(context, e.message);
                  return;
                } finally {
                  saving = false;
                }
              }
              if (!context.mounted) return;
              _toast(context, '비밀번호가 변경되었어요');
              Navigator.pop(context);
            }),
          ], back: '계정 관리'),
        ),
      ),
    );
  }

  void _withdraw(BuildContext context) {
    var acknowledged = false;
    var deleting = false;
    var password = '';
    String? reason;
    // 서버에 진행 중(ACTIVE)인 데모 구독이 있을 때만 "정기 구독 해지" 안내를 보여 준다
    final activeSubscription = ValueNotifier(false);
    Future<void> checkSubscription() async {
      if (!signedIn) return;
      try {
        activeSubscription.value = (await fetchSubscriptions()).any(
          (s) => s.status == 'ACTIVE',
        );
      } catch (_) {
        // 확인하지 못하면 안내를 띄우지 않는다
      }
    }

    checkSubscription();
    final form = GlobalKey<FormState>();
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (context) => StatefulBuilder(
          builder: (context, update) => Form(
            key: form,
            child: _page(
              context,
              '회원 탈퇴',
              [
                Text(
                  '$_name님, 탈퇴하기 전에\n꼭 확인해 주세요',
                  style: _strong.copyWith(fontSize: 20, height: 1.4),
                ),
                const SizedBox(height: 20),
                _panel([
                  _bullet([
                    const TextSpan(text: '식단 · 체중 기록과 프로필 정보가 '),
                    TextSpan(text: '모두 삭제', style: _strong),
                    const TextSpan(text: '되고 복구할 수 없어요.'),
                  ]),
                  _bullet([
                    const TextSpan(text: '보유 포인트 '),
                    TextSpan(
                      text: pointsLabel(pointsNotifier.value),
                      style: _strong,
                    ),
                    const TextSpan(text: '가 소멸해요.'),
                  ]),
                  _bullet([const TextSpan(text: '작성한 게시물·댓글·좋아요도 함께 삭제돼요.')]),
                  // 서버가 탈퇴할 때 장바구니·주문·구독도 지운다(users.service remove)
                  _bullet([const TextSpan(text: '모의 주문 · 구독 기록도 함께 삭제돼요.')]),
                ]),
                ValueListenableBuilder<bool>(
                  valueListenable: activeSubscription,
                  builder: (context, active, child) =>
                      active ? child! : const SizedBox.shrink(),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Text.rich(
                      TextSpan(
                        style: const TextStyle(
                          color: AppTheme.danger,
                          fontSize: 13,
                        ),
                        children: [
                          const TextSpan(text: '진행 중인 정기 구독이 있어요. 먼저 '),
                          WidgetSpan(
                            alignment: PlaceholderAlignment.baseline,
                            baseline: TextBaseline.alphabetic,
                            child: GestureDetector(
                              // 해지하고 돌아오면 다시 확인해서 안내를 지운다
                              onTap: () async {
                                await Navigator.pushNamed(
                                  context,
                                  AppRoutes.orderHistory,
                                );
                                await checkSubscription();
                              },
                              child: const Text(
                                '정기 구독을 해지',
                                style: TextStyle(
                                  color: AppTheme.accent,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                          const TextSpan(text: '해 주세요.'),
                        ],
                      ),
                    ),
                  ),
                ),
                _group('떠나시는 이유 (선택)', [
                  for (final item in [
                    '기록하기 번거로워요',
                    '원하는 상품이 없어요',
                    '다른 앱을 쓸 거예요',
                    '개인정보가 걱정돼요',
                    '기타',
                  ])
                    ListTile(
                      minTileHeight: 52,
                      title: Text(
                        item,
                        style: const TextStyle(color: _green, fontSize: 16),
                      ),
                      selected: reason == item,
                      trailing: reason == item ? _checkMark : null,
                      onTap: () =>
                          update(() => reason = reason == item ? null : item),
                    ),
                ]),
                const SizedBox(height: 20),
                _menu([
                  CheckboxListTile(
                    value: acknowledged,
                    title: const Text(
                      '안내 사항을 모두 확인했어요',
                      style: TextStyle(color: _green, fontSize: 15),
                    ),
                    controlAffinity: ListTileControlAffinity.leading,
                    onChanged: (value) =>
                        update(() => acknowledged = value ?? false),
                  ),
                ]),
                const SizedBox(height: 20),
                _menu([
                  _field(
                    '비밀번호 확인',
                    '',
                    (value) => password = value,
                    secret: true,
                    hint: '현재 비밀번호',
                  ),
                ]),
              ],
              back: '계정 관리',
              action: _action(
                deleting ? '탈퇴 처리 중…' : '탈퇴하기',
                acknowledged && !deleting
                    ? () async {
                        // [보강·하우정] 비밀번호 칸이 화면 아래에 가려져 있어 오류를 못 보던 문제: 안내를 띄운다
                        if (!form.currentState!.validate()) {
                          showAppToast(context, '맨 아래 비밀번호 확인 칸을 입력해 주세요.');
                          return;
                        }
                        if (await showConfirmPopup(
                              context,
                              title: '정말 탈퇴할까요?',
                              message: '탈퇴하면 기록과 포인트가 모두 삭제되고 되돌릴 수 없어요.',
                              confirmLabel: '탈퇴하기',
                            ) &&
                            context.mounted) {
                          // 서버 계정 삭제에 성공한 뒤에만 기기의 내 정보를 지운다.
                          update(() => deleting = true);
                          try {
                            await deleteAccount(password);
                          } on ApiException catch (e) {
                            if (context.mounted) {
                              update(() => deleting = false);
                              showAppToast(context, e.message);
                            }
                            return;
                          }
                          if (!context.mounted) return;
                          resetUserData();
                          saveUserData();
                          Navigator.pushNamedAndRemoveUntil(
                            context,
                            AppRoutes.login,
                            (_) => false,
                          );
                        }
                      }
                    : null,
                color: AppTheme.danger,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 게시물이 없을 때 여기서 바로 올린다(소셜 탭 "새 게시물"과 같은 화면, 크루와 무관한 글).
  Future<void> _writePost(BuildContext context, StateSetter refresh) async {
    final result = await Navigator.of(context)
        .push<
          ({String caption, String meal, String visibility, Uint8List? photo})
        >(
          MaterialPageRoute(
            builder: (_) => SocialComposeScreen(inCrew: inCrew.value),
          ),
        );
    if (result == null || !context.mounted) return;
    try {
      await addMyPost(
        caption: result.caption,
        meal: result.meal,
        visibility: result.visibility,
        crew: false,
        photo: result.photo,
      );
    } on ApiException catch (e) {
      if (context.mounted) _toast(context, e.message);
      return;
    }
    refresh(() {});
    if (context.mounted) _toast(context, '게시물을 올렸어요');
  }

  // 프로필 · 게시물 관리: 내가 올린 게시물의 내용·공개 범위 수정과 삭제.
  Widget _managePosts(BuildContext context, StateSetter refresh) {
    final posts = myPosts.value;
    return _page(context, '게시물 관리', [
      if (posts.isEmpty)
        _panel([
          const Icon(Icons.photo_library_outlined, color: _muted, size: 28),
          const SizedBox(height: 8),
          const Center(child: Text('올린 게시물이 없어요.')),
          const SizedBox(height: 12),
          Center(
            child: FilledButton.icon(
              onPressed: () => _writePost(context, refresh),
              icon: const Icon(Icons.add),
              label: const Text('게시물 올리기'),
            ),
          ),
        ])
      else
        _menu([
          for (final post in posts)
            ListTile(
              onTap: () => Navigator.of(context)
                  .push<void>(
                    MaterialPageRoute(
                      builder: (_) => PostDetailScreen(
                        photoIndex: -post.id % 15,
                        postId: post.id,
                        caption: post.caption,
                        time: post.time,
                        store: postStore,
                      ),
                    ),
                  )
                  .then((_) => refresh(() {})),
              title: Text(
                post.caption,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: _green, fontSize: 15),
              ),
              subtitle: Text(
                '${post.meal} · ${post.visibility}${post.crew ? ' · 크루 인증' : ''}',
                style: _small,
              ),
              trailing: AppMenu<String>(
                tooltip: '게시물 메뉴',
                width: 176,
                onSelected: (action) =>
                    _postAction(context, post, action, refresh),
                items: [
                  const AppMenuItem('edit', '내용 수정'),
                  for (final v in ['공개', '비공개', if (inCrew.value) '크루만 공개'])
                    if (v != post.visibility) AppMenuItem(v, '$v로 변경'),
                  const AppMenuItem('delete', '삭제', danger: true),
                ],
                child: const Padding(
                  padding: EdgeInsets.all(8),
                  child: Icon(Icons.more_horiz, color: _muted),
                ),
              ),
            ),
        ]),
      const SizedBox(height: 12),
      const Center(child: Text('삭제한 게시물은 되돌릴 수 없어요.', style: _small)),
    ]);
  }

  Future<void> _postAction(
    BuildContext context,
    MyPost post,
    String action,
    StateSetter refresh,
  ) async {
    switch (action) {
      case 'delete':
        final ok = await showConfirmPopup(
          context,
          title: '게시물을 삭제할까요?',
          message: '삭제하면 되돌릴 수 없어요.',
          confirmLabel: '삭제하기',
        );
        if (!ok || !context.mounted) return;
        deleteMyPost(post.id);
        refresh(() {});
        _toast(context, '게시물을 삭제했어요');
      case 'edit':
        final text = await _editPostText(context, post.caption);
        if (text == null || !context.mounted) return;
        updateMyPost(post.id, caption: text);
        refresh(() {});
        _toast(context, '저장되었어요');
      default: // 공개 범위 변경
        updateMyPost(post.id, visibility: action);
        refresh(() {});
        _toast(context, '공개 설정을 "$action"(으)로 바꿨어요');
    }
  }

  Future<String?> _editPostText(BuildContext context, String current) =>
      showDialog<String>(
        context: context,
        builder: (_) => PostTextDialog(initial: current),
      );

  Widget _help(BuildContext context) {
    return _page(context, '고객센터', [
      _group('자주 묻는 질문', [
        for (final (question, answer) in _faqs)
          _row(
            question,
            () => _infoSheet(context, question, '자주 묻는 질문', answer),
          ),
      ]),
      _group('1:1 문의', [
        _row(
          '문의하기',
          icon: Icons.chat_bubble_outline,
          subtitle: '평일 10:00~18:00 · 영업일 기준 1~2일 안에 답변해요',
          () {
            final form = GlobalKey<FormState>();
            var content = '';
            var sending = false;
            Navigator.push<void>(
              context,
              MaterialPageRoute(
                builder: (context) => Form(
                  key: form,
                  child: _page(
                    context,
                    '1:1 문의',
                    [
                      _menu([
                        _field('문의 내용', '', (v) => content = v, lines: 5),
                      ]),
                      const SizedBox(height: 14),
                      const Text(
                        '평일 10:00~18:00 · 영업일 기준 1~2일 안에 답변해요.',
                        style: _small,
                      ),
                    ],
                    back: '고객센터',
                    action: _action('문의하기', () async {
                      if (sending || !form.currentState!.validate()) return;
                      sending = true;
                      try {
                        // 로그인 전(예시 화면)에는 보낼 서버 계정이 없어 접수 안내만 한다
                        if (signedIn) await sendInquiry(content.trim());
                        if (!context.mounted) return;
                        _toast(context, '문의가 접수되었어요');
                        Navigator.pop(context);
                      } on ApiException catch (e) {
                        if (context.mounted) _toast(context, e.message);
                      } finally {
                        sending = false;
                      }
                    }),
                  ),
                ),
              ),
            );
          },
        ),
      ]),
    ]);
  }
}

Widget _document(BuildContext context, String title, List<String> lines) =>
    _page(context, title, [
      for (final line in lines)
        Padding(
          padding: EdgeInsets.only(
            top: line.startsWith('# ') ? 14 : 0,
            bottom: 6,
          ),
          child: Text(
            line.startsWith('# ') ? line.substring(2) : line,
            style: TextStyle(
              color: _green,
              height: 1.5,
              fontWeight: line.startsWith('# ')
                  ? FontWeight.bold
                  : FontWeight.normal,
            ),
          ),
        ),
    ], white: true);

Widget _page(
  BuildContext context,
  String title,
  List<Widget> children, {
  String back = '프로필',
  Widget? trailing,
  Widget? action,
  bool white = false,
}) => Scaffold(
  backgroundColor: white ? Colors.white : AppTheme.background,
  body: SafeArea(
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 402),
        child: Column(
          children: [
            SizedBox(
              height: 56,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Center(
                    child: Text(title, style: _strong.copyWith(fontSize: 17)),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => Navigator.maybePop(context),
                      icon: const Icon(Icons.chevron_left, size: 20),
                      label: Text(back),
                    ),
                  ),
                  if (trailing != null)
                    Align(alignment: Alignment.centerRight, child: trailing),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
                children: children,
              ),
            ),
            if (action != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: action,
              ),
          ],
        ),
      ),
    ),
  ),
);

Widget _panel(List<Widget> children) => Container(
  width: double.infinity,
  padding: const EdgeInsets.all(16),
  decoration: BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(20),
  ),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: children,
  ),
);

Widget _menu(List<Widget> rows) => Material(
  color: Colors.white,
  borderRadius: BorderRadius.circular(18),
  clipBehavior: Clip.antiAlias,
  child: Column(
    children: [
      for (var i = 0; i < rows.length; i++) ...[
        if (i > 0)
          const Divider(
            height: 1,
            indent: 16,
            endIndent: 16,
            color: AppTheme.border,
          ),
        rows[i],
      ],
    ],
  ),
);

Widget _group(String title, List<Widget> rows) => Padding(
  padding: const EdgeInsets.only(top: 22),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: _small.copyWith(fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      _menu(rows),
    ],
  ),
);

Widget _row(
  String title,
  VoidCallback onTap, {
  IconData? icon,
  String? value,
  String? subtitle,
  String? badge,
}) => ListTile(
  leading: icon == null ? null : Icon(icon, color: _green, size: 21),
  title: badge == null
      ? Text(title, style: const TextStyle(color: _green, fontSize: 15))
      : Row(
          children: [
            Text(title, style: const TextStyle(color: _green, fontSize: 15)),
            const SizedBox(width: 6),
            Text(
              badge,
              style: const TextStyle(
                color: AppTheme.accent,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
  subtitle: subtitle == null ? null : Text(subtitle, style: _small),
  trailing: Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (value != null) Text(value, style: _strong),
      const Icon(Icons.chevron_right, size: 20, color: _muted),
    ],
  ),
  onTap: onTap,
);

const _bmiLegend = TextStyle(color: _muted, fontSize: 12);

String _thousands(int v) =>
    v.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

Widget _labelValue(String label, String value) => Text.rich(
  TextSpan(
    style: _small,
    children: [
      TextSpan(text: label),
      TextSpan(
        text: value,
        style: const TextStyle(color: _green, fontWeight: FontWeight.bold),
      ),
    ],
  ),
);

Widget _metricCard(String label, String value, String unit, String caption) =>
    _panel([
      Text(label, style: _bmiLegend),
      const SizedBox(height: 4),
      Text.rich(
        TextSpan(
          children: [
            TextSpan(text: value, style: _strong.copyWith(fontSize: 21)),
            TextSpan(
              text: ' $unit',
              style: const TextStyle(
                color: _muted,
                fontSize: 15,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 4),
      Text(caption, style: _bmiLegend),
    ]);

Widget _stat(String label, String value) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Text(label, style: _small),
    const SizedBox(height: 4),
    Text(value, style: _strong.copyWith(fontSize: 18)),
  ],
);

Widget _choices(
  List<String> labels,
  String selected,
  ValueChanged<String> change,
) => Container(
  padding: const EdgeInsets.all(2),
  decoration: BoxDecoration(
    color: const Color(0xFFEAF1ED),
    borderRadius: BorderRadius.circular(13),
  ),
  child: Row(
    children: [
      for (final label in labels)
        Expanded(
          child: Material(
            color: label == selected ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
            child: InkWell(
              onTap: () => change(label),
              borderRadius: BorderRadius.circular(11),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: label == selected ? _strong : _small,
                ),
              ),
            ),
          ),
        ),
    ],
  ),
);

Widget _field(
  String label,
  String initial,
  ValueChanged<String> change, {
  bool numeric = false,
  bool secret = false,
  bool required = true,
  int lines = 1,
  String? hint,
  FormFieldValidator<String>? validator,
}) => Padding(
  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
  child: TextFormField(
    initialValue: initial,
    obscureText: secret,
    maxLines: lines,
    keyboardType: numeric
        ? const TextInputType.numberWithOptions(decimal: true)
        : null,
    // Figma: 테두리 없이 작은 이름 아래에 값을 둔다. 입력 중에만 밑줄로 위치를 보여 준다.
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      filled: false,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      errorBorder: InputBorder.none,
      focusedBorder: const UnderlineInputBorder(
        borderSide: BorderSide(color: AppTheme.accent),
      ),
      focusedErrorBorder: const UnderlineInputBorder(
        borderSide: BorderSide(color: AppTheme.danger),
      ),
    ),
    onChanged: change,
    validator:
        validator ??
        (value) {
          final input = value?.trim() ?? '';
          if (required && input.isEmpty) return '$label 항목을 입력해 주세요.';
          if (numeric && !(double.tryParse(input)?.isFinite ?? false)) {
            return '숫자를 입력해 주세요.';
          }
          return null;
        },
  ),
);

// 선택된 항목 오른쪽의 체크 표시(Figma).
const _checkMark = Icon(Icons.check, color: AppTheme.accent, size: 20);

// 상단 오른쪽 글자 버튼(저장·추가).
Widget _topAction(String label, VoidCallback onPressed) => TextButton(
  onPressed: onPressed,
  style: TextButton.styleFrom(foregroundColor: AppTheme.accent),
  child: Text(label, style: const TextStyle(fontSize: 17)),
);

// 왼쪽에 이름, 오른쪽에 값과 단위를 놓는 한 줄 입력(정보 수정).
Widget _inlineField(
  String label,
  String initial,
  ValueChanged<String> change, {
  String? unit,
  bool numeric = false,
  String? Function(String input)? check,
}) => Padding(
  padding: const EdgeInsets.symmetric(horizontal: 16),
  child: ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 52),
    child: Row(
      children: [
        Text(label, style: const TextStyle(color: _green, fontSize: 16)),
        Expanded(
          child: TextFormField(
            initialValue: initial,
            textAlign: TextAlign.right,
            keyboardType: numeric
                ? const TextInputType.numberWithOptions(decimal: true)
                : null,
            style: const TextStyle(color: _green, fontSize: 16),
            decoration: const InputDecoration(
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              filled: false,
              isDense: true,
            ),
            onChanged: change,
            validator: (value) {
              final input = value?.trim() ?? '';
              if (input.isEmpty) return '$label 항목을 입력해 주세요.';
              if (numeric && !(double.tryParse(input)?.isFinite ?? false)) {
                return '숫자를 입력해 주세요.';
              }
              return check?.call(input);
            },
          ),
        ),
        if (unit != null) ...[
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 36),
            child: Text(unit, style: _small.copyWith(fontSize: 15)),
          ),
        ],
      ],
    ),
  ),
);

// 목록 기호가 있는 안내 문장 한 줄.
Widget _bullet(List<InlineSpan> spans) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 5),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Padding(
        padding: EdgeInsets.fromLTRB(2, 9, 12, 0),
        child: CircleAvatar(radius: 2.5, backgroundColor: _muted),
      ),
      Expanded(
        child: Text.rich(
          TextSpan(
            style: const TextStyle(color: _muted, fontSize: 15, height: 1.5),
            children: spans,
          ),
        ),
      ),
    ],
  ),
);

Widget _action(String title, VoidCallback? onPressed, {Color color = _green}) =>
    SizedBox(
      width: double.infinity,
      height: 50,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: color,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        onPressed: onPressed,
        child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
      ),
    );

// 화면 아래에서 띄우는 거리. Figma는 화면 아래에서 131(탭 화면은 하단 탭 높이만큼 뺌).
void _toast(BuildContext context, String message, {bool tab = false}) =>
    showAppToast(context, message, bottom: tab ? 48 : 131);

/// 서버 공지 목록. 불러오는 중과 실패를 보여 준다.
class _ServerNotices extends StatefulWidget {
  const _ServerNotices({required this.builder});
  final Widget Function(List<Notice>) builder;

  @override
  State<_ServerNotices> createState() => _ServerNoticesState();
}

class _ServerNoticesState extends State<_ServerNotices> {
  late Future<List<Notice>> _request = fetchNotices();

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _request,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(
          child: Padding(
            padding: EdgeInsets.all(32),
            child: CircularProgressIndicator(),
          ),
        );
      }
      if (snapshot.data case final notices?) return widget.builder(notices);
      return Column(
        children: [
          const Text('공지를 불러오지 못했어요.'),
          TextButton(
            onPressed: () => setState(() {
              _request = fetchNotices();
            }),
            child: const Text('다시 시도'),
          ),
        ],
      );
    },
  );
}

const _notices = [
  (
    '연속 기록 보상이 생겼어요',
    '2026.10.13',
    '식단을 하루에 처음 기록하면 5P를 받고, 연속 기록 일수가 늘어나요. 물방울 모양의 연속 기록은 홈 상단 물방울 버튼에서 확인할 수 있어요.',
  ),
  (
    '상품 구매 포인트 적립 정책 변경 안내',
    '2026.10.10',
    '상품 구매 시 결제 금액의 1%가 포인트로 적립돼요. 적립된 포인트는 다음 주문부터 사용할 수 있어요.',
  ),
  (
    'Antifreeze 서비스를 시작해요',
    '2026.10.01',
    'Antifreeze와 함께 AI 맞춤 식단을 시작해 보세요. 식단 기록, 쇼핑, 크루까지 한곳에서 이어져요.',
  ),
];

const _faqs = [
  (
    '권장 칼로리는 어떻게 계산되나요?',
    '키, 몸무게, 나이, 성별로 기초대사량을 구하고 활동량을 곱해 하루 목표 칼로리를 계산해요. 프로필 · 신체 지표에서 정보를 바꾸면 바로 반영돼요.',
  ),
  (
    '포인트는 어떻게 모으고 쓰나요?',
    // [보강·하우정] 포인트 결제는 아직 없어서 안내를 실제 동작에 맞춘다
    '식단을 기록한 날마다 5P가 쌓여요. 포인트로 결제하는 기능은 아직 준비 중이에요.',
  ),
  ('연속 기록이 끊겼어요.', '하루 한 끼 이상 기록하지 않으면 연속 기록이 0일로 돌아가요. 다음 날부터 다시 쌓을 수 있어요.'),
  (
    // [보강·하우정] 건너뛰기·배송은 데모 쇼핑에 없어서 뺀다
    '정기 구독을 해지하려면?',
    '프로필 · 주문 · 구독 내역에서 구독 해지를 누르면 돼요. 지금은 모의 결제라 실제 배송이나 청구는 없어요.',
  ),
  (
    '크루를 나가고 싶어요.',
    '소셜의 내 크루 화면 오른쪽 위 메뉴에서 크루 탈퇴를 선택하면 돼요. 크루장은 먼저 크루를 삭제해야 해요.',
  ),
  (
    '불쾌한 게시물을 봤어요.',
    '게시물 오른쪽 위 메뉴에서 신고하거나 작성자를 차단할 수 있어요. 차단한 사용자는 프로필 · 차단한 사용자에서 확인해요.',
  ),
];

/// 공지·FAQ 시트 (Figma Overlay/프로필 시트): 제목, 보조 줄, 구분선, 본문, "확인".
void _infoSheet(BuildContext context, String title, String sub, String body) =>
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      barrierColor: const Color(0x730F1722),
      constraints: const BoxConstraints(maxWidth: 402),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: AppTheme.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 12),
              Text(title, style: _strong.copyWith(fontSize: 18, height: 1.3)),
              const SizedBox(height: 12),
              // Figma는 #9AAAA4(흰 배경에서 2.4:1)지만 글자 대비 4.5:1을 위해 공용 보조색을 쓴다.
              Text(sub, style: _small),
              const SizedBox(height: 12),
              const Divider(height: 1, color: AppTheme.border),
              const SizedBox(height: 12),
              // 글자를 크게 키우거나 화면이 작아도 넘치지 않게 본문만 스크롤한다.
              Flexible(
                child: SingleChildScrollView(
                  child: Text(
                    body,
                    style: const TextStyle(color: _green, fontSize: 15),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: _green,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () => Navigator.pop(context),
                  child: const Text(
                    '확인',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
