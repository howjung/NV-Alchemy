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

// [보강·하우정] 다이나믹 스플래시 "아침의 물 한 잔"(1.9초).
// 마스코트 SVG를 몸통·눈·얼굴(볼·입) 레이어로 나눠(splash_body/eyes/face.svg),
// 몸통이 젤리처럼 늘어나고 납작해지는 동안 얼굴은 한 박자 늦게 따라오고(팔로우 스루),
// 눈을 감은 채 떨어져 튀어 오르며 눈을 뜨고 깜빡인다. 뒤에는 빛무리, 착지마다 바닥 물결 2겹,
// 자리를 잡으면 AI 스캔 링이 훑고 물방울·반짝임 입자가 피어오른다.
// 끝나면 원형으로 번지며 다음 화면이 열리고, 로그인으로 갈 땐 마스코트가 로고 자리로 날아간다(Hero).
class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  // '동작 줄이기'가 켜진 기기에서는 Flutter가 애니메이션을 5% 길이로 줄인다.
  // 스플래시는 몇 초짜리 브랜드 연출이라 그 설정과 상관없이 원래 속도로 보여 준다.
  late final _t = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3200),
    animationBehavior: AnimationBehavior.preserve,
  );

  // 타임라인(0~1)
  static const _land1 = .26, _land2 = .46, _land3 = .58;
  static const _lag = .035; // 얼굴이 몸통보다 늦게 따라오는 시간

  @override
  void initState() {
    super.initState();
    _start();
  }

  // 로그인을 되살리는 동안 스플래시를 로딩 화면으로 쓴다(새로고침 때 예시 데이터가 보이지 않게).
  Future<void> _start() async {
    final session = restoreSession().catchError((_) => false);
    // 웹은 그림을 늦게 받아서, 바로 시작하면 빈 화면 동안 연출 시간이 흘러가 버린다.
    // 스플래시 그림과 로그인 로고(마스코트가 날아갈 자리)를 다 받은 뒤 한 번 그리고 시작한다.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    await Future.wait([
      for (final part in ['body', 'face', 'eyes'])
        SvgAssetLoader('assets/images/splash_$part.svg').loadBytes(context),
      precacheImage(
        const AssetImage('assets/images/antifreeze_character.png'),
        context,
      ),
    ]).catchError((_) => <Object>[]);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final restored = await Future.wait([
      session,
      // 연출이 끝난 뒤 완성된 화면을 잠깐 보여 주고 넘어간다
      _t.forward().orCancel.then(
        (_) => Future.delayed(const Duration(milliseconds: 900), () => true),
        onError: (_) => true,
      ),
    ]).then((r) => r.first);
    if (!mounted) return;
    final target = restored ? AppRoutes.home : AppRoutes.login;
    Navigator.pushReplacement(
      context,
      _PreservedRoute<void>(
        settings: RouteSettings(name: target),
        transitionDuration: const Duration(milliseconds: 900),
        pageBuilder: (context, _, _) => AppRoutes.routes[target]!(context),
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

  static double _seg(double t, double a, double b) =>
      ((t - a) / (b - a)).clamp(0.0, 1.0);

  static double _pulse(double t, double at, [double w = .05]) =>
      (1 - (t - at).abs() / w).clamp(0.0, 1.0);

  // 납작(+)·길쭉(-). 떨어지고 튀어 오르는 동안은 길쭉, 착지 순간은 납작.
  static double _squash(double t) {
    if (t < 0) return 0;
    final air = t < _land1
        ? -.22 * _seg(t, 0, _land1)
        : t < _land2
        ? -.10 * math.sin(math.pi * _seg(t, _land1, _land2))
        : t < _land3
        ? -.04 * math.sin(math.pi * _seg(t, _land2, _land3))
        : 0.0;
    return air +
        _pulse(t, _land1) +
        .55 * _pulse(t, _land2, .04) +
        .25 * _pulse(t, _land3, .035);
  }

  // 세로 위치: 낙하 → 큰 튐 → 작은 튐 → 정지
  static double _y(double t, double fall) {
    if (t < _land1) return -fall * (1 - math.pow(_seg(t, 0, _land1), 2));
    if (t < _land2) {
      final p = _seg(t, _land1, _land2);
      return -56 * 4 * p * (1 - p);
    }
    if (t < _land3) {
      final p = _seg(t, _land2, _land3);
      return -16 * 4 * p * (1 - p);
    }
    return 0;
  }

  // 눈 뜬 정도: 감은 채 떨어지다 첫 튐 꼭대기에서 번쩍 뜨고, 자리 잡은 뒤 한 번 깜빡
  static double _eyes(double t) {
    if (t < .36) return .08;
    if (t < .44) {
      return .08 + .92 * Curves.easeOutBack.transform(_seg(t, .36, .44));
    }
    return 1 - .92 * _pulse(t, .74, .035);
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
          final fall = MediaQuery.sizeOf(context).height * .55;
          final s = _squash(t);
          // 얼굴은 몸통이 찌그러진 만큼 늦게 따라와 아래위로 출렁인다
          final faceDy = 9 * (_squash(t - _lag) - s);
          final w = _seg(t, _land3, .78);
          final wiggle = math.sin(w * math.pi * 3) * .07 * (1 - w);
          final title = Curves.easeOut.transform(_seg(t, .72, .95));
          final glow =
              .35 + .65 * Curves.easeOut.transform(_seg(t, _land1, .62));
          return Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: 320,
                height: 260,
                child: CustomPaint(
                  // 1층: 빛무리 + 바닥 물결 / 3층: AI 스캔 링 + 입자
                  painter: _SplashBackPainter(
                    glow: glow + .25 * _pulse(t, _land1, .12),
                    ripples: [
                      _seg(t, _land1, _land1 + .4),
                      _seg(t, _land1 + .07, _land1 + .47),
                      _seg(t, _land2, _land2 + .3) * .6,
                    ],
                  ),
                  foregroundPainter: _SplashScanPainter(
                    scan: _seg(t, .64, .9),
                    sparkle: _seg(t, .7, 1),
                  ),
                  child: Align(
                    alignment: const Alignment(0, .55),
                    child: Transform.translate(
                      offset: Offset(0, _y(t, fall)),
                      child: Transform(
                        alignment: Alignment.bottomCenter,
                        transform: Matrix4.rotationZ(wiggle)
                          ..scaleByDouble(1 + .26 * s, 1 - .26 * s, 1, 1),
                        // 2층: 마스코트(몸통 → 얼굴 → 눈)
                        child: Hero(
                          tag: 'antifreeze-mascot',
                          child: SizedBox(
                            width: 120,
                            height: 138,
                            child: Stack(
                              children: [
                                SvgPicture.asset(
                                  'assets/images/splash_body.svg',
                                  width: 120,
                                  height: 138,
                                ),
                                Transform.translate(
                                  offset: Offset(0, faceDy),
                                  child: SvgPicture.asset(
                                    'assets/images/splash_face.svg',
                                    width: 120,
                                    height: 138,
                                  ),
                                ),
                                Transform.translate(
                                  offset: Offset(0, faceDy * 1.2),
                                  child: Transform(
                                    alignment: const Alignment(
                                      0,
                                      -.158,
                                    ), // 눈 높이(viewBox y≈58)
                                    transform: Matrix4.diagonal3Values(
                                      1,
                                      _eyes(t),
                                      1,
                                    ),
                                    child: SvgPicture.asset(
                                      'assets/images/splash_eyes.svg',
                                      width: 120,
                                      height: 138,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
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
                        style: TextStyle(color: AppTheme.muted, fontSize: 14),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}

// 바닥 위치(캐릭터 발밑): 캔버스 높이 대비 비율
const _floor = .885;

/// 1층: 캐릭터 뒤 원형 빛무리와 착지 때 바닥에 퍼지는 물결.
class _SplashBackPainter extends CustomPainter {
  const _SplashBackPainter({required this.glow, required this.ripples});

  final double glow; // 빛무리 세기 0~1+
  final List<double> ripples; // 각 물결의 진행도 0~1

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * .55);
    final r = size.width * .5;
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: (.85 * glow).clamp(0.0, 1.0)),
            const Color(0xFFBFEAF5)
                .withValues(alpha: (.5 * glow).clamp(0.0, 1.0)),
            const Color(0x00BFEAF5),
          ],
          stops: const [0, .45, 1],
        ).createShader(Rect.fromCircle(center: center, radius: r)),
    );
    final floor = Offset(size.width / 2, size.height * _floor);
    for (final p in ripples) {
      if (p <= 0 || p >= 1) continue;
      final e = Curves.easeOutCubic.transform(p);
      final w = 40 + size.width * .9 * e;
      canvas.drawOval(
        Rect.fromCenter(center: floor, width: w, height: w * .22),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2 * (1 - p) + .6
          ..color = AppTheme.accent.withValues(alpha: .65 * (1 - p)),
      );
    }
  }

  @override
  bool shouldRepaint(_SplashBackPainter old) => true;
}

/// 3층: 자리를 잡은 캐릭터를 아래에서 위로 훑는 얇은 AI 스캔 링과, 주변에서 피어오르는 입자 4개.
class _SplashScanPainter extends CustomPainter {
  const _SplashScanPainter({required this.scan, required this.sparkle});

  final double scan; // 스캔 링 진행도 0~1
  final double sparkle; // 입자 진행도 0~1

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final bottom = size.height * _floor, top = bottom - 150;
    if (scan > 0 && scan < 1) {
      final e = Curves.easeInOutSine.transform(scan);
      final y = bottom - (bottom - top) * e;
      final fade = math.sin(math.pi * scan);
      canvas.drawOval(
        Rect.fromCenter(center: Offset(cx, y), width: 150, height: 26),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..shader = LinearGradient(
            colors: [
              const Color(0x006C63FF),
              const Color(0xFF6C63FF).withValues(alpha: .7 * fade),
              const Color(0xFF7FD3EA).withValues(alpha: .9 * fade),
              const Color(0x007FD3EA),
            ],
          ).createShader(Rect.fromLTWH(cx - 75, y - 13, 150, 26)),
      );
    }
    // (가로 위치, 시작 지연, 물방울인지)
    const particles = [
      (-74.0, 0.0, true),
      (70.0, .12, false),
      (-46.0, .25, false),
      (52.0, .35, true),
    ];
    for (final (dx, delay, drop) in particles) {
      final p = ((sparkle - delay) / .6).clamp(0.0, 1.0);
      if (p <= 0 || p >= 1) continue;
      final pos = Offset(
        cx + dx + 6 * math.sin(p * math.pi * 2),
        bottom - 30 - 110 * Curves.easeOut.transform(p),
      );
      final a = math.sin(math.pi * p);
      final paint = Paint()
        ..color = (drop ? const Color(0xFF7FC4F0) : const Color(0xFFFFC94D))
            .withValues(alpha: a);
      if (drop) {
        canvas.drawCircle(pos, 3.6, paint);
        canvas.drawCircle(
          pos.translate(-1, -1),
          1.1,
          Paint()..color = Colors.white.withValues(alpha: a),
        );
      } else {
        final r = 5 + 2 * a; // 네 갈래 반짝임
        final star = Path()
          ..moveTo(pos.dx, pos.dy - r)
          ..quadraticBezierTo(pos.dx, pos.dy, pos.dx + r, pos.dy)
          ..quadraticBezierTo(pos.dx, pos.dy, pos.dx, pos.dy + r)
          ..quadraticBezierTo(pos.dx, pos.dy, pos.dx - r, pos.dy)
          ..quadraticBezierTo(pos.dx, pos.dy, pos.dx, pos.dy - r);
        canvas.drawPath(star, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_SplashScanPainter old) => true;
}

/// 화면 가운데에서 [fraction]만큼 커진 원 모양으로 자른다(1이면 화면 전체).
/// 스플래시 → 다음 화면 전환(마스코트 비행 포함)도 '동작 줄이기'와 상관없이 원래 속도로.
class _PreservedRoute<T> extends PageRouteBuilder<T> {
  _PreservedRoute({
    required super.pageBuilder,
    required super.transitionsBuilder,
    required super.transitionDuration,
    super.settings,
  });

  @override
  AnimationController createAnimationController() => AnimationController(
    duration: transitionDuration,
    reverseDuration: reverseTransitionDuration,
    debugLabel: debugLabel,
    vsync: navigator!,
    animationBehavior: AnimationBehavior.preserve,
  );
}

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
