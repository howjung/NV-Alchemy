import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../core/api/auth_api.dart';
import '../../../core/navigation/app_routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/antifreeze_widgets.dart';
import '../../../core/widgets/app_overlays.dart';
import '../../../core/widgets/app_screen_frame.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

// [보강·하우정] 다이나믹 스플래시 "아침의 물 한 잔": 맑은 하늘색 배경에 물방울이 톡 떨어져
// 탱글탱글 두 번 튀어 오르며 마스코트로 깨어나고(기지개 + 반짝임), 화면이 원형으로 번지며 다음 화면이 열린다.
// 로그인으로 갈 땐 마스코트가 로그인 로고 자리로 날아간다(Hero).
class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final _t = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1900),
  );

  static const _land = .28; // 첫 착지
  static const _bounce1 = .5; // 두 번째 착지
  static const _bounce2 = .62; // 세 번째 착지

  @override
  void initState() {
    super.initState();
    _start();
  }

  // 로그인을 되살리는 동안 스플래시를 로딩 화면으로 쓴다(새로고침 때 예시 데이터가 보이지 않게).
  Future<void> _start() async {
    final restored = await Future.wait([
      restoreSession().catchError((_) => false),
      _t.forward().orCancel.then((_) => true, onError: (_) => true),
    ]).then((r) => r.first);
    if (!mounted) return;
    final target = restored ? AppRoutes.home : AppRoutes.login;
    Navigator.pushReplacement(
      context,
      PageRouteBuilder<void>(
        settings: RouteSettings(name: target),
        transitionDuration: const Duration(milliseconds: 650),
        pageBuilder: (context, _, _) => AppRoutes.routes[target]!(context),
        // 화면 가운데에서 원이 번지며 다음 화면이 드러난다
        transitionsBuilder: (_, animation, _, child) => ClipPath(
          clipper: _CircleReveal(
            CurvedAnimation(
              parent: animation,
              curve: Curves.easeInOutCubic,
            ).value,
          ),
          child: child,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  // 0~1 구간 값
  static double _seg(double t, double a, double b) =>
      ((t - a) / (b - a)).clamp(0.0, 1.0);

  // 착지 순간에 짧게 1이 되는 펄스(납작해지는 정도)
  static double _pulse(double t, double at) =>
      (1 - (t - at).abs() / .05).clamp(0.0, 1.0);

  // 세로 위치: 낙하 → 큰 튐 → 작은 튐 → 정지
  double _y(double t, double fall) {
    if (t < _land) return -fall * (1 - math.pow(t / _land, 2));
    if (t < _bounce1) {
      final p = _seg(t, _land, _bounce1);
      return -70 * 4 * p * (1 - p);
    }
    if (t < _bounce2) {
      final p = _seg(t, _bounce1, _bounce2);
      return -22 * 4 * p * (1 - p);
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) => AppScreenFrame(
    figmaName: 'SPLASH',
    child: DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFF4FCFF), Color(0xFFD7F1F6), Color(0xFFB9E6EE)],
        ),
      ),
      child: AnimatedBuilder(
        animation: _t,
        builder: (context, _) {
          final t = _t.value;
          final height = MediaQuery.sizeOf(context).height;
          // 납작(+)·길쭉(-): 착지 때 납작, 떨어지는 동안 길쭉
          final squash =
              _pulse(t, _land) +
              .6 * _pulse(t, _bounce1) +
              .3 * _pulse(t, _bounce2) -
              (t < _land ? .18 * t / _land : 0);
          // 깨어나기: 첫 착지에서 물방울이 마스코트로 바뀌고, 다 튄 뒤 기지개(좌우로 흔들) + 반짝임
          final awake = _seg(t, _land, _land + .06);
          final pop = Curves.elasticOut.transform(_seg(t, _land, .46));
          final w = _seg(t, .64, .84);
          final wiggle = math.sin(w * math.pi * 4) * .09 * (1 - w);
          final title = Curves.easeOut.transform(_seg(t, .7, .95));
          return Stack(
            alignment: Alignment.center,
            children: [
              // 착지할 때마다 퍼지는 물결
              for (final (at, size) in [(_land, 1.0), (_bounce1, .6)])
                Transform.translate(
                  offset: const Offset(0, 66),
                  child: _ripple(
                    Curves.easeOutCubic.transform(_seg(t, at, at + .4)),
                    size,
                  ),
                ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Transform.translate(
                    offset: Offset(0, _y(t, height * .55)),
                    child: Transform(
                      alignment: Alignment.bottomCenter,
                      transform: Matrix4.diagonal3Values(
                        1 + .28 * squash,
                        1 - .28 * squash,
                        1,
                      )..rotateZ(wiggle),
                      child: SizedBox(
                        width: 120,
                        height: 138,
                        child: Stack(
                          alignment: Alignment.bottomCenter,
                          children: [
                            // 깨어나기 전: 얼굴 없는 맑은 물방울
                            Opacity(
                              opacity: 1 - awake,
                              child: const CustomPaint(
                                size: Size(48, 62),
                                painter: _DropPainter(),
                              ),
                            ),
                            Opacity(
                              opacity: awake,
                              child: Transform.scale(
                                scale: .7 + .3 * pop,
                                alignment: Alignment.bottomCenter,
                                child: Hero(
                                  tag: 'antifreeze-mascot',
                                  child: SvgPicture.asset(
                                    'assets/images/splash_mascot.svg',
                                    width: 120,
                                    height: 138,
                                  ),
                                ),
                              ),
                            ),
                            // 깨어날 때 톡톡 터지는 반짝임
                            for (final (i, dx, dy) in [
                              (0, -58.0, 18.0),
                              (1, 60.0, 4.0),
                              (2, 44.0, -50.0),
                            ])
                              Positioned(
                                left: 60 + dx - 8,
                                top: 40 + dy,
                                child: _sparkle(
                                  _seg(t, .68 + .05 * i, .82 + .05 * i),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  Opacity(
                    opacity: title,
                    child: Transform.translate(
                      offset: Offset(0, 12 * (1 - title)),
                      child: const Column(
                        children: [
                          Text(
                            'Antifreeze',
                            style: TextStyle(
                              color: AppTheme.primary,
                              fontSize: 36,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          SizedBox(height: 8),
                          Text(
                            '내 몸에 맞춘 AI식단, 크루와 함께 꾸준하게',
                            style: TextStyle(
                              color: AppTheme.muted,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    ),
  );

  Widget _ripple(double p, double size) {
    final d = (30 + 300 * p) * size;
    return Opacity(
      opacity: p == 0 ? 0 : (1 - p) * .7,
      child: Container(
        width: d,
        height: d * .26,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(400),
          border: Border.all(color: AppTheme.accent, width: 2),
        ),
      ),
    );
  }

  Widget _sparkle(double p) => Opacity(
    opacity: p == 0 ? 0 : (p < .7 ? 1 : (1 - p) / .3),
    child: Transform.scale(
      scale: Curves.easeOutBack.transform(p),
      child: const Text(
        '✦',
        style: TextStyle(color: Color(0xFFFFC94D), fontSize: 18),
      ),
    ),
  );
}

/// 얼굴 없는 물방울(깨어나기 전 모습).
class _DropPainter extends CustomPainter {
  const _DropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final drop = Path()
      ..moveTo(w / 2, 0)
      ..cubicTo(w * .62, h * .25, w, h * .46, w, h * .68)
      ..arcToPoint(Offset(0, h * .68), radius: Radius.circular(w / 2))
      ..cubicTo(0, h * .46, w * .38, h * .25, w / 2, 0);
    canvas.drawPath(
      drop,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFDDF3FF), Color(0xFF7FB8F0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawOval(
      Rect.fromLTWH(w * .58, h * .5, w * .16, h * .14),
      Paint()..color = Colors.white.withValues(alpha: .8),
    );
  }

  @override
  bool shouldRepaint(_DropPainter old) => false;
}

/// 화면 가운데에서 [fraction]만큼 커진 원 모양으로 자른다(1이면 화면 전체).
class _CircleReveal extends CustomClipper<Path> {
  const _CircleReveal(this.fraction);

  final double fraction;

  @override
  Path getClip(Size size) => Path()
    ..addOval(
      Rect.fromCircle(
        center: size.center(Offset.zero),
        radius: size.longestSide * .75 * fraction,
      ),
    );

  @override
  bool shouldReclip(_CircleReveal old) => old.fraction != fraction;
}

final _emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();

  bool _busy = false; // 응답을 기다리는 동안 중복 요청을 막는다

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  // 실패 문구는 확정 전 임시(서버 메시지를 그대로 보여준다).
  Future<void> _login() async {
    if (_busy) return;
    if (!_emailPattern.hasMatch(_email.text.trim()) || _password.text.isEmpty) {
      showAppToast(context, '이메일과 비밀번호를 확인해 주세요');
      return;
    }
    setState(() => _busy = true);
    try {
      await login((email: _email.text.trim(), password: _password.text));
      if (mounted) Navigator.pushReplacementNamed(context, AppRoutes.home);
    } on ApiException catch (e) {
      if (mounted) showAppToast(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AppScreenFrame(
    figmaName: 'AUTH-03 로그인',
    child: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) => Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  16,
                  (constraints.maxHeight * .08).clamp(12.0, 72.0),
                  16,
                  12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 스플래시 마스코트가 이 자리로 날아온다
                    const Hero(
                      tag: 'antifreeze-mascot',
                      child: AntifreezeLogo(),
                    ),
                    const SizedBox(height: 20),
                    const Text(
                      '다시 만나서 반가워요',
                      style: TextStyle(
                        color: AppTheme.primary,
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      '로그인하고 오늘 식단을 이어서 기록해요.',
                      style: TextStyle(color: AppTheme.muted, fontSize: 14),
                    ),
                    const SizedBox(height: 20),
                    LabeledField(
                      label: '이메일',
                      hint: 'example@antifreeze.com',
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                    ),
                    const SizedBox(height: 16),
                    LabeledField(
                      label: '비밀번호',
                      hint: '비밀번호 입력',
                      controller: _password,
                      obscureText: true,
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () => Navigator.pushNamed(
                          context,
                          AppRoutes.passwordRecovery,
                        ),
                        child: const Text(
                          '비밀번호를 잊으셨나요?',
                          style: TextStyle(
                            color: AppTheme.accent,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                    PrimaryButton(
                      label: _busy ? '로그인 중…' : '로그인',
                      onPressed: _login,
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.center,
                children: [
                  const Text(
                    '아직 계정이 없나요?',
                    style: TextStyle(color: AppTheme.muted, fontSize: 14),
                  ),
                  TextButton(
                    onPressed: () =>
                        Navigator.pushNamed(context, AppRoutes.signUp),
                    child: const Text(
                      '회원가입',
                      style: TextStyle(
                        color: AppTheme.accent,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

const _emailDomains = [
  'naver.com',
  'gmail.com',
  'daum.net',
  'hanmail.net',
  'kakao.com',
  'nate.com',
];

/// 휴대폰 번호를 010-1234-5678 형식으로 맞춘다. 형식이 아니면 null.
String? formatPhone(String input) {
  final d = input.replaceAll(RegExp(r'[\s-]'), '');
  final m = RegExp(r'^(01[016789])(\d{3,4})(\d{4})$').firstMatch(d);
  return m == null ? null : '${m[1]}-${m[2]}-${m[3]}';
}

class SignUpScreen extends StatefulWidget {
  const SignUpScreen({super.key});

  @override
  State<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends State<SignUpScreen> {
  final _terms = [false, false, false];
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  final _phone = TextEditingController();
  String? _domain; // null이면 직접 입력

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    _phone.dispose();
    super.dispose();
  }

  // 도메인을 골랐어도 '@'까지 직접 쓰면 쓴 그대로 쓴다
  String get _fullEmail {
    final text = _email.text.trim();
    return _domain == null || text.contains('@') ? text : '$text@$_domain';
  }

  Future<void> _next() async {
    final pw = _password.text;
    final email = _fullEmail;
    final phone = formatPhone(_phone.text);
    final message = !_emailPattern.hasMatch(email)
        ? '이메일 주소를 확인해 주세요'
        : pw.length < 8 ||
              !pw.contains(RegExp(r'[A-Za-z]')) ||
              !pw.contains(RegExp(r'\d'))
        ? '비밀번호는 영문, 숫자 포함 8자 이상이에요'
        : pw != _confirm.text
        ? '비밀번호가 서로 달라요'
        : phone == null
        ? '휴대폰 번호를 확인해 주세요'
        : !(_terms[0] && _terms[1])
        ? '필수 약관에 동의해 주세요'
        : null;
    if (message != null) {
      showAppToast(context, message);
      return;
    }
    // 온보딩에서 가입하다 이메일이 겹치면 안내 문구를 들고 돌아온다.
    // shortcut: pushNamed<String>은 웹에서 경로 타입 검사에 걸려 이동하지 못한다(Route<dynamic> 캐스팅). Object?로 받고 문자열만 쓴다
    final error = await Navigator.pushNamed<Object?>(
      context,
      AppRoutes.onboardingProfile,
      arguments: (account: (email: email, password: pw), phone: phone),
    );
    if (mounted && error is String) showAppToast(context, error);
  }

  @override
  Widget build(BuildContext context) => AppScreenFrame(
    figmaName: 'AUTH-02 회원가입',
    child: Column(
      children: [
        ScreenTopBar(
          title: '이메일로 가입',
          backLabel: '로그인',
          onBack: () => Navigator.pop(context),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: LabeledField(
                        label: '이메일',
                        hint: _domain == null
                            ? 'example@antifreeze.com'
                            : '아이디',
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                      ),
                    ),
                    const SizedBox(width: 8),
                    AppMenu<String>(
                      tooltip: '이메일 도메인 선택',
                      width: 150,
                      selected: _domain ?? '',
                      onSelected: (v) =>
                          setState(() => _domain = v.isEmpty ? null : v),
                      items: [
                        for (final d in _emailDomains) AppMenuItem(d, '@$d'),
                        const AppMenuItem('', '직접 입력'),
                      ],
                      child: Container(
                        height: 52,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          border: Border.all(color: AppTheme.border),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _domain == null ? '직접 입력' : '@$_domain',
                              style: const TextStyle(color: AppTheme.primary),
                            ),
                            const Icon(Icons.expand_more, size: 20),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                LabeledField(
                  label: '비밀번호',
                  hint: '영문, 숫자 포함 8자 이상',
                  controller: _password,
                  obscureText: true,
                ),
                const SizedBox(height: 16),
                LabeledField(
                  label: '비밀번호 확인',
                  hint: '한 번 더 입력',
                  controller: _confirm,
                  obscureText: true,
                ),
                const SizedBox(height: 16),
                LabeledField(
                  label: '휴대폰 번호',
                  hint: '010-1234-5678',
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                ),
                const SizedBox(height: 18),
                const Text(
                  '약관 동의',
                  style: TextStyle(
                    color: AppTheme.primary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      CheckboxListTile(
                        value: _terms.every((checked) => checked),
                        onChanged: (value) => setState(
                          () => _terms.fillRange(
                            0,
                            _terms.length,
                            value ?? false,
                          ),
                        ),
                        title: const Text(
                          '전체 동의',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        controlAffinity: ListTileControlAffinity.leading,
                      ),
                      const Divider(height: 1, indent: 16, endIndent: 16),
                      _TermRow(
                        label: '서비스 이용약관 동의',
                        checked: _terms[0],
                        onTap: () => setState(() => _terms[0] = !_terms[0]),
                        required: true,
                      ),
                      _TermRow(
                        label: '개인정보 수집 · 이용 동의',
                        checked: _terms[1],
                        onTap: () => setState(() => _terms[1] = !_terms[1]),
                        required: true,
                      ),
                      _TermRow(
                        label: '마케팅 정보 수신 동의',
                        checked: _terms[2],
                        onTap: () => setState(() => _terms[2] = !_terms[2]),
                        required: false,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                PrimaryButton(label: '다음', onPressed: _next),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class _TermRow extends StatelessWidget {
  const _TermRow({
    required this.label,
    required this.checked,
    required this.required,
    required this.onTap,
  });
  final String label;
  final bool checked;
  final bool required;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: SizedBox(
      height: 52,
      child: Row(
        children: [
          const SizedBox(width: 16),
          Icon(
            checked ? Icons.check_box : Icons.check_box_outline_blank,
            color: checked ? AppTheme.accent : AppTheme.border,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(color: AppTheme.primary, fontSize: 15),
            ),
          ),
          Text(
            required ? '필수' : '선택',
            style: TextStyle(
              color: required ? AppTheme.accent : const Color(0xFF9AAAA4),
              fontSize: 13,
            ),
          ),
          const SizedBox(width: 16),
        ],
      ),
    ),
  );
}

class PasswordRecoveryScreen extends StatefulWidget {
  const PasswordRecoveryScreen({super.key});

  @override
  State<PasswordRecoveryScreen> createState() => _PasswordRecoveryScreenState();
}

class _PasswordRecoveryScreenState extends State<PasswordRecoveryScreen> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _sent = false;
  bool _busy = false;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() request, String? done) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await request();
      if (mounted && done != null) showAppToast(context, done);
    } on ApiException catch (e) {
      if (mounted) showAppToast(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() async {
    final email = _email.text.trim();
    if (!_emailPattern.hasMatch(email)) {
      showAppToast(context, '이메일 주소를 확인해 주세요.');
      return;
    }
    await _run(() async {
      await requestPasswordReset(email);
      _sent = true;
    }, _sent ? '코드를 다시 보냈어요' : null);
  }

  Future<void> _reset() async {
    final pw = _password.text;
    final message = !RegExp(r'^\d{6}$').hasMatch(_code.text.trim())
        ? '메일로 받은 6자리 숫자를 입력해 주세요'
        : pw.length < 8 ||
              !pw.contains(RegExp(r'[A-Za-z]')) ||
              !pw.contains(RegExp(r'\d'))
        ? '비밀번호는 영문, 숫자 포함 8자 이상이에요'
        : pw != _confirm.text
        ? '비밀번호가 서로 달라요'
        : null;
    if (message != null) {
      showAppToast(context, message);
      return;
    }
    await _run(() async {
      await confirmPasswordReset(_email.text.trim(), _code.text.trim(), pw);
      if (mounted) Navigator.pop(context);
    }, '비밀번호를 바꿨어요. 새 비밀번호로 로그인해 주세요');
  }

  @override
  Widget build(BuildContext context) => AppScreenFrame(
    figmaName: 'AUTH-04 비밀번호 찾기',
    child: Column(
      children: [
        ScreenTopBar(
          title: '비밀번호 재설정',
          backLabel: '로그인',
          onBack: () => Navigator.pop(context),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_sent) ...[
                  const SizedBox(height: 24),
                  const Center(
                    child: CircleAvatar(
                      radius: 36,
                      backgroundColor: Color(0xFFE4F2F4),
                      child: Icon(
                        Icons.check,
                        size: 38,
                        color: AppTheme.accent,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Center(
                    child: Text(
                      '메일을 보냈어요',
                      style: TextStyle(
                        color: AppTheme.primary,
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Center(
                    child: Text(
                      '${_email.text.trim()} 으로 6자리 코드를 보냈어요. 10분 안에 입력해 주세요.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppTheme.muted),
                    ),
                  ),
                  const SizedBox(height: 24),
                  LabeledField(
                    label: '인증 코드',
                    hint: '6자리 숫자',
                    controller: _code,
                    keyboardType: TextInputType.number,
                  ),
                  const SizedBox(height: 16),
                  LabeledField(
                    label: '새 비밀번호',
                    hint: '영문, 숫자 포함 8자 이상',
                    controller: _password,
                    obscureText: true,
                  ),
                  const SizedBox(height: 16),
                  LabeledField(
                    label: '새 비밀번호 확인',
                    hint: '한 번 더 입력',
                    controller: _confirm,
                    obscureText: true,
                  ),
                  const SizedBox(height: 24),
                  PrimaryButton(
                    label: _busy ? '바꾸는 중…' : '비밀번호 바꾸기',
                    onPressed: _reset,
                  ),
                  Center(
                    child: TextButton(
                      onPressed: _send,
                      child: const Text('메일이 오지 않았나요?  다시 보내기'),
                    ),
                  ),
                ] else ...[
                  const Text(
                    '가입한 이메일을 입력하면 비밀번호를 다시 설정할 수 있는 6자리 코드를 보내드려요.',
                    style: TextStyle(color: AppTheme.muted, fontSize: 14),
                  ),
                  const SizedBox(height: 18),
                  LabeledField(
                    label: '이메일',
                    hint: 'example@antifreeze.com',
                    keyboardType: TextInputType.emailAddress,
                    controller: _email,
                  ),
                  const SizedBox(height: 20),
                  PrimaryButton(
                    label: _busy ? '보내는 중…' : '코드 보내기',
                    onPressed: _send,
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
