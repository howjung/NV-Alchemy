import 'package:flutter/material.dart';

import '../../../core/api/auth_api.dart';
import '../../../core/api/record_api.dart';
import '../../../core/state/avatars.dart';
import '../../../core/state/moderation.dart';
import '../../../core/state/my_posts.dart';
import '../../../core/theme/app_theme.dart';
import 'post_detail_screen.dart';
import 'post_photo.dart';
import 'user_avatar.dart';

/// 작성자를 누르면 여는 사용자 프로필(사진·닉네임·크루·볼 수 있는 게시물).
Future<void> openUserProfile(BuildContext context, int userId, String name) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => UserProfileScreen(userId: userId, name: name),
      ),
    );

class UserProfileScreen extends StatefulWidget {
  const UserProfileScreen({
    required this.userId,
    required this.name,
    super.key,
  });

  final int userId;

  /// 불러오기 전에 제목에 쓸 이름.
  final String name;

  @override
  State<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends State<UserProfileScreen> {
  UserProfileInfo? _profile;
  List<MyPost>? _posts;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final profile = await fetchUserProfile(widget.userId);
      final rows = await fetchPosts('/posts/users/${widget.userId}');
      if (profile.hasPhoto) photoUsers.add(profile.id);
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _posts = [for (final r in rows) postFromServer(r)];
      });
    } on ApiException {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = _profile;
    final posts = [
      for (final p in _posts ?? const <MyPost>[])
        if (isPostVisible(p.id)) p,
    ];
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: Text(profile?.nickname ?? widget.name),
      ),
      body: profile == null
          ? Center(
              child: _failed
                  ? TextButton(onPressed: _load, child: const Text('다시 시도'))
                  : const CircularProgressIndicator(),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                    child: Row(
                      children: [
                        UserAvatar(
                          label: initialOf(profile.nickname),
                          userId: profile.id,
                          radius: 36,
                        ),
                        const SizedBox(width: 18),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                profile.nickname,
                                style: const TextStyle(
                                  color: AppTheme.primary,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                profile.crewName == null
                                    ? '소속 크루 없음'
                                    : '${profile.crewName} 크루',
                                style: const TextStyle(color: AppTheme.muted),
                              ),
                              Text(
                                '게시물 ${posts.length}',
                                style: const TextStyle(color: AppTheme.muted),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: AppTheme.border),
                  if (posts.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(40),
                      child: Center(
                        child: Text(
                          '볼 수 있는 게시물이 없어요.',
                          style: TextStyle(color: AppTheme.muted),
                        ),
                      ),
                    )
                  else
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      padding: const EdgeInsets.only(top: 2),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            crossAxisSpacing: 2,
                            mainAxisSpacing: 2,
                          ),
                      itemCount: posts.length,
                      itemBuilder: (_, i) => _tile(posts[i]),
                    ),
                ],
              ),
            ),
    );
  }

  Widget _tile(MyPost post) => Stack(
    children: [
      AspectRatio(
        aspectRatio: 1,
        child: PostPhoto(index: post.id.abs() % 15, postId: post.id),
      ),
      Positioned.fill(
        child: Semantics(
          button: true,
          label: '식단 게시물 보기',
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => PostDetailScreen(
                    photoIndex: post.id.abs() % 15,
                    postId: post.id,
                    caption: post.caption,
                    time: post.timeLabel,
                    store: postStore,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ],
  );
}
