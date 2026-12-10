import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../core/api/auth_api.dart';
import '../../../core/api/crew_api.dart';
import '../../../core/api/record_api.dart' show refreshPoints, todayKst;
import '../../../core/navigation/app_routes.dart';
import '../../../core/state/avatars.dart';
import '../../../core/state/crew_refresh.dart';
import '../../../core/state/moderation.dart';
import '../../../core/state/my_posts.dart';
import '../../../core/state/user_data.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_overlays.dart';
import '../../shop/presentation/order_detail_screen.dart';
import 'crew_post_card.dart';
import 'crew_preview_screen.dart';
import 'post_detail_screen.dart';
import 'post_photo.dart';
import 'user_avatar.dart';
import 'user_profile_screen.dart';

const _ink = AppTheme.primary;
const _muted = AppTheme.muted;
const _tint = Color(0xFFEAF1ED);
const _blue = Color(0xFFE2F1F3);
// 크루 탐색 샘플(이름, 목표, 현재/최대 인원). 마지막 크루는 정원이 찼다.
const _crews = [
  (name: '칼로리 컷어스', goal: '-5kg 감량 | 밀키트 식단 위주', now: 3, max: 5),
  (name: '아침 단백질 클럽', goal: '근육 증가 | 완제품 식단 위주', now: 2, max: 6),
  (name: '직장인 도시락 크루', goal: '-3kg 감량 | 도시락 식단 위주', now: 4, max: 5),
  (name: '야식 끊기 챌린지', goal: '체중 유지 | 혼합 식단', now: 1, max: 4),
  (name: '주말 밀프렙 모임', goal: '-4kg 감량 | 밀키트 식단 위주', now: 4, max: 4),
];
const _gutter = EdgeInsets.symmetric(horizontal: 20);

// 크루 피드 샘플 게시물 (Figma SOC-03).
const _crewSamples = [
  (meta: '점심 · 2분 전 · 380 kcal', caption: '오운완 · 점심 380 kcal', time: '2분 전'),
  (
    meta: '저녁 · 1시간 전 · 410 kcal',
    caption: '단백질 채우기 성공 · 저녁 410 kcal',
    time: '1시간 전',
  ),
];

enum SocialView { crew, explore, feed }

class SocialTab extends StatefulWidget {
  const SocialTab({this.initialView = SocialView.feed, super.key});

  final SocialView initialView;

  @override
  State<SocialTab> createState() => _SocialTabState();
}

class _SocialTabState extends State<SocialTab> {
  late SocialView _view = widget.initialView;
  int? _pending;
  bool _applying = false; // 참가 신청·신청 취소 요청 중이면 버튼을 잠근다
  int? _joined;
  String? _created;
  String _description = '';
  int _capacity = 5;
  String _query = '';
  final _members = <String>['나']; // 내가 만든 크루의 크루원
  final _requests = [false, false, false, false];
  final _postStore = postStore;

  // 로그인하면 아래 서버 값이 기준이고, 로그인 전(예시 화면)은 위의 가짜 상태로 동작한다.
  MyCrew? _serverMine;
  bool _crewFailed = false;
  List<ServerCrew> _serverCrews = [];
  List<CrewMember> _serverMembers = [];

  @override
  void initState() {
    super.initState();
    myPosts.addListener(_onPosts);
    otherPosts.addListener(_onPosts);
    crewPosts.addListener(_onPosts);
    hiddenPosts.addListener(_onPosts);
    blockedUsers.addListener(_onPosts);
    crewRefresh.addListener(_onCrewRefresh);
    if (signedIn) {
      _loadCrew();
      _loadExplore();
    }
  }

  void _onPosts() => setState(() {});

  // 소셜 탭 밖에서 크루 인증 글을 올리면 연속 인증 수·리워드를 바로 다시 받는다
  void _onCrewRefresh() {
    if (signedIn) _loadCrew();
  }

  @override
  void dispose() {
    myPosts.removeListener(_onPosts);
    otherPosts.removeListener(_onPosts);
    crewPosts.removeListener(_onPosts);
    hiddenPosts.removeListener(_onPosts);
    blockedUsers.removeListener(_onPosts);
    crewRefresh.removeListener(_onCrewRefresh);
    super.dispose();
  }

  bool get _inCrew => signedIn
      ? _serverMine?.crew != null
      : _created != null || _joined != null;

  bool get _leader =>
      signedIn ? _serverMine?.role == 'LEADER' : _created != null;

  // 내 크루와 크루원을 서버에서 받는다. 실패하면 있던 화면을 그대로 두고, 처음이면 다시 시도 버튼을 보인다.
  Future<void> _loadCrew() async {
    try {
      final mine = await fetchMyCrew();
      final members = mine.crew == null ? <CrewMember>[] : await fetchMembers();
      if (!mounted) return;
      setState(() {
        _serverMine = mine;
        _serverMembers = members;
        _crewFailed = false;
      });
      inCrew.value = _inCrew;
      if (mine.crew == null) {
        crewPosts.value = [];
      } else {
        loadCrewPosts().catchError((_) {});
      }
    } catch (_) {
      if (mounted) setState(() => _crewFailed = true);
    }
  }

  Future<void> _loadExplore() async {
    try {
      final crews = await fetchCrews();
      if (mounted) setState(() => _serverCrews = crews);
    } catch (_) {
      // 목록은 새로고침 버튼으로 다시 받는다
    }
  }

  // 크루 소속이 바뀔 때마다 프로필 등 다른 화면이 볼 수 있게 알린다.
  void _setCrew(VoidCallback change) {
    setState(change);
    inCrew.value = _inCrew;
  }

  // 로그인하면 서버 값, 로그인 전은 Figma 예시(연속 5일·25P·앞의 두 명 인증).
  int get _weekReward => signedIn ? _serverMine?.weekReward ?? 0 : 25;

  String get _streakLabel {
    if (!signedIn) return '크루와 함께 연속 5일';
    if (_serverMembers.length < 2) return '크루원이 2명 이상이면 연속 인증이 시작돼요';
    final days = _serverMine?.streak ?? 0;
    // 0일은 어색해서 시작 방법을 알려 준다
    if (days == 0) return '오늘 모두 인증하면 크루 연속 1일이 시작돼요';
    return '크루와 함께 연속 $days일';
  }

  bool _certified(int i) => signedIn
      ? i < _serverMembers.length &&
            (_serverMine?.certifiedToday.contains(_serverMembers[i].userId) ??
                false)
      : i < 2;

