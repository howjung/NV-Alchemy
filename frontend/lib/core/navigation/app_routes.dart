import 'package:flutter/widgets.dart';

import '../../features/auth/presentation/auth_screens.dart';
import '../../features/home/presentation/home_detail_screens.dart';
import '../../features/home/presentation/home_screens.dart';
import '../../features/onboarding/presentation/onboarding_screens.dart';
import '../../features/profile/presentation/profile_screens.dart';
import '../../features/shop/presentation/order_history_screen.dart';
import '../../features/social/presentation/social_screens.dart';

// 앱에서 여는 경로만 둔다. 앱 안에서 열지 않던 경로(예전 가짜 쇼핑, 알림·기록·소셜·프로필 감싸기 등)는
// 정리하며 지웠다(목록은 CLAUDE.md "정리한 목록").
abstract final class AppRoutes {
  static const splash = '/';
  static const signUp = '/auth/sign-up';
  static const login = '/auth/login';
  static const passwordRecovery = '/auth/password-recovery';
  static const onboardingProfile = '/onboarding/profile';
  static const onboardingBodyGoal = '/onboarding/body-goal';
  static const home = '/home';
  static const points = '/home/points';
  static const crew = '/social/crew';
  static const crewExplore = '/social/crew-explore';
  // 새 주문 · 구독 내역(서버 주문·데모 구독).
  static const orderHistory = '/shop/orders';
  // 배송지·결제 수단은 프로필 메뉴에서 숨겼다. 다시 켤 때 쓰도록 경로와 화면은 남긴다.
  static const address = '/profile/address';
  static const payment = '/profile/payment';

  static final Map<String, WidgetBuilder> routes = {
    splash: (_) => const SplashScreen(),
    signUp: (_) => const SignUpScreen(),
    login: (_) => const LoginScreen(),
    passwordRecovery: (_) => const PasswordRecoveryScreen(),
    onboardingProfile: (_) => const ProfileOnboardingScreen(),
    onboardingBodyGoal: (_) => const BodyGoalOnboardingScreen(),
    home: (_) => const HomeDashboardScreen(),
    points: (_) => const PointsHistoryScreen(),
    crew: (_) => const CrewScreen(),
    crewExplore: (_) => const CrewExploreScreen(),
    // 프로필 "주문 · 구독 내역"과 탈퇴 화면 링크가 쓴다.
    orderHistory: (_) => const OrderHistoryScreen(),
    address: (_) => const AddressScreen(),
    payment: (_) => const PaymentScreen(),
  };
}
