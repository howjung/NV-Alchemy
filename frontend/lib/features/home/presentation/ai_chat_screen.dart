import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../core/api/auth_api.dart';
import '../../../core/api/record_api.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_overlays.dart';
import '../../../core/widgets/app_screen_frame.dart';

const _violet = Color(0xFF5146D9); // AI 한마디 배지 색

/// 홈 AI 한마디를 누르면 열리는 식단 채팅. 대화는 저장하지 않아 화면을 닫으면 사라진다.
class AiChatScreen extends StatefulWidget {
  const AiChatScreen({
    this.mascot = 'assets/images/home_mascot.svg',
    this.tip,
    this.onOpenShop,
    super.key,
  });

  /// [보강·하우정] 홈 AI 한마디를 첫 말풍선과 예시 질문에 이어 쓴다. 없으면 기본 인사
  final AiTip? tip;

  /// [보강·하우정] 있으면 '쇼핑 추천 보기' 칩으로 채팅을 닫고 쇼핑 탭을 연다
  final VoidCallback? onOpenShop;

  /// 홈 히어로의 지금 모습(연속 기록 상태)을 그대로 코치 얼굴로 쓴다
  final String mascot;

  @override
  State<AiChatScreen> createState() => _AiChatScreenState();
}

class _AiChatScreenState extends State<AiChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _messages = <({String role, String text})>[];
  bool _waiting = false;
  int? _remaining;

  /// [보강·하우정] 예시 질문을 시간대와 오늘 AI 한마디에 맞춘다(한국 시간 기준)
  List<String> get _suggestions {
    final hour = DateTime.now().toUtc().add(const Duration(hours: 9)).hour;
    final tip = widget.tip;
    return [
      hour < 10
          ? '아침 메뉴 추천해줘'
          : hour < 15
          ? '점심 메뉴 추천해줘'
          : '오늘 저녁 추천해줘',
      tip == null ? '단백질 더 채우려면?' : '${tip.title}. 어떻게 하면 좋을까요?',
      '야식이 당길 때는?',
    ];
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send(String raw) async {
    final text = raw.trim();
    if (text.isEmpty || _waiting) return;
    setState(() {
      _messages.add((role: 'user', text: text));
      _waiting = true;
      _input.clear();
    });
    _toBottom();
    try {
      final answer = await askAiChat(_messages);
      if (!mounted) return;
      setState(() {
        _messages.add((role: 'model', text: answer.reply));
        _remaining = answer.remaining;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      // 답을 못 받은 질문은 지우고 입력칸에 돌려놓는다
      setState(() {
        _messages.removeLast();
        _input.text = text;
      });
      showAppToast(context, e.message);
    } finally {
      if (mounted) setState(() => _waiting = false);
    }
    _toBottom();
  }

  void _toBottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_scroll.hasClients) {
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  });

  @override
  Widget build(BuildContext context) => AppScreenFrame(
    figmaName: 'AI 식단 코치',
    child: Scaffold(
      backgroundColor: const Color(0xFFF4F7F6),
      body: SafeArea(
        child: Column(
          children: [
            // 알림·포인트 내역 같은 상세 화면과 같은 머리 위치·크기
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
                const Expanded(
                  child: Text(
                    'AI 식단 코치',
                    style: TextStyle(
                      color: AppTheme.primary,
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            Expanded(
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                children: [
                  Center(
                    child: SvgPicture.asset(
                      widget.mascot,
                      height: 110,
                      excludeFromSemantics: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _Bubble(
                    mine: false,
                    mascot: widget.mascot,
                    text: widget.tip == null
                        ? '오늘 기록과 목표를 보고 식단을 함께 고민해 드릴게요. 궁금한 걸 물어보세요.'
                        : '${widget.tip!.title}\n${widget.tip!.body}\n더 궁금한 건 편하게 물어보세요.',
                  ),
                  if (_messages.isEmpty)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final q in _suggestions)
                          ActionChip(
                            label: Text(q),
                            onPressed: () => _send(q),
                            backgroundColor: Colors.white,
                            side: const BorderSide(color: _violet),
                            labelStyle: const TextStyle(color: _violet),
                          ),
                        if (widget.onOpenShop != null)
                          ActionChip(
                            label: const Text('쇼핑 추천 보기 ›'),
                            onPressed: () {
                              Navigator.pop(context);
                              widget.onOpenShop!();
                            },
                            backgroundColor: const Color(0xFFEEEDFC),
                            side: BorderSide.none,
                            labelStyle: const TextStyle(color: _violet),
                          ),
                      ],
                    ),
                  for (final m in _messages)
                    _Bubble(
                      mine: m.role == 'user',
                      mascot: widget.mascot,
                      text: m.text,
                    ),
                  if (_waiting)
                    _Bubble(
                      mine: false,
                      mascot: widget.mascot,
                      text: '답변을 쓰고 있어요…',
                      muted: true,
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Text(
                'AI 답변은 참고용이에요. 건강 문제는 전문가와 상담하세요.'
                '${_remaining == null ? '' : ' · 오늘 남은 질문 $_remaining번'}',
                style: const TextStyle(color: AppTheme.muted, fontSize: 12),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 8, 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      maxLength: 500,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: _send,
                      decoration: const InputDecoration(
                        hintText: '식단에 대해 물어보세요',
                        counterText: '',
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '보내기',
                    onPressed: _waiting ? null : () => _send(_input.text),
                    icon: const Icon(Icons.send, color: _violet),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.mine,
    required this.mascot,
    required this.text,
    this.muted = false,
  });

  final bool mine;
  final String mascot;
  final String text;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final bubble = Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: mine ? _violet : Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: mine
              ? Colors.white
              : muted
              ? AppTheme.muted
              : AppTheme.primary,
          fontSize: 15,
          height: 1.4,
        ),
      ),
    );
    // 화면 폭은 AppScreenFrame이 정하므로 MediaQuery 대신 Flexible과 반대쪽 여백으로 폭을 제한한다
    return Padding(
      padding: EdgeInsets.only(
        bottom: 10,
        left: mine ? 48 : 0,
        right: mine ? 0 : 32,
      ),
      child: Row(
        mainAxisAlignment: mine
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // AI 답에는 히어로 얼굴을 붙인다
          if (!mine) ...[
            SvgPicture.asset(
              mascot,
              width: 34,
              height: 34,
              excludeFromSemantics: true,
            ),
            const SizedBox(width: 6),
          ],
          Flexible(child: bubble),
        ],
      ),
    );
  }
}