  List<String> get _memberNames => signedIn
      ? [for (final m in _serverMembers) m.mine ? '나' : m.nickname]
      : _created != null
      ? _members
      : ['나', for (var i = 1; i < _crewSize.now; i++) '프로필 이름'];

  String get _crewTitle => signedIn
      ? _serverMine?.crew?.name ?? ''
      : _created ?? _crews[_joined ?? 0].name;

  ({int now, int max}) get _crewSize => signedIn
      ? (
          now: _serverMine?.crew?.members ?? 0,
          max: _serverMine?.crew?.maxMembers ?? 0,
        )
      : _created != null
      ? (now: _members.length, max: _capacity)
      : (now: _crews[_joined ?? 0].now, max: _crews[_joined ?? 0].max);

  String get _subtitle {
    if (signedIn) {
      final crew = _serverMine?.crew;
      if (crew == null) return '';
      return crew.intro.isEmpty ? crew.goal : '${crew.goal} | ${crew.intro}';
    }
    return _created != null
        ? (_description.isEmpty ? '크루 한 줄 소개' : _description)
        : _crews[_joined ?? 0].goal;
  }

  /// 탐색 카드. 로그인하면 서버의 크루, 아니면 예시 크루.
  List<({int id, String name, String goal, int now, int max})> get _cards =>
      signedIn
      ? [
          for (final c in _serverCrews)
            (
              id: c.id,
              name: c.name,
              goal: c.intro.isEmpty ? c.goal : '${c.goal} | ${c.intro}',
              now: c.members,
              max: c.maxMembers,
            ),
        ]
      : [
          for (final (i, c) in _crews.indexed)
            (id: i, name: c.name, goal: c.goal, now: c.now, max: c.max),
        ];

  /// 내 크루의 인증 글(서버가 새 글 먼저로 준다). 가린 글·차단한 사람의 글은 뺀다.
  List<MyPost> get _crewPosts => [
    for (final p in crewPosts.value)
      if (isPostVisible(p.id)) p,
  ];

