import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../core/api/auth_api.dart';
import '../../../core/api/record_api.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_overlays.dart';
import '../../../core/widgets/antifreeze_widgets.dart';
import '../../../core/widgets/app_screen_frame.dart';
import '../../social/presentation/social_tab.dart';

const _title = TextStyle(color: AppTheme.primary, fontWeight: FontWeight.bold);
const _detail = TextStyle(color: AppTheme.muted, fontSize: 13);
const _alerts = [
  ('오늘', '식단 기록으로 5P를 받았어요', '오늘 아침 식단을 기록했어요', '오전 8:12'),
  ('오늘', '7일 연속 기록! 금빛 테두리를 받았어요', '성장 보상에서 확인해 보세요', '오전 8:12'),
  ('어제', '기록이 끊겨 물방울이 얼었어요', '오늘 식단을 기록하면 다시 녹아요', '어제'),
  ('어제', '칼로리 컷어스 크루에 가입됐어요', '크루장이 신청을 수락했어요', '어제'),
  ('이전', '오늘 식단을 아직 기록하지 않았어요', '저녁 전에 한 끼만 담아도 돼요', '10월 19일'),
];

// 화면에 그리는 알림 한 줄. icon은 home_alert_N.svg의 N, key는 지울 때 쓰는 이름표.
typedef _Alert = ({
  Object key,
  int? id,
  String group,
  String title,
  String body,
  String time,
  int icon,
  bool unread,
  String? link,
});

// 로그인 전(개발자 지름길)에 보여 주는 예시 알림. 앞의 둘이 안 읽은 알림이다.
final _examples = [
  for (final (i, a) in _alerts.indexed)
    (
      key: 'example$i' as Object,
      id: null,
      group: a.$1,
      title: a.$2,
      body: a.$3,
      time: a.$4,
      icon: i,
      unread: i < 2,
      link: null,
    ),
];

// 0~4: home_alert_N.svg(포인트·연속·얼음·크루·알림), 5~7: 게시물 반응(좋아요·댓글·불꽃), 8: 주문·배송
Widget _alertIcon(int icon) => switch (icon) {
  8 => Container(
    width: 44,
    height: 44,
    decoration: const BoxDecoration(
      shape: BoxShape.circle,
      color: Color(0xFFE6F1F6),
    ),
    child: const Icon(
      Icons.local_shipping_outlined,
      size: 22,
      color: AppTheme.primary,
    ),
  ),
  5 || 6 || 7 => Container(
    width: 44,
    height: 44,
    padding: const EdgeInsets.all(11),
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: const [
        Color(0xFFFDECEF),
        Color(0xFFE6F1F6),
        Color(0xFFFFF4DE),
      ][icon - 5],
    ),
    child: SvgPicture.asset(
      'assets/images/social_${const ['like', 'comment', 'flame'][icon - 5]}.svg',
    ),
  ),
  _ => SvgPicture.asset(
    'assets/images/home_alert_$icon.svg',
    width: 44,
    height: 44,
  ),
};

// 서버 알림을 오늘/어제/이전으로 묶고 시각을 한국 시간으로 보여 준다.
_Alert _fromServer(AppNotification n, DateTime today) {
  final at = n.createdAt.toUtc().add(const Duration(hours: 9));
  final days = today.difference(DateTime(at.year, at.month, at.day)).inDays;
  final hour = at.hour % 12 == 0 ? 12 : at.hour % 12;
  return (
    key: n.id,
    id: n.id,
    group: days <= 0
        ? '오늘'
        : days == 1
        ? '어제'
        : '이전',
    title: n.title,
    body: n.body,
    time: days <= 0
        ? '${at.hour < 12 ? '오전' : '오후'} $hour:${at.minute.toString().padLeft(2, '0')}'
        : days == 1
        ? '어제'
        : '${at.month}월 ${at.day}일',
    // shortcut: 아이콘은 제목으로 고른다. 알림 종류가 늘면 서버에 kind를 둔다
    icon: switch (n.title) {
      '좋아요' => 5,
      '댓글' => 6,
      '불꽃' => 7,
      final t when t.startsWith('크루') => 3,
      final t when t.startsWith('주문이 ') || t.startsWith('배송이 ') => 8,
      final t when t.contains('연속') => 1,
      _ => 0,
    },
    unread: !n.isRead,
    link: n.link,
  );
}

