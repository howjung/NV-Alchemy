import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/api/auth_api.dart';
import '../../../core/api/crew_api.dart';
import '../../../core/theme/app_theme.dart';

/// 크루 탐색에서 가입 전에 보는 크루 정보. [action]을 누르면 true를 돌려준다(신청은 부른 쪽이 한다).
class CrewPreviewScreen extends StatefulWidget {
  const CrewPreviewScreen({
    required this.crewId,
    required this.action,
    super.key,
  });

  final int crewId;

  /// 아래 버튼 글자(참가 신청·신청 취소·가입 완료·정원 마감).
  final String action;

  @override
  State<CrewPreviewScreen> createState() => _CrewPreviewScreenState();
}

class _CrewPreviewScreenState extends State<CrewPreviewScreen> {
  late Future<CrewPreview> _request = fetchCrewPreview(widget.crewId);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('크루 정보')),
    body: FutureBuilder<CrewPreview>(
      future: _request,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          final error = snapshot.error;
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(error is ApiException ? error.message : '불러오지 못했어요.'),
                TextButton(
                  onPressed: () => setState(
                    () => _request = fetchCrewPreview(widget.crewId),
                  ),
                  child: const Text('다시 시도'),
                ),
              ],
            ),
          );
        }
        final crew = snapshot.data;
        if (crew == null) {
          return const Center(child: CircularProgressIndicator());
        }
        const muted = TextStyle(color: AppTheme.muted, fontSize: 14);
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              crew.name,
              style: const TextStyle(
                color: AppTheme.primary,
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
            ),
            if (crew.goal.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(crew.goal, style: const TextStyle(fontSize: 15)),
            ],
            const SizedBox(height: 14),
            Text(
              '크루장 ${crew.leader ?? '-'} · ${crew.members}/${crew.maxMembers}명',
              style: muted,
            ),
            const SizedBox(height: 4),
            Text(
              crew.streak > 0
                  ? '전원 인증 ${crew.streak}일 연속'
                  : '아직 전원 인증 연속 기록이 없어요',
              style: muted,
            ),
            if (crew.intro.isNotEmpty) ...[
              const SizedBox(height: 18),
              Text(
                crew.intro,
                style: const TextStyle(fontSize: 15, height: 1.5),
              ),
            ],
            const SizedBox(height: 24),
            const Text(
              '최근 인증',
              style: TextStyle(
                color: AppTheme.primary,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 10),
            if (crew.photoPostIds.isEmpty)
              const Text('공개된 인증 사진이 아직 없어요.', style: muted)
            else
              GridView.count(
                crossAxisCount: 3,
                mainAxisSpacing: 4,
                crossAxisSpacing: 4,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  for (final id in crew.photoPostIds) _Photo(postId: id),
                ],
              ),
          ],
        );
      },
    ),
    bottomNavigationBar: SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        child: FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          onPressed: widget.action == '정원 마감'
              ? null
              : () => Navigator.pop(context, true),
          child: Text(widget.action),
        ),
      ),
    ),
  );
}

/// 미리보기 사진(서버 글 id → 받는 중이거나 받은 사진). 화면을 다시 그리거나 다시 열어도 한 번만 받는다.
/// 피드의 postPhotos는 앱 안의 글 id를 키로 써서 따로 둔다.
final _previewPhotos = <int, Future<Uint8List?>>{};

Future<Uint8List?> _previewPhoto(int postId) =>
    _previewPhotos[postId] ??= getBytes('/posts/$postId/photo').then(
      (bytes) {
        if (bytes == null) _previewPhotos.remove(postId); // 실패하면 다음에 다시 받는다
        return bytes;
      },
      onError: (Object _) {
        _previewPhotos.remove(postId);
        return null;
      },
    );

class _Photo extends StatelessWidget {
  const _Photo({required this.postId});

  final int postId;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(8),
    child: ColoredBox(
      color: AppTheme.border,
      child: FutureBuilder<Uint8List?>(
        future: _previewPhoto(postId),
        builder: (context, snapshot) => snapshot.data == null
            ? const SizedBox.expand()
            : Image.memory(snapshot.data!, fit: BoxFit.cover),
      ),
    ),
  );
}