  void _switch(SocialView view) {
    setState(() {
      _view = view;
      _query = '';
    });
    if (signedIn && view != SocialView.feed) {
      _loadCrew();
      _loadExplore();
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: DefaultTextStyle.merge(
      style: const TextStyle(color: _ink),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
            child: Row(
              children: [
                // 전체·크루를 항상 보이게(크루가 메뉴 안에 숨어 있으면 처음 쓰는 사람이 못 찾는다)
                _topTab('전체', _view == SocialView.feed, SocialView.feed),
                const SizedBox(width: 14),
                _topTab('크루', _view != SocialView.feed, SocialView.crew),
                if (_view == SocialView.feed) ...[
                  const SizedBox(width: 16),
                  Expanded(
                    child: _search(
                      '검색',
                      (value) => setState(() => _query = value),
                    ),
                  ),
                  IconButton(
                    tooltip: '게시물 올리기',
                    onPressed: _compose,
                    icon: const Icon(Icons.add_box_outlined, color: _ink),
                  ),
                ] else ...[
                  const Spacer(),
                  if (_inCrew)
                    AppMenu<String>(
                      tooltip: '크루 메뉴',
                      onSelected: _crewAction,
                      width: _leader ? 176 : 148,
                      items: !_leader
                          ? const [
                              AppMenuItem('leave', '크루 탈퇴하기', danger: true),
                            ]
                          : [
                              if (signedIn)
                                const AppMenuItem('edit', '크루 정보 수정'),
                              const AppMenuItem('requests', '신청 중인 크루원'),
                              const AppMenuItem('members', '크루원 목록'),
                              const AppMenuItem('leave', '크루 삭제', danger: true),
                            ],
                      child: const Padding(
                        padding: EdgeInsets.all(10),
                        child: Icon(Icons.more_horiz, color: _muted),
                      ),
                    ),
                ],
              ],
            ),
          ),
          if (_view != SocialView.feed)
            Padding(
              padding: _gutter,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: _tint,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Row(
                  children: [
                    _segment('내 크루', SocialView.crew),
                    _segment('크루 탐색', SocialView.explore),
                  ],
                ),
              ),
            ),
          Expanded(
            child: switch (_view) {
              SocialView.feed => _feed(),
              SocialView.explore => _explore(),
              SocialView.crew =>
                signedIn && _serverMine == null
                    ? _LoadOrRetry(failed: _crewFailed, onRetry: _loadCrew)
                    : _inCrew
                    ? signedIn
                          // 당겨서 새로고침: 크루 정보·연속 인증·리워드·크루원·인증 글을 다시 받는다
                          ? RefreshIndicator(
                              onRefresh: () => Future.wait([
                                _loadCrew(),
                                loadCrewPosts().catchError((_) {}),
                              ]),
                              child: _crew(),
                            )
                          : _crew()
                    : _empty(),
            },
          ),
        ],
      ),
    ),
  );

  Widget _topTab(String label, bool selected, SocialView view) => Semantics(
    button: true,
    selected: selected,
    child: InkWell(
      onTap: selected ? null : () => _switch(view),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            color: selected ? _ink : _muted.withValues(alpha: .55),
          ),
        ),
      ),
    ),
  );

  Widget _segment(String label, SocialView view) => Expanded(
    child: Semantics(
      button: true,
      selected: _view == view,
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Material(
          color: _view == view ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(11),
          child: InkWell(
            borderRadius: BorderRadius.circular(11),
            onTap: () => _switch(view),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _view == view ? _ink : _muted,
                  fontWeight: _view == view
                      ? FontWeight.bold
                      : FontWeight.normal,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _empty() => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 64),
      child: Column(
        children: [
          SvgPicture.asset(
            'assets/images/social_15.svg',
            width: 120,
            height: 138,
          ),
          const SizedBox(height: 14),
          const Text(
            '크루에 가입되지 않았습니다.',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          const Text('크루 탐색에서 크루에 가입하세요.', style: TextStyle(color: _muted)),
          const SizedBox(height: 28),
          _button('크루 탐색하기', () => _switch(SocialView.explore), pill: true),
        ],
      ),
    ),
  );

  Widget _explore() {
    final query = _query.trim();
    final cards = _cards;
    final shown = [
      for (var i = 0; i < cards.length; i++)
        if ('${cards[i].name} ${cards[i].goal}'.contains(query)) i,
    ];
    // 검색 칸과 새로고침은 목록을 스크롤해도 위에 남긴다.
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          child: Column(
            children: [
              _search(
                '크루 이름 또는 목표 검색',
                (value) => setState(() => _query = value),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: _refreshExplore,
                  icon: const Icon(Icons.refresh, size: 20),
                  label: const Text('새로고침'),
                ),
              ),
            ],
          ),
        ),
        Expanded(child: _exploreList(shown)),
      ],
    );
  }

  Widget _exploreList(List<int> shown) {
    final cards = _cards;
    // 검색하지 않았는데 크루가 하나도 없으면 첫 크루를 만들게 한다
    final noCrews = cards.isEmpty && _query.trim().isEmpty;
    return ListView(
      key: const PageStorageKey('crew-explore'),
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
      children: [
        if (noCrews)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 28),
            child: Column(
              children: [
                const Text(
                  '아직 크루가 없어요',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                const Text(
                  '크루를 만들고 함께 식단을 인증해 보세요.',
                  style: TextStyle(color: _muted),
                ),
                const SizedBox(height: 20),
                _button('첫 크루 만들기', _create, icon: Icons.add, pill: true),
              ],
            ),
          )
        else if (shown.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: Center(child: Text('검색 결과가 없어요.')),
          ),
        for (final (n, i) in shown.indexed)
          Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Expanded(
                      // 누르면 가입 전에 크루를 살펴본다(크루장·연속 인증·최근 인증 사진)
                      child: InkWell(
                        onTap: signedIn ? () => _preview(i) : null,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              cards[i].name,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              cards[i].goal,
                              style: const TextStyle(
                                color: _muted,
                                fontSize: 13,
                              ),
                            ),
                            Text(
                              '${cards[i].now}/${cards[i].max}명',
                              style: const TextStyle(
                                color: _muted,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: _applyLabel(i) == '가입 완료'
                            ? _tint
                            : _blue,
                        foregroundColor: _ink,
                      ),
                      onPressed: _applying ? null : () => _apply(i),
                      child: Text(_applyLabel(i)),
                    ),
                  ],
                ),
              ),
              if (n < shown.length - 1)
                const Divider(height: 1, color: AppTheme.border),
            ],
          ),
        if (!noCrews) ...[
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 40),
            child: _button('크루 생성', _create, icon: Icons.add, pill: true),
          ),
        ],
      ],
    );
  }

  String _applyLabel(int i) {
    if (signedIn) {
      final crew = _serverCrews[i];
      if (crew.status == 'JOINED') return '가입 완료';
      if (crew.status == 'PENDING') return '신청 취소'; // 눌러서 취소(서버 연동 시 제안값)
      if (crew.members >= crew.maxMembers) return '정원 마감';
      return '참가 신청';
    }
    if (_joined == i) return '가입 완료';
    if (_pending == i) return '신청 대기';
    if (_crews[i].now >= _crews[i].max) return '정원 마감';
    return '참가 신청';
  }

  Future<void> _preview(int i) async {
    final go = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => CrewPreviewScreen(
          crewId: _serverCrews[i].id,
          action: _applyLabel(i),
        ),
      ),
    );
    if (go == true && mounted && !_applying) await _apply(i);
  }

  // 1인 1크루, 정원 마감이면 사유를 알려 준다(PRD 4.5 크루 탐색).
  Future<void> _apply(int i) async {
    if (signedIn) {
      final crew = _serverCrews[i];
      if (crew.status == 'JOINED') return _switch(SocialView.crew);
      setState(() => _applying = true);
      try {
        if (crew.status == 'PENDING') {
          await cancelApplyRecord();
          if (mounted) showAppToast(context, '신청을 취소했어요.');
        } else {
          await applyCrewRecord(crew.id); // 사유 문구는 서버가 준다
          // [보강·하우정] 신청이 됐는지 알려 준다(예전엔 버튼 글자만 바뀜)
          if (mounted) showAppToast(context, '가입을 신청했어요.');
        }
        await Future.wait([_loadCrew(), _loadExplore()]);
      } on ApiException catch (e) {
        if (mounted) showAppToast(context, e.message);
      } finally {
        // 목록을 새로 받은 뒤에 풀어야 바뀐 버튼 상태로 다시 누를 수 있다
        if (mounted) setState(() => _applying = false);
      }
      return;
    }
    if (_joined == i) return _switch(SocialView.crew);
    if (_pending == i) return;
    if (_inCrew) {
      showAppToast(context, '이미 크루에 가입했어요. 탈퇴한 뒤 신청할 수 있어요.');
    } else if (_crews[i].now >= _crews[i].max) {
      showAppToast(context, '정원이 가득 찬 크루예요.');
    } else {
      setState(() => _pending = i); // 다른 크루에 신청 중이었다면 옮겨 신청한다.
    }
  }

  Future<void> _refreshExplore() async {
    if (signedIn) {
      final waiting = _serverMine?.applied != null;
      await Future.wait([_loadCrew(), _loadExplore()]);
      if (!mounted) return;
      showAppToast(
        context,
        waiting && _inCrew ? '크루장이 가입을 수락했어요.' : '목록을 새로 불러왔어요.',
      );
      return;
    }
    if (_pending == null) {
      showAppToast(context, '목록을 새로 불러왔어요.');
      return;
    }
    // 서버가 없어 크루장의 수락을 새로고침 때 받은 것으로 흉내 낸다(임시).
    _setCrew(() {
      _joined = _pending;
      _pending = null;
    });
    showAppToast(context, '크루장이 가입을 수락했어요.');
  }

  Widget _crew() => ListView(
    key: const PageStorageKey('my-crew'),
    physics: const AlwaysScrollableScrollPhysics(), // 내용이 짧아도 당길 수 있게
    padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              _crewTitle,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
          ),
          // 인원을 누르면 크루장·크루원 전체 목록(크루원도 볼 수 있고, 추방은 크루장만)
          InkWell(
            onTap: () => _crewAction('members'),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${_crewSize.now}/${_crewSize.max}명 · ${_leader ? '크루장' : '크루원'}',
                    style: const TextStyle(color: _muted),
                  ),
                  const Icon(Icons.chevron_right, size: 18, color: _muted),
                ],
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 4),
      Text(_subtitle, style: const TextStyle(color: _muted)),
      ...[
        const SizedBox(height: 10),
        Row(
          children: [
            ExcludeSemantics(
              child: SvgPicture.asset(
                'assets/images/social_flame.svg',
                width: 12,
                height: 17.5,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              _streakLabel,
              style: const TextStyle(color: _muted, fontSize: 13),
            ),
          ],
        ),
      ],
      const SizedBox(height: 10),
      _button(
        '오늘 식단 인증하기',
        () => _compose(crew: true),
        icon: Icons.camera_alt_outlined,
      ),
      const SizedBox(height: 24),
      ...[
        InkWell(
          onTap: () => showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('리워드 규칙'),
              content: Text(
                '이번 주 크루 리워드는 $_weekReward / 300P예요.\n\n'
                '· 크루 식단 인증(하루 첫 인증) 5P\n'
                '· 크루원 전원 인증 20P\n'
                '· 크루 7일 연속 인증 50P\n\n'
                '크루 리워드는 하루 100P, 주간(월~일) 300P까지 쌓여요.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('닫기'),
                ),
              ],
            ),
          ),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  '리워드 규칙',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              Text(
                '이번 주 $_weekReward / 300P',
                style: const TextStyle(color: _muted),
              ),
              const Icon(Icons.chevron_right, color: _muted),
            ],
          ),
        ),
        const SizedBox(height: 8),
        LinearProgressIndicator(
          value: _weekReward / 300,
          minHeight: 6,
          color: const Color(0xFF49B3C5),
          backgroundColor: AppTheme.border,
          borderRadius: BorderRadius.circular(6),
        ),
        const SizedBox(height: 16),
      ],
      Wrap(
        spacing: 17,
        runSpacing: 10,
        children: [
          for (var i = 0; i < _memberNames.length; i++)
            InkWell(
              onTap: () => _crewAction('members'),
              child: Column(
                children: [
                  _avatar(
                    26,
                    highlighted: _certified(i),
                    name: signedIn ? _memberNames[i] : null,
                    userId: signedIn ? _serverMembers[i].userId : null,
                  ),
                  const SizedBox(height: 5),
                  Text(
                    _memberNames[i],
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
      const SizedBox(height: 20),
      if (signedIn && _crewPosts.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            children: [
              const Text(
                '아직 인증 글이 없어요',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              const Text(
                '오늘 먹은 식단 사진으로 첫 인증을 남겨 보세요.',
                style: TextStyle(color: _muted, fontSize: 13),
              ),
              const SizedBox(height: 14),
              _button('첫 인증하기', () => _compose(crew: true), pill: true),
            ],
          ),
        ),
      // 로그인하면 서버의 크루 인증 글(내 글 + 크루원 글)
      for (final post in signedIn ? _crewPosts : const <MyPost>[]) ...[
        CrewPostCard(
          postId: post.id,
          photoIndex: post.id.abs() % 15,
          author: post.id < 0 ? '나' : authorOf(post.id),
          shortName: post.id < 0
              ? '나'
              : authorOf(post.id).substring(
                  0,
                  authorOf(post.id).length < 2 ? authorOf(post.id).length : 2,
                ),
          meta: '${post.meal} · ${post.time} · ${post.visibility}',
          caption: post.caption,
          time: post.time,
          userId: postAuthorIds[post.id],
          store: _postStore,
          onOpen: () => _openPost(
            post.id.abs() % 15,
            postId: post.id,
            caption: post.caption,
            time: post.time,
          ),
        ),
        const SizedBox(height: 28),
      ],
      // 내가 올린 게시물이 맨 위, 그다음 크루원 게시물(예시는 로그인 전에만).
      for (final post in myPosts.value.where((p) => p.crew && !signedIn)) ...[
        CrewPostCard(
          postId: post.id,
          photoIndex: -post.id % 15,
          author: '나',
          shortName: '나',
          meta: '${post.meal} · 방금 · ${post.visibility}',
          caption: post.caption,
          time: '방금 전',
          store: _postStore,
          onOpen: () => _openPost(
            -post.id % 15,
            postId: post.id,
            caption: post.caption,
            time: '방금 전',
          ),
        ),
        const SizedBox(height: 28),
      ],
      for (final (i, post) in _crewSamples.indexed)
        if (!signedIn && isPostVisible(i)) ...[
          CrewPostCard(
            postId: i,
            photoIndex: i,
            author: '김민지',
            shortName: '민지',
            meta: post.meta,
            caption: post.caption,
            time: post.time,
            store: _postStore,
            onOpen: () => _openPost(i),
          ),
          const SizedBox(height: 28),
        ],
    ],
  );

  Widget _feed() {
    final query = _query.trim();
    // 비공개·크루만 공개인 내 글도 내게는 보인다. 로그인하면 남의 공개 글과 섞어
    // 새 글 먼저(서버 번호가 클수록 최근) 보여 주고, 로그인 전은 내 글 다음에 Figma 샘플.
    // 글 내용이나 작성자 닉네임으로 찾는다
    bool hit(MyPost p) =>
        query.isEmpty ||
        p.caption.contains(query) ||
        (p.id < 0 ? userProfile['name'] ?? '' : authorOf(p.id)).contains(query);
    final posts = [
      for (final p in myPosts.value)
        if (hit(p)) p,
      for (final p in otherPosts.value)
        if (isPostVisible(p.id) && hit(p)) p,
    ];
    if (signedIn) {
      posts.sort((a, b) => serverIdOf(b.id)!.compareTo(serverIdOf(a.id)!));
    }
    final samples = [
      if (!signedIn && '김민지 점심 식단'.contains(query))
        for (var i = 0; i < 15; i++)
          if (isPostVisible(i)) i,
    ];
    final grid = GridView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      key: const PageStorageKey('social-feed'),
      padding: const EdgeInsets.only(top: 6, bottom: 4),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 2,
        mainAxisSpacing: 2,
      ),
      itemCount: posts.length + samples.length,
      itemBuilder: (_, index) {
        if (index < posts.length) {
          final post = posts[index];
          final photo = post.id.abs() % 15;
          return _tappableTile(
            photo,
            () => _openPost(
              photo,
              postId: post.id,
              caption: post.caption,
              time: post.timeLabel,
            ),
            post.id,
          );
        }
        final sample = samples[index - posts.length];
        return _tappableTile(sample, () => _openPost(sample));
      },
    );
    // 글이 하나도 없으면 빈 격자 대신 안내한다(당겨서 새로고침은 그대로)
    final body = posts.isEmpty && samples.isEmpty
        ? _feedEmpty(searched: query.isNotEmpty)
        : grid;
    // 당겨서 새로고침: 다른 사람이 새로 올린 글을 받는다(로그인 후).
    return signedIn
        ? RefreshIndicator(
            onRefresh: () async {
              try {
                await loadPosts();
              } catch (_) {
                if (mounted) showAppToast(context, '불러오지 못했어요');
              }
            },
            child: body,
          )
        : body;
  }

  Widget _feedEmpty({required bool searched}) => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.fromLTRB(20, 64, 20, 24),
    children: [
      if (searched)
        const Center(child: Text('검색 결과가 없어요.'))
      else ...[
        const Center(
          child: Text(
            '아직 게시물이 없어요',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
        ),
        const SizedBox(height: 6),
        const Center(
          child: Text(
            '오늘 먹은 식단을 사진으로 남겨 보세요.',
            style: TextStyle(color: _muted),
          ),
        ),
        const SizedBox(height: 24),
        Center(
          child: _button('첫 게시물 올리기', _compose, icon: Icons.add, pill: true),
        ),
      ],
    ],
  );

  // 이미지가 InkWell을 가리지 않도록 탭 영역을 이미지 위에 겹친다.
  Widget _tappableTile(int index, VoidCallback onTap, [int? postId]) => Stack(
    children: [
      _FoodTile(index, postId),
      Positioned.fill(
        child: Semantics(
          button: true,
          label: '식단 게시물 보기',
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(onTap: onTap),
          ),
        ),
      ),
    ],
  );

  void _openPost(
    int photoIndex, {
    int? postId,
    String caption = '오운완',
    String time = '3분 전',
  }) => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => PostDetailScreen(
        photoIndex: photoIndex,
        postId: postId,
        caption: caption,
        time: time,
        store: _postStore,
      ),
    ),
  );

  Future<void> _create() async {
    if (_inCrew) {
      showAppToast(context, '이미 크루에 가입했어요. 탈퇴한 뒤 만들 수 있어요.');
      return;
    }
    final result = await Navigator.of(context)
        .push<({String name, String goal, String description, int capacity})>(
          MaterialPageRoute(builder: (_) => const CreateCrewScreen()),
        );
    if (result == null || !mounted) return;
    if (signedIn) {
      try {
        await createCrewRecord(
          name: result.name,
          goal: result.goal,
          intro: result.description,
          maxMembers: result.capacity,
        );
      } on ApiException catch (e) {
        if (mounted) showAppToast(context, e.message);
        return;
      }
      await _loadCrew();
      if (mounted) setState(() => _view = SocialView.crew);
      return;
    }
    _setCrew(() {
      _created = result.name;
      _description = result.description.isEmpty
          ? result.goal
          : result.description;
      _capacity = result.capacity;
      _members
        ..clear()
        ..add('나');
      _pending = null;
      _view = SocialView.crew;
    });
  }

  // 크루 인증이면 크루 글로, 전체 피드에서 올리면 크루와 무관한 글로 저장한다.
  Future<void> _compose({bool crew = false}) async {
    final result = await Navigator.of(context)
        .push<
          ({String caption, String meal, String visibility, Uint8List? photo})
        >(
          MaterialPageRoute(
            builder: (_) => SocialComposeScreen(inCrew: _inCrew, forCrew: crew),
          ),
        );
    if (result == null || !mounted) return;
    try {
      await addMyPost(
        caption: result.caption,
        meal: result.meal,
        visibility: result.visibility,
        crew: crew,
        photo: result.photo,
      );
    } on ApiException catch (e) {
      if (mounted) showAppToast(context, e.message);
      return;
    }
    if (mounted) showAppToast(context, '게시물을 올렸어요.');
    if (crew && signedIn) {
      _loadCrew(); // 연속 인증·이번 주 리워드·오늘 인증 표시
      refreshPoints().catchError((_) {}); // 크루 리워드가 잔액에 들어간다
    }
  }

  // 로그인하면 탈퇴·삭제·신청 수락·추방이 모두 서버에서 처리된다.
  Future<void> _serverCrewAction(String action) async {
    final crew = _serverMine?.crew;
    if (action == 'edit' && crew != null) {
      final result = await Navigator.of(context)
          .push<({String name, String goal, String description, int capacity})>(
            MaterialPageRoute(builder: (_) => CreateCrewScreen(initial: crew)),
          );
      if (result == null || !mounted) return;
      try {
        await updateCrewRecord(
          name: result.name,
          goal: result.goal,
          intro: result.description,
          maxMembers: result.capacity,
        );
      } on ApiException catch (e) {
        if (mounted) showAppToast(context, e.message); // 예: 현재 인원보다 작게
        return;
      }
      await _loadCrew();
      if (mounted) showAppToast(context, '크루 정보를 수정했어요.');
      return;
    }
    if (action == 'leave') {
      final leader = _leader;
      final confirmed = await showConfirmPopup(
        context,
        title: leader ? '크루를 삭제할까요?' : '크루를 탈퇴할까요?',
        message: leader ? '삭제하면 되돌릴 수 없어요.' : null,
        confirmLabel: leader ? '삭제하기' : '탈퇴하기',
      );
      if (!confirmed || !mounted) return;
      try {
        await (leader ? deleteCrewRecord() : leaveCrewRecord());
      } on ApiException catch (e) {
        if (mounted) showAppToast(context, e.message);
        return;
      }
      await _loadCrew();
      loadPosts().catchError((_) {}); // 크루 글의 연결이 끊긴 것을 반영
      if (!mounted) return;
      setState(() => _view = SocialView.crew);
      showAppToast(context, '크루를 ${leader ? '삭제' : '탈퇴'}했어요.');
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => action == 'requests'
            ? const CrewApplicantsPage()
            : _MembersPage(leader: _leader),
      ),
    );
    if (mounted) _loadCrew();
  }

  Future<void> _crewAction(String action) async {
    if (signedIn) return _serverCrewAction(action);
    if (action == 'leave') {
      final label = _created == null ? '탈퇴' : '삭제';
      final confirmed = await showConfirmPopup(
        context,
        title: _created == null ? '크루를 탈퇴할까요?' : '크루를 삭제할까요?',
        message: _created == null ? null : '삭제하면 되돌릴 수 없어요.',
        confirmLabel: '$label하기',
      );
      if (!confirmed || !mounted) return;
      detachCrewPosts();
      _setCrew(() {
        _created = null;
        _joined = null;
        _pending = null;
        _description = '';
        _members
          ..clear()
          ..add('나');
        _requests.fillRange(0, _requests.length, false);
        _view = SocialView.crew;
      });
      showAppToast(context, '크루를 $label했어요.');
      return;
    }
    final requests = action == 'requests';
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => StatefulBuilder(
          builder: (context, update) => _SocialPage(
            title: requests ? '신청 중인 크루원' : '크루원 목록',
            child: ListView(
              padding: _gutter,
              children: [
                for (
                  var i = 0;
                  i < (requests ? _requests.length : _memberNames.length);
                  i++
                )
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: _avatar(18),
                    title: Text(requests ? '프로필 이름' : _memberNames[i]),
                    trailing: requests
                        ? ActionChip(
                            label: Text(_requests[i] ? '가입 완료' : '대기 중'),
                            backgroundColor: _tint,
                            onPressed: _requests[i]
                                ? null
                                : () {
                                    // 최대 인원을 넘겨 수락할 수 없다.
                                    if (_members.length >= _capacity) {
                                      showAppToast(context, '정원이 가득 찼어요.');
                                      return;
                                    }
                                    update(() {
                                      _requests[i] = true;
                                      _members.add('프로필 이름');
                                    });
                                  },
                          )
                        : _created == null
                        ? null
                        : ActionChip(
                            label: const Text(
                              '추방하기',
                              style: TextStyle(color: Color(0xFFBD564D)),
                            ),
                            backgroundColor: const Color(0xFFFBEAE7),
                            onPressed: () async {
                              final confirmed = await showConfirmPopup(
                                context,
                                title: '크루원을 추방하시겠습니까?',
                                confirmLabel: '추방하기',
                              );
                              if (confirmed && context.mounted) {
                                update(() => _members.removeAt(i));
                              }
                            },
                          ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (mounted) setState(() {});
  }
}

/// 알림을 눌렀을 때 갈 곳을 연다. 'crew/applicants'·'crew'·'crew/explore'·'post/<서버 번호>'·'order/<주문 번호>'.
Future<void> openNotificationLink(BuildContext context, String link) async {
  switch (link) {
    case final l when l.startsWith('order/'):
      final id = int.tryParse(l.substring('order/'.length));
      if (id == null) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => OrderDetailScreen(orderId: id)),
      );
    case 'crew/applicants':
      await Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => const CrewApplicantsPage()),
      );
    case 'crew':
      await Navigator.pushNamed(context, AppRoutes.crew);
    case 'crew/explore':
      await Navigator.pushNamed(context, AppRoutes.crewExplore);
    default:
      final id = int.tryParse(link.replaceFirst('post/', ''));
      if (id == null) return;
      // 반응 알림은 내 글에 온다. 아직 못 받았으면 한 번 받아 온다
      MyPost? find() {
        for (final p in myPosts.value) {
          if (p.id == -id) return p;
        }
        return null;
      }

      if (find() == null) {
        try {
          await loadPosts();
        } catch (_) {}
      }
      final post = find();
      if (!context.mounted) return;
      if (post == null) {
        showAppToast(context, '게시물을 찾을 수 없어요. 삭제됐을 수 있어요.');
        return;
      }
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => PostDetailScreen(
            photoIndex: post.id.abs() % 15,
            postId: post.id,
            caption: post.caption,
            time: post.timeLabel,
            store: postStore,
          ),
        ),
      );
  }
}

