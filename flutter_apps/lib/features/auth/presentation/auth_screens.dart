import 'dart:async';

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

// [보강·하우정] 다이나믹 스플래시: 물방울 마스코트가 떨어져 "퐁" 튕기고 물결이 퍼진 뒤,
// 그 물결이 화면 가득 번지며 다음 화면이 열린다. 로그인으로 갈 땐 마스코트가 로고 자리로 날아간다(Hero).
class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final _drop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  )..forward();

  // 0~0.4 낙하, 0.4~0.55 납작, 0.55~0.8 튕겨 복원, 0.42~1 물결
  late final _fall = CurvedAnimation(
    parent: _drop,
    curve: const Interval(0, .4, curve: Curves.easeInQuad),
  );
  late final _squash = TweenSequence<double>([
    TweenSequenceItem(tween: ConstantTween(0), weight: 40),
    TweenSequenceItem(
      tween: Tween(
        begin: 0.0,
        end: 1.0,
      ).chain(CurveTween(curve: Curves.easeOut)),
      weight: 15,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: 1.0,
        end: 0.0,
      ).chain(CurveTween(curve: Curves.elasticOut)),
      weight: 25,
    ),
    TweenSequenceItem(tween: ConstantTween(0), weight: 20),
  ]).animate(_drop);
  late final _ripple = CurvedAnimation(
    parent: _drop,
    curve: const Interval(.42, 1, curve: Curves.easeOutCubic),
  );
  late final _title = CurvedAnimation(
    parent: _drop,
    curve: const Interval(.6, .9, curve: Curves.easeOut),
  );

  @override
  void initState() {
    super.initState();
    _start();
  }

  // 로그인을 되살리는 동안 스플래시를 로딩 화면으로 쓴다(새로고침 때 예시 데이터가 보이지 않게).
  Future<void> _start() async {
    final restored = await restoreSession().catchError((_) => false);
    await _drop.forward().orCancel.catchError((_) {});
    if (!mounted) return;
    final target = restored ? AppRoutes.home : AppRoutes.login;
    Navigator.pushReplacement(
      context,
      PageRouteBuilder<void>(
        settings: RouteSettings(name: target),
        transitionDuration: const Duration(milliseconds: 650),
        pageBuilder: (context, _, _) => AppRoutes.routes[target]!(context),
        // "퐁": 화면 가운데에서 원이 번지며 다음 화면이 드러난다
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
    _drop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppScreenFrame(
    figmaName: 'SPLASH',
    child: ColoredBox(
      color: AppTheme.primary,
      child: AnimatedBuilder(
        animation: _drop,
        builder: (context, _) {
          final height = MediaQuery.sizeOf(context).height;
          final s = _squash.value;
          return Stack(
            alignment: Alignment.center,
            children: [
              // 떨어진 자리에서 퍼지는 물결 두 겹
              for (final lag in [0.0, .25])
                Transform.translate(
                  offset: const Offset(0, 64),
                  child: Opacity(
                    opacity:
                        ((1 - _ripple.value) * (_ripple.value > lag ? .5 : 0))
                            .clamp(0.0, 1.0),
                    child: Container(
                      width: 40 + 320 * (_ripple.value - lag).clamp(0.0, 1.0),
                      height:
                          (40 + 320 * (_ripple.value - lag).clamp(0.0, 1.0)) *
                          .28,
                      decoration: BoxDecoration(
                        shape: BoxShape.rectangle,
                        borderRadius: BorderRadius.circular(400),
                        border: Border.all(
                          color: const Color(0xFF8FD3E0),
                          width: 2,
                        ),
                      ),
                    ),
                  ),
                ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Transform.translate(
                    offset: Offset(0, -height * .6 * (1 - _fall.value)),
                    child: Transform(
                      alignment: Alignment.bottomCenter,
                      transform: Matrix4.diagonal3Values(
                        1 + .25 * s,
                        1 - .25 * s,
                        1,
                      ),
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
                  const SizedBox(height: 20),
                  Opacity(
                    opacity: _title.value,
                    child: Transform.translate(
                      offset: Offset(0, 12 * (1 - _title.value)),
                      child: const Column(
                        children: [
                          Text(
                            'Antifreeze',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 36,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          SizedBox(height: 8),
                          Text(
                            '내 몸에 맞춘 AI식단, 크루와 함께 꾸준하게',
                            style: TextStyle(
                              color: Color(0xFFE4F2F4),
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
