import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../core/navigation/app_routes.dart';
import '../core/state/user_data.dart';
import '../core/theme/app_theme.dart';
import '../features/auth/presentation/auth_screens.dart';

class AntifreezeApp extends StatelessWidget {
  const AntifreezeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Antifreeze',
      locale: const Locale('ko'),
      supportedLocales: const [Locale('ko')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      debugShowCheckedModeBanner: false,
      // 웹(PC)에서 마우스로 끌어 스크롤·당겨서 새로고침이 되도록 마우스도 드래그 장치에 넣는다.
      scrollBehavior: const MaterialScrollBehavior().copyWith(
        dragDevices: {...PointerDeviceKind.values},
      ),
      theme: AppTheme.light,
      initialRoute: AppRoutes.splash,
      // 웹 새로고침은 주소(/home 등)로 바로 열려서 로그인을 되살리기 전에 화면이 뜬다. 항상 스플래시부터 시작한다.
      onGenerateInitialRoutes: (_) => [
        MaterialPageRoute<void>(builder: (_) => const SplashScreen()),
      ],
      // 화면을 오갈 때마다 저장한다(정보 수정·배송지·카드 등은 화면을 닫으며 끝난다).
      navigatorObservers: [_SaveObserver()],
      routes: AppRoutes.routes,
      onUnknownRoute: (_) =>
          MaterialPageRoute<void>(builder: (_) => const SplashScreen()),
    );
  }
}

class _SaveObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previous) =>
      saveUserData();
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previous) => saveUserData();
  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      saveUserData();
}