class CreateCrewScreen extends StatefulWidget {
  const CreateCrewScreen({this.initial, super.key});

  /// 있으면 크루 정보 수정 화면(값을 채워 두고 "저장")이 된다.
  final ServerCrew? initial;

  @override
  State<CreateCrewScreen> createState() => _CreateCrewScreenState();
}

class _CreateCrewScreenState extends State<CreateCrewScreen> {
  final _form = GlobalKey<FormState>();
  late String _name = widget.initial?.name ?? '';
  late String _goal = widget.initial?.goal ?? '';
  late String _description = widget.initial?.intro ?? '';
  late int _capacity = widget.initial?.maxMembers ?? 5;

  @override
  Widget build(BuildContext context) => _SocialPage(
    title: widget.initial == null ? '크루 생성' : '크루 정보 수정',
    action: _button(widget.initial == null ? '크루 생성' : '저장', () {
      if (_form.currentState!.validate()) {
        Navigator.pop(context, (
          name: _name.trim(),
          goal: _goal.trim(),
          description: _description.trim(),
          capacity: _capacity,
        ));
      }
    }),
    child: Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _field(
            '크루 이름 설정',
            '크루 이름을 입력하세요',
            initial: _name,
            onChanged: (value) => _name = value,
            validator: (value) {
              final name = (value ?? '').trim();
              if (name.isEmpty) return '크루 이름을 입력하세요';
              return name.length > 20 ? '크루 이름은 20자 이하로 입력하세요' : null;
            },
          ),
          _field(
            '크루 목표 설정',
            '예) 5kg 감량',
            initial: _goal,
            onChanged: (value) => _goal = value,
            validator: (value) {
              return (value ?? '').trim().length > 40
                  ? '크루 목표는 40자 이하로 입력하세요'
                  : null;
            },
          ),
          _field(
            '크루 소개',
            '크루를 한 줄로 소개해 주세요',
            lines: 3,
            initial: _description,
            onChanged: (value) => _description = value,
            validator: (value) => (value ?? '').trim().length > 100
                ? '크루 소개는 100자 이하로 입력하세요'
                : null,
          ),
          const Text('크루 인원 설정', style: TextStyle(fontWeight: FontWeight.bold)),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('최대 인원'),
            trailing: AppMenu<int>(
              tooltip: '최대 인원',
              width: 110,
              selected: _capacity,
              onSelected: (value) => setState(() => _capacity = value),
              items: [for (var n = 2; n <= 20; n++) AppMenuItem(n, '$n명')],
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('$_capacity명', style: const TextStyle(fontSize: 16)),
                    const Icon(Icons.keyboard_arrow_down, color: _muted),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class SocialComposeScreen extends StatefulWidget {
  const SocialComposeScreen({
    this.inCrew = false,
    this.forCrew = false,
    this.initialMeal,
    super.key,
  });

  /// 크루에 가입했는지. 아니면 "크루만 공개"를 고를 수 없다.
  final bool inCrew;

  /// 크루 식단 인증으로 올리는지(전체 피드에서 올리면 false).
  final bool forCrew;

  /// 처음 골라 둘 끼니(식단 저장 직후 [크루에 인증하기]). 없으면 점심.
  final String? initialMeal;

  @override
  State<SocialComposeScreen> createState() => _SocialComposeScreenState();
}

class _SocialComposeScreenState extends State<SocialComposeScreen> {
  String _visibility = '공개';
  late String _meal = meals.contains(widget.initialMeal)
      ? widget.initialMeal!
      : meals[1];
  String _caption = '';
  Uint8List? _photo;
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  /// 고른 끼니의 오늘 기록(없으면 null). 예: "김치찌개 · 244kcal (탄 30g · 단 12g · 지 8g)"
  String? get _todayRecord {
    final values = recordedMeals[todayKst()]?[_meal]?.values;
    if (values == null || values[0].trim().isEmpty) return null;
    return '${values[0]} · ${values[1]}kcal '
        '(탄 ${values[2]}g · 단 ${values[3]}g · 지 ${values[4]}g)';
  }

  // [보강·하우정] 불러온 줄. 다시 누르면 이 줄을 새 내용으로 바꿔서 글이 쌓이지 않는다
  String? _loaded;

  /// 고른 끼니의 기록을 글 맨 위에 넣고, 그 식단에 사진이 있으면 사진 칸에도 넣는다.
  Future<void> _loadRecord(String record) async {
    var rest = _caption.trim();
    if (_loaded case final old? when rest.startsWith(old)) {
      rest = rest.substring(old.length).trim();
    }
    setState(() {
      _loaded = record;
      _caption = rest.isEmpty ? record : '$record\n$rest';
      _text.text = _caption;
    });
    final slot = (todayKst(), _meal);
    var photo = mealPhotoCache[slot];
    final id = mealPhotoIds[slot];
    if (photo == null && id != null) {
      try {
        photo = await getBytes('/meals/$id/photo');
        if (photo != null) mealPhotoCache[slot] = photo;
      } catch (_) {} // 사진을 못 받아도 글은 불러왔다
    }

    if (photo != null && mounted) setState(() => _photo = photo);
  }

  Future<void> _pickPhoto() async {
    final camera = await showModalBottomSheet<bool>(
      context: context,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: const Text('사진 찍기'),
              onTap: () => Navigator.pop(context, true),
            ),
            ListTile(
              title: const Text('앨범에서 고르기'),
              onTap: () => Navigator.pop(context, false),
            ),
          ],
        ),
      ),
    );
    if (camera == null) return;
    try {
      final photo = await pickPostPhoto(camera);
      if (photo != null && mounted) setState(() => _photo = photo);
    } on PlatformException {
      if (mounted) {
        showAppToast(context, '사진을 가져오지 못했어요. 접근 권한을 확인해 주세요.');
      }
    }
  }

  Widget _picker<T>({
    required String title,
    required String tooltip,
    required T selected,
    required String label,
    required List<AppMenuItem<T>> items,
    required ValueChanged<T> onSelected,
  }) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(title),
    trailing: AppMenu<T>(
      tooltip: tooltip,
      width: 164,
      selected: selected,
      onSelected: onSelected,
      items: items,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: const TextStyle(fontSize: 16)),
            const Icon(Icons.keyboard_arrow_down, color: _muted),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => _SocialPage(
    title: widget.forCrew ? '식단 인증' : '새 게시물',
    action: _button(
      '업로드',
      _caption.trim().isEmpty
          ? null
          : () {
              // 식단 인증 = 사진 1장 + 끼니 + 한마디(PRD 4.5). 리워드가 걸려 있어 사진을 꼭 받는다
              if (widget.forCrew && _photo == null) {
                showAppToast(context, '크루 인증은 식단 사진이 필요해요.');
                return;
              }
              Navigator.pop(context, (
                caption: _caption.trim(),
                meal: _meal,
                visibility: _visibility,
                photo: _photo,
              ));
            },
    ),
    child: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Center(
          child: Semantics(
            button: true,
            label: '사진 추가',
            child: InkWell(
              onTap: _pickPhoto,
              borderRadius: BorderRadius.circular(18),
              child: Container(
                width: 138,
                height: 138,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: _tint,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: _photo == null
                    ? const Icon(Icons.add, size: 48, color: _muted)
                    : Image.memory(
                        _photo!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            const Icon(Icons.broken_image, color: _muted),
                      ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Center(
          child: Text(
            _photo != null
                ? '눌러서 사진 바꾸기'
                : widget.forCrew
                ? '식단 사진 추가 (필수)'
                : '업로드할 사진 추가',
            style: const TextStyle(color: _muted),
          ),
        ),
        const SizedBox(height: 24),
        _picker<String>(
          title: '끼니',
          tooltip: '끼니',
          selected: _meal,
          label: _meal,
          items: [for (final m in meals) AppMenuItem(m, m)],
          onSelected: (value) => setState(() => _meal = value),
        ),
        const Divider(),
        _picker<String>(
          title: '공개 설정',
          tooltip: '공개 설정',
          selected: _visibility,
          label: _visibility,
          items: [
            const AppMenuItem('공개', '공개'),
            const AppMenuItem('비공개', '비공개'),
            if (widget.inCrew) const AppMenuItem('크루만 공개', '크루만 공개'),
          ],
          onSelected: (value) => setState(() => _visibility = value),
        ),
        if (!widget.inCrew)
          const Padding(
            padding: EdgeInsets.only(bottom: 4),
            child: Text(
              '크루에 가입하면 "크루만 공개"를 고를 수 있어요.',
              style: TextStyle(color: _muted, fontSize: 12),
            ),
          ),
        if (_todayRecord case final record?)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _loadRecord(record),
              icon: const Icon(Icons.restaurant_outlined, size: 18),
              label: Text('오늘 $_meal 기록 불러오기'),
            ),
          ),
        const Divider(),
        TextField(
          controller: _text,
          onChanged: (value) => setState(() => _caption = value),
          minLines: 4,
          maxLines: 8,
          maxLength: 300, // 서버 제한과 같다
          decoration: const InputDecoration(
            hintText: '내용을 입력하세요.',
            border: InputBorder.none,
          ),
        ),
      ],
    ),
  );
}

