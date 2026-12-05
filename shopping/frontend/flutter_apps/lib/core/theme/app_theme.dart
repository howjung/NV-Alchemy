import 'package:flutter/material.dart';

abstract final class AppTheme {
  static const primary = Color(0xFF12332A);
  static const accent = Color(0xFF1E8CA3);
  static const background = Color(0xFFF3F8F7);
  static const muted = Color(0xFF5B7068);
  static const border = Color(0xFFDCE9E6);
  // 흰 배경 위 글자·버튼 대비 5.4:1(Figma의 D9534F는 3.96:1이라 진하게 바꿈).
  static const danger = Color(0xFFC0392B);

  static ThemeData get light => ThemeData(
    useMaterial3: true,
    fontFamily: 'Noto Sans KR',
    scaffoldBackgroundColor: background,
    // 화면이 옆으로 밀려 열리지 않고 바로 열린다(사용자 요청).
    // shortcut: iOS의 밀어서 뒤로 가기도 같이 사라진다. 필요하면 iOS만 Cupertino 전환으로 되돌린다
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: _NoTransition(),
        TargetPlatform.iOS: _NoTransition(),
        TargetPlatform.macOS: _NoTransition(),
        TargetPlatform.windows: _NoTransition(),
        TargetPlatform.linux: _NoTransition(),
      },
    ),
    colorScheme: ColorScheme.fromSeed(
      seedColor: primary,
      surface: Colors.white,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      hintStyle: const TextStyle(color: Color(0xFF9AAAA4), fontSize: 15),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFF4FB6C9), width: 1.5),
      ),
    ),
  );
}

class _NoTransition extends PageTransitionsBuilder {
  const _NoTransition();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}
