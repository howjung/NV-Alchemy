import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/api/auth_api.dart';
import '../../../core/api/record_api.dart';

import '../../../core/state/moderation.dart';
import '../../../core/state/my_posts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_overlays.dart';
import 'post_photo.dart';

/// 게시물 메뉴 항목. 내 글은 내용 수정·공개 범위 변경·삭제, 남의 글은 관심 없음·신고·차단.
List<AppMenuItem<String>> postMenuItems({required bool mine, int? postId}) =>
    mine
    ? [
        const AppMenuItem('edit', '내용 수정'),
        const AppMenuItem('meal', '끼니 변경'),
        if (signedIn) const AppMenuItem('photo', '사진 바꾸기'),
        for (final v in ['공개', '비공개', if (inCrew.value) '크루만 공개'])
          if (v != _mine(postId)?.visibility) AppMenuItem(v, '$v로 변경'),
        const AppMenuItem('delete', '삭제', danger: true),
      ]
    : const [
        AppMenuItem('hide', '관심 없음'),
        AppMenuItem('report', '신고하기'),
        AppMenuItem('block', '작성자 차단', danger: true),
      ];

/// 게시물 메뉴에서 고른 동작을 처리한다. 처리 후 [onDone]을 부른다
/// (상세 화면은 목록으로 돌아간다).
Future<void> handlePostMenu(
  BuildContext context, {
  required String action,
  required int postId,
  VoidCallback? onDone,
}) async {
  final author = authorOf(postId);
  switch (action) {
    case 'edit':
      final post = _mine(postId);
      if (post == null) return;
      final text = await showDialog<String>(
        context: context,
        builder: (_) => PostTextDialog(initial: post.caption),
      );
      if (text == null || !context.mounted) return;
      updateMyPost(postId, caption: text);
      showAppToast(context, '저장되었어요.');
    case 'meal':
      final post = _mine(postId);
      if (post == null) return;
      final meal = await showModalBottomSheet<String>(
        context: context,
        builder: (sheet) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final m in meals)
                ListTile(
                  title: Text(m),
                  trailing: m == post.meal ? const Text('현재') : null,
                  onTap: () => Navigator.pop(sheet, m),
                ),
            ],
          ),
        ),
      );
      if (meal == null || meal == post.meal || !context.mounted) return;
      updateMyPost(postId, meal: meal);
      showAppToast(context, '끼니를 "$meal"(으)로 바꿨어요.');
    case 'photo':
      final serverId = serverIdOf(postId);
      if (serverId == null) return;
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
        await uploadPostPhoto(serverId, bytes);
        postPhotos[postId] = bytes;
        photoPosts.add(postId);
        myPosts.value = [...myPosts.value]; // 목록 사진을 다시 그린다
      } on PlatformException {
        if (context.mounted) {
          showAppToast(context, '사진을 가져오지 못했어요. 접근 권한을 확인해 주세요.');
        }
        return;
      } on ApiException catch (e) {
        if (context.mounted) showAppToast(context, e.message);
        return;
      }
      if (context.mounted) showAppToast(context, '사진을 바꿨어요.');
    case '공개' || '비공개' || '크루만 공개':
      updateMyPost(postId, visibility: action);
      showAppToast(context, '공개 설정을 "$action"(으)로 바꿨어요.');
    case 'hide':
      hidePost(postId);
      showAppToast(context, '관심 없는 게시물로 표시했어요.');
    case 'report':
      if (reportedPosts.contains(postId)) {
        showAppToast(context, '이미 신고한 게시물이에요.');
        return;
      }
      final reason = await showModalBottomSheet<String>(
        context: context,
        backgroundColor: Colors.white,
        constraints: const BoxConstraints(maxWidth: 402),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (_) => const _ReportSheet(),
      );
      if (reason == null || !context.mounted) return;
      reportedPosts.add(postId);
      hidePost(postId); // 신고한 글은 내 화면에서도 가린다.
      showAppToast(context, '신고가 접수되었어요.');
    case 'block':
      final ok = await showConfirmPopup(
        context,
        title: '$author님을 차단할까요?',
        message: '차단하면 이 사용자의 게시물과 댓글이 보이지 않아요. 프로필 · 차단한 사용자에서 해제할 수 있어요.',
        confirmLabel: '차단하기',
      );
      if (!ok || !context.mounted) return;
      blockUser(author);
      showAppToast(context, '$author님을 차단했어요.');
    case 'delete':
      final ok = await showConfirmPopup(
        context,
        title: '게시물을 삭제할까요?',
        message: '삭제하면 되돌릴 수 없어요.',
        confirmLabel: '삭제하기',
      );
      if (!ok || !context.mounted) return;
      deleteMyPost(postId);
      showAppToast(context, '게시물을 삭제했어요.');
    default:
      return;
  }
  // [보강·하우정] 글이 사라지는 동작만 상세를 닫는다(수정·끼니·공개 범위·사진은 그 자리에서 바뀐 내용을 본다)
  if (const {'hide', 'report', 'block', 'delete'}.contains(action)) {
    onDone?.call();
  }
}

class _ReportSheet extends StatelessWidget {
  const _ReportSheet();

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '신고 사유를 선택해 주세요',
            style: TextStyle(
              color: AppTheme.primary,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          for (final reason in reportReasons)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(reason),
              trailing: const Icon(Icons.chevron_right, color: AppTheme.muted),
              onTap: () => Navigator.pop(context, reason),
            ),
        ],
      ),
    ),
  );
}

MyPost? _mine(int? id) {
  for (final p in myPosts.value) {
    if (p.id == id) return p;
  }
  return null;
}

// 게시물 내용 수정 다이얼로그. 빈 내용은 저장할 수 없다.
class PostTextDialog extends StatefulWidget {
  const PostTextDialog({required this.initial, super.key});

  final String initial;

  @override
  State<PostTextDialog> createState() => PostTextDialogState();
}

class PostTextDialogState extends State<PostTextDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('내용 수정'),
    content: TextField(
      controller: _controller,
      autofocus: true,
      minLines: 3,
      maxLines: 6,
      maxLength: 300, // 올릴 때와 같은 제한
      onChanged: (_) => setState(() {}),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('취소'),
      ),
      TextButton(
        onPressed: _controller.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, _controller.text.trim()),
        child: const Text('저장'),
      ),
    ],
  );
}