class _SocialPage extends StatelessWidget {
  const _SocialPage({required this.title, required this.child, this.action});

  final String title;
  final Widget child;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    appBar: AppBar(
      backgroundColor: Colors.white,
      foregroundColor: _ink,
      centerTitle: true,
      title: Text(
        title,
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
      ),
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 402),
        child: Column(
          children: [
            Expanded(child: child),
            if (action != null)
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                  child: SizedBox(width: double.infinity, child: action),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _FoodTile extends StatelessWidget {
  const _FoodTile(this.index, [this.postId]);

  final int index;
  final int? postId;

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 1,
    child: PostPhoto(index: index, postId: postId),
  );
}

Widget _search(String hint, ValueChanged<String> onChanged) => TextField(
  key: ValueKey(hint),
  onChanged: onChanged,
  style: const TextStyle(fontSize: 14, color: _ink),
  decoration: InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(color: _muted, fontSize: 13),
    prefixIcon: const Icon(Icons.search, size: 20, color: _muted),
    fillColor: _tint,
    filled: true,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(vertical: 10),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(13),
      borderSide: BorderSide.none,
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(13),
      borderSide: BorderSide.none,
    ),
  ),
);

Widget _button(
  String label,
  VoidCallback? onPressed, {
  IconData? icon,
  bool pill = false,
}) => FilledButton(
  onPressed: onPressed,
  style: FilledButton.styleFrom(
    backgroundColor: _ink,
    foregroundColor: Colors.white,
    minimumSize: const Size(160, 48),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(pill ? 28 : 14),
    ),
  ),
  child: Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (icon != null) ...[Icon(icon, size: 20), const SizedBox(width: 8)],
      Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
    ],
  ),
);