/// 연속 기록 끊김 안내 (Figma H7). "기록하러 가기"를 누르면 true.
Future<bool> showFrozenPopup(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: .4),
      builder: (context) => Dialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: SizedBox(
          width: 298,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(15, 24, 15, 15),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SvgPicture.asset(
                  'assets/images/home_mascot_frozen.svg',
                  width: 95.7,
                  height: 121.7,
                ),
                const SizedBox(height: 12),
                Text('물방울이 얼었어요', style: _title.copyWith(fontSize: 17)),
                const SizedBox(height: 10),
                const Text(
                  '어제 기록을 놓쳐서 연속 기록이\n0일이 됐어요. 오늘 식단을 기록하면\n다시 녹아요.',
                  textAlign: TextAlign.center,
                  style: _detail,
                ),
                const SizedBox(height: 20),
                PrimaryButton(
                  label: '기록하러 가기',
                  onPressed: () => Navigator.pop(context, true),
                ),
              ],
            ),
          ),
        ),
      ),
    ) ??
    false;

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({
    this.unread = true,
    this.empty = false,
    this.onRead,
    super.key,
  });

  final bool unread;
  final bool empty;
  final VoidCallback? onRead;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  late bool _unread = widget.unread;
  // 로그인하면 서버 알림, 아니면 예시 알림. 왼쪽으로 밀면 빠진다.
  // shortcut: 예시 알림은 지워도 화면을 다시 열면 돌아온다
  late List<_Alert> _shown = signedIn ? [] : [..._examples];
  bool _loading = signedIn;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (signedIn) _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final today = todayKst();
      final rows = await fetchNotifications();
      if (!mounted) return;
      setState(() {
        _shown = [for (final n in rows) _fromServer(n, today)];
        _unread = rows.any((n) => !n.isRead);
        _loading = false;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
        });
      }
    }
  }

  Future<void> _readAll() async {
    if (signedIn) {
      try {
        await readAllNotifications();
      } on ApiException catch (e) {
        if (mounted) showAppToast(context, e.message);
        return;
      }
    }
    if (!mounted) return;
    setState(() => _unread = false);
    widget.onRead?.call();
  }

  // 누르면 그 알림만 읽음으로 바꾸고 관련 화면으로 간다
  Future<void> _open(_Alert alert) async {
    final id = alert.id;
    if (alert.unread && id != null) {
      final i = _shown.indexOf(alert);
      setState(
        () => _shown[i] = (
          key: alert.key,
          id: id,
          group: alert.group,
          title: alert.title,
          body: alert.body,
          time: alert.time,
          icon: alert.icon,
          unread: false,
          link: alert.link,
        ),
      );
      readNotification(id)
          .then((_) => refreshUnread())
          .catchError((_) {}); // 실패해도 이동은 한다(다음에 열면 다시 안 읽음으로 보인다)
    }
    await openNotificationLink(context, alert.link!);
  }

  Future<void> _delete(_Alert alert) async {
    setState(() => _shown.remove(alert));
    showAppToast(context, '알림을 삭제했어요');
    final id = alert.id;
    if (id == null) return;
    try {
      await deleteNotification(id);
    } on ApiException {
      if (!mounted) return;
      showAppToast(context, '삭제하지 못했어요. 다시 시도해 주세요');
      _load(); // 서버에 남은 알림을 다시 보여 준다
    }
  }

  @override
  Widget build(BuildContext context) => _DetailPage(
    title: '알림',
    action: widget.empty || _loading || _error != null || _shown.isEmpty
        ? null
        : TextButton(
            onPressed: _unread ? _readAll : null,
            child: const Text('모두 읽음'),
          ),
    children: _loading
        ? [
            const SizedBox(height: 155),
            const Center(child: CircularProgressIndicator()),
          ]
        : _error != null
        ? [
            const SizedBox(height: 155),
            Center(child: Text(_error!, style: _detail)),
            Center(
              child: TextButton(onPressed: _load, child: const Text('다시 시도')),
            ),
          ]
        : widget.empty || _shown.isEmpty
        ? [
            const SizedBox(height: 155),
            Center(
              child: SvgPicture.asset(
                'assets/images/notifications_mascot.svg',
                width: 120,
                height: 138,
              ),
            ),
            const SizedBox(height: 12),
            const Center(child: Text('아직 알림이 없어요', style: _title)),
            const SizedBox(height: 8),
            const Center(child: Text('식단을 기록하면 여기에서 알려 드려요.', style: _detail)),
          ]
        : [
            for (final (n, a) in _shown.indexed) ...[
              if (n == 0 || a.group != _shown[n - 1].group)
                Padding(
                  padding: EdgeInsets.only(top: n == 0 ? 8 : 22, bottom: 8),
                  child: Text(
                    a.group,
                    style: _detail.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
              Dismissible(
                key: ValueKey(a.key),
                direction: DismissDirection.endToStart,
                background: Container(
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: 20),
                  color: const Color(0xFFE5484D),
                  child: const Text(
                    '삭제',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                onDismissed: (_) => _delete(a),
                child: InkWell(
                  // 크루 신청이면 신청 중인 크루원, 반응이면 그 게시물로 간다
                  onTap: a.link == null ? null : () => _open(a),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _alertIcon(a.icon),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                a.title,
                                style: _title.copyWith(fontSize: 14),
                              ),
                              const SizedBox(height: 5),
                              Text(a.body, style: _detail),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(a.time, style: _detail.copyWith(fontSize: 11)),
                            if (_unread && a.unread) ...[
                              const SizedBox(height: 8),
                              const Icon(
                                Icons.circle,
                                size: 9,
                                color: Color(0xFF49B3C5),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const Divider(height: 1, color: AppTheme.border),
            ],
          ],
  );
}

class PointsHistoryScreen extends StatelessWidget {
  const PointsHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: pointsNotifier,
    builder: (context, points, _) => _build(points),
  );

  Widget _build(Points? points) {
    final now = DateTime.now();
    final month = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    // (내용, 날짜, 포인트). 로그인 전은 Figma 예시 내역.
    final rows = signedIn
        ? [
            for (final row in points?.history ?? const [])
              (
                row.reason,
                '${int.parse(row.date.substring(5, 7))}월 '
                    '${int.parse(row.date.substring(8))}일',
                row.amount,
              ),
          ]
        : [
            for (final (day, spent) in [
              (21, false),
              (20, false),
              (19, true),
              (19, false),
              (18, false),
              (17, false),
              (16, false),
            ])
              (spent ? '쇼핑 결제에 사용' : '식단 기록', '10월 $day일', spent ? -500 : 5),
          ];
    final monthly = signedIn
        ? (points?.history ?? const [])
              .where((row) => row.date.startsWith(month) && row.amount > 0)
              .fold(0, (sum, row) => sum + row.amount)
        : 120;
    return _DetailPage(
      title: '포인트',
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          constraints: const BoxConstraints(minHeight: 128),
          decoration: BoxDecoration(
            color: AppTheme.primary,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '내 포인트',
                      style: TextStyle(color: Color(0xFFBADDD8), fontSize: 13),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      pointsLabel(points),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 36,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF214B41),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '이번 달 +${thousands(monthly)}P',
                  style: const TextStyle(
                    color: Color(0xFFC5E6EA),
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 26),
        const Text('내역', style: _title),
        const SizedBox(height: 13),
        if (rows.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Text('식단을 기록하면 하루 한 번 5P가 쌓여요', style: _detail),
          ),
        for (final (reason, date, amount) in rows) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 13),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(reason, style: _title),
                      const SizedBox(height: 3),
                      Text(date, style: _detail),
                    ],
                  ),
                ),
                Text(
                  '${amount > 0 ? '+' : ''}${thousands(amount)}P',
                  style: _title.copyWith(
                    color: amount < 0 ? AppTheme.muted : AppTheme.primary,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppTheme.border),
        ],
      ],
    );
  }
}

class _DetailPage extends StatelessWidget {
  const _DetailPage({required this.title, required this.children, this.action});

  final String title;
  final List<Widget> children;
  final Widget? action;

  @override
  Widget build(BuildContext context) => AppScreenFrame(
    figmaName: title,
    child: ColoredBox(
      color: Colors.white,
      child: SafeArea(
        child: Column(
          children: [
            SizedBox(
              height: (70.0 - MediaQuery.paddingOf(context).top).clamp(
                0.0,
                70.0,
              ),
            ),
            Row(
              children: [
                IconButton(
                  tooltip: '뒤로',
                  onPressed: () => Navigator.maybePop(context),
                  icon: const Icon(Icons.chevron_left, color: AppTheme.primary),
                ),
                Expanded(
                  child: Text(title, style: _title.copyWith(fontSize: 26)),
                ),
                if (action != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: action,
                  ),
              ],
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
                children: children,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
