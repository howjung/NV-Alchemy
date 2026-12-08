import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/api/auth_api.dart';
import '../../../core/state/my_posts.dart';

/// 게시물에 올릴 사진을 찍거나 고른다. 취소하면 null.
/// 긴 변 1280px·화질 85로 줄여 올린다(보통 1MB 아래, 서버 한도 5MB). 화질을 지정하면 아이폰 HEIC도 JPEG로 바뀐다(웹은 HEIC를 못 그린다).
/// 프로필 사진도 이 함수를 같이 쓴다.
// shortcut: 사진은 DB(무료 500MB)에 저장한다. 사진이 많아지면 파일 저장소(Supabase Storage)로 옮긴다
// 테스트에서 바꿔 끼운다.
Future<Uint8List?> Function(bool camera) pickPostPhoto = (camera) async {
  final file = await ImagePicker().pickImage(
    source: camera ? ImageSource.camera : ImageSource.gallery,
    maxWidth: 1280,
    maxHeight: 1280,
    imageQuality: 85,
  );
  return file?.readAsBytes();
};

/// 게시물 사진. 서버에 사진이 있으면 받아 보여 주고(한 번 받으면 기억해 둔다),
/// 사진이 없는 글·샘플·받는 중·실패하면 예시 그림을 보여 준다.
class PostPhoto extends StatefulWidget {
  const PostPhoto({required this.index, this.postId, super.key});

  final int index;
  final int? postId;

  @override
  State<PostPhoto> createState() => _PostPhotoState();
}

class _PostPhotoState extends State<PostPhoto> {
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(PostPhoto old) {
    super.didUpdateWidget(old);
    if (old.postId != widget.postId) _load();
  }

  Future<void> _load() async {
    final id = widget.postId;
    final serverId = id == null ? null : serverIdOf(id);
    if (id == null || serverId == null) return;
    if (!photoPosts.contains(id) || postPhotos.containsKey(id)) return;
    final bytes = await getBytes('/posts/$serverId/photo');
    if (bytes == null) return;
    postPhotos[id] = bytes;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final bytes = postPhotos[widget.postId];
    return bytes != null
        ? Image.memory(
            bytes,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            // 깨진 사진이면 예시 그림으로
            errorBuilder: (_, _, _) => _sample,
          )
        : _sample;
  }

  Widget get _sample => SvgPicture.asset(
    'assets/images/social_${widget.index}.svg',
    fit: BoxFit.cover,
  );
}