Widget _field(
  String label,
  String hint, {
  int lines = 1,
  String? initial,
  ValueChanged<String>? onChanged,
  FormFieldValidator<String>? validator,
}) => Padding(
  padding: const EdgeInsets.only(bottom: 18),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      TextFormField(
        initialValue: initial,
        maxLines: lines,
        onChanged: onChanged,
        validator: validator,
        decoration: InputDecoration(hintText: hint),
      ),
    ],
  ),
);

Widget _avatar(
  double radius, {
  bool highlighted = false,
  String? name,
  int? userId,
}) => Container(
  padding: const EdgeInsets.all(2),
  decoration: BoxDecoration(
    shape: BoxShape.circle,
    border: Border.all(
      color: highlighted ? const Color(0xFF49B3C5) : Colors.transparent,
      width: 2,
    ),
  ),
  child: name == null
      ? CircleAvatar(
          radius: radius,
          backgroundColor: AppTheme.border,
          child: Icon(Icons.person, color: Colors.white, size: radius * 1.45),
        )
      : UserAvatar(label: initialOf(name), userId: userId, radius: radius),
);

/// 서버에서 불러오는 동안은 돌아가는 표시, 실패하면 다시 시도 버튼.
class _LoadOrRetry extends StatelessWidget {
  const _LoadOrRetry({required this.failed, required this.onRetry});

