import 'package:flutter/material.dart';

import '../../../core/api/auth_api.dart';
import '../../../core/state/avatars.dart';
import '../../../core/theme/app_theme.dart';

/// 사용자 아바타. 프로필 사진이 있으면 서버에서 한 번 받아 보여 주고, 없으면 [label] 글자를 쓴다.
class UserAvatar extends StatefulWidget {
  const UserAvatar({
    required this.label,
    this.userId,
    this.radius = 18,
    super.key,
  });

  final String label;
  final int? userId;
  final double radius;

  @override
  State<UserAvatar> createState() => _UserAvatarState();
}

class _UserAvatarState extends State<UserAvatar> {
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(UserAvatar old) {
    super.didUpdateWidget(old);
    if (old.userId != widget.userId) _load();
  }

  Future<void> _load() async {
    final id = widget.userId;
    if (id == null ||
        !photoUsers.contains(id) ||
        avatarPhotos.containsKey(id)) {
      return;
    }
    final bytes = await getBytes('/users/$id/photo');
    if (bytes == null) return;
    avatarPhotos[id] = bytes;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: avatarVersion,
    builder: (context, _, _) {
      final bytes = widget.userId == null ? null : avatarPhotos[widget.userId];
      return CircleAvatar(
        radius: widget.radius,
        backgroundColor: const Color(0xFFEAF1ED),
        backgroundImage: bytes == null ? null : MemoryImage(bytes),
        onBackgroundImageError: bytes == null ? null : (_, _) {},
        child: bytes == null
            ? Text(
                widget.label,
                style: TextStyle(
                  color: AppTheme.primary,
                  fontSize: widget.radius * .62,
                  fontWeight: FontWeight.w700,
                ),
              )
            : null,
      );
    },
  );
}

/// 아바타 안에 쓸 첫 글자.
String initialOf(String name) =>
    name.trim().isEmpty ? '?' : name.trim().characters.first;
