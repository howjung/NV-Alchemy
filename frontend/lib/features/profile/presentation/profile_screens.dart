import 'package:flutter/widgets.dart';

import 'profile_tab.dart';

// 배송지·결제 수단은 프로필 메뉴에서 숨겼다. 다시 켤 때 쓰도록 경로(AppRoutes.address·payment)로만 연다.

class AddressScreen extends StatelessWidget {
  const AddressScreen({super.key});
  @override
  Widget build(BuildContext context) =>
      const ProfileTab(initialView: ProfileView.address);
}

class PaymentScreen extends StatelessWidget {
  const PaymentScreen({super.key});
  @override
  Widget build(BuildContext context) =>
      const ProfileTab(initialView: ProfileView.payment);
}