  final bool failed;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: failed
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('불러오지 못했어요.', style: TextStyle(color: _muted)),
              TextButton(onPressed: onRetry, child: const Text('다시 시도')),
            ],
          )
        : const CircularProgressIndicator(),
  );
}

/// 크루장의 "신청 중인 크루원". 수락하면 크루원이 되고, 거절하면 신청이 지워진다.
class CrewApplicantsPage extends StatefulWidget {
  const CrewApplicantsPage({super.key});

  @override
  State<CrewApplicantsPage> createState() => _ApplicantsPageState();
}

class _ApplicantsPageState extends State<CrewApplicantsPage> {
  List<Applicant>? _rows;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await fetchApplicants();
      if (mounted) {
        setState(() {
          _rows = rows;
          _failed = false;
        });
      }
    } on ApiException {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _act(Future<void> Function() call, String done) async {
    try {
      await call();
      if (mounted) showAppToast(context, done);
    } on ApiException catch (e) {
      if (mounted) showAppToast(context, e.message); // 예: 정원이 가득 찼어요
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) => _SocialPage(
    title: '신청 중인 크루원',
    child: _rows == null
        ? _LoadOrRetry(failed: _failed, onRetry: _load)
        : _rows!.isEmpty
        ? const Center(
            child: Text('신청한 크루원이 없어요.', style: TextStyle(color: _muted)),
          )
        : ListView(
            padding: _gutter,
            children: [
              for (final row in _rows!)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: _avatar(18, name: row.nickname, userId: row.userId),
                  title: Text(row.nickname),
                  onTap: () =>
                      openUserProfile(context, row.userId, row.nickname),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ActionChip(
                        label: const Text('수락'),
                        backgroundColor: _tint,
                        onPressed: () => _act(
                          () => acceptApplicant(row.userId),
                          '${row.nickname}님의 가입을 수락했어요.',
                        ),
                      ),
                      const SizedBox(width: 8),
                      ActionChip(
                        label: const Text('거절'),
                        onPressed: () => _act(
                          () => rejectApplicant(row.userId),
                          '${row.nickname}님의 신청을 거절했어요.',
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
  );
}

/// 크루원 목록. 크루장은 다른 크루원을 추방할 수 있다.
class _MembersPage extends StatefulWidget {
  const _MembersPage({required this.leader});

  final bool leader;

  @override
  State<_MembersPage> createState() => _MembersPageState();
}

class _MembersPageState extends State<_MembersPage> {
  List<CrewMember>? _rows;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await fetchMembers();
      if (mounted) {
        setState(() {
          _rows = rows;
          _failed = false;
        });
      }
    } on ApiException {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _kick(CrewMember member) async {
    final confirmed = await showConfirmPopup(
      context,
      title: '${member.nickname}님을 추방하시겠습니까?',
      message: '추방하면 이 크루원의 크루 인증 글은 크루에서 빠져요.',
      confirmLabel: '추방하기',
    );
    if (!confirmed || !mounted) return;
    try {
      await kickMember(member.userId);
      if (mounted) showAppToast(context, '${member.nickname}님을 추방했어요.');
    } on ApiException catch (e) {
      if (mounted) showAppToast(context, e.message);
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) => _SocialPage(
    title: '크루원 목록',
    child: _rows == null
        ? _LoadOrRetry(failed: _failed, onRetry: _load)
        : ListView(
            padding: _gutter,
            children: [
              for (final member in _rows!)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: _avatar(
                    18,
                    name: member.nickname,
                    userId: member.userId,
                  ),
                  title: Text(member.mine ? '나' : member.nickname),
                  onTap: () =>
                      openUserProfile(context, member.userId, member.nickname),
                  subtitle: member.role == 'LEADER' ? const Text('크루장') : null,
                  trailing: widget.leader && member.role != 'LEADER'
                      ? ActionChip(
                          label: const Text(
                            '추방하기',
                            style: TextStyle(color: Color(0xFFBD564D)),
                          ),
                          backgroundColor: const Color(0xFFFBEAE7),
                          onPressed: () => _kick(member),
                        )
                      : null,
                ),
            ],
          ),
  );
}
