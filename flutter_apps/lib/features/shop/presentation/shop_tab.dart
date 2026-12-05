import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/api/auth_api.dart';
import '../../../core/api/record_api.dart' show todayKst;
import '../../../core/api/shop_api.dart';
import '../../../core/state/body_metrics.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_overlays.dart';
import '../../home/presentation/home_meal_sheet.dart'
    show HomeMeal, homeMealTypes;
import 'checkout_screens.dart';
import 'subscribe_screen.dart';

// 예전 쇼핑 탭(shopping/presentation/shopping_tab.dart)의 화면 배치를 그대로 쓰고,
// 내용은 서버에 등록된 상품과 AI 추천으로 채운다. 등록하지 않은 값(할인, 별점, 적합도 등)은 넣지 않는다.

const _green = AppTheme.primary;
const _muted = AppTheme.muted;
const _chip = Color(0xFFEAF1ED);
const _ai = Color(0xFF5146D9);
const _cyan = Color(0xFF49B3C5);
const _bold = TextStyle(fontWeight: FontWeight.w700);
const _caption = TextStyle(color: _muted, fontSize: 12);

const _allCategory = '전체 상품';
const _categories = ['식재료', '밀키트', '간식'];
const _sortAi = 'AI 추천순';
const _sortPrice = '낮은 가격순';

String _comma(num value) => value.round().toString().replaceAllMapped(
  RegExp(r'\B(?=(\d{3})+(?!\d))'),
  (_) => ',',
);

String _won(int value) => '${_comma(value)}원';

/// 상품 페이지를 연다. 열지 못하면 false (앱은 멈추지 않는다).
/// 웹에는 인앱 브라우저가 없어 브라우저 기본 동작(새 탭)으로 연다.
/// 웹은 버튼을 누른 직후에 열어야 팝업 차단을 피하므로 먼저 다른 확인을 하지 않는다.
@visibleForTesting
Future<bool> openProductPage(String url, LaunchMode mode) async {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'https') return false;
  if (kIsWeb) mode = LaunchMode.platformDefault;
  try {
    if (await launchUrl(uri, mode: mode)) return true;
  } catch (_) {
    // 아래에서 다른 방식으로 한 번 더 시도하거나 false
  }
  // 인앱 브라우저를 못 쓰는 기기면 외부 브라우저로 연다
  if (!kIsWeb && mode == LaunchMode.inAppBrowserView) {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }
  return false;
}

/// 쇼핑 탭: 서버에 등록된 상품 목록 + AI가 오늘 식단에 맞춰 고른 추천.
/// [active]가 처음 true가 될 때(탭을 처음 열 때) 불러온다.
/// [todayMeals]는 홈 화면과 같은 오늘 식단이라, AI 패널의 남은 양이 홈과 같은 숫자가 된다.
class ShopTab extends StatefulWidget {
  const ShopTab({this.active = true, this.todayMeals = const {}, super.key});
  final bool active;
  final Map<String, HomeMeal> todayMeals;

  @override
  State<ShopTab> createState() => _ShopTabState();
}

class _ShopTabState extends State<ShopTab> {
  List<ShopProduct>? _products;
  String? _productsError;
  bool _productsLoading = false;

  List<Recommendation>? _recs;
  String? _recsError;
  bool _recsLoading = false;

  // 서버 장바구니(배지·하단 장바구니 바)
  List<CartLine> _cart = const [];
  int? _adding; // 담는 중인 상품 id

  bool _started = false;
  String _query = '';
  String _category = _allCategory;
  String _sort = _sortAi;
  bool _aiOnly = false;

  @override
  void initState() {
    super.initState();
    if (widget.active) _start();
  }

  @override
  void didUpdateWidget(covariant ShopTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !_started) _start();
  }

  void _start() {
    _started = true;
    if (!signedIn) return;
    _loadProducts();
    _loadRecs();
    _loadCart();
  }

  Future<void> _refresh() =>
      Future.wait([_loadProducts(), _loadRecs(refresh: true), _loadCart()]);

  int get _cartCount => _cart.fold(0, (sum, l) => sum + l.quantity);

  int get _cartTotal => _cart.fold(
    0,
    (sum, l) => l.active ? sum + l.product.price * l.quantity : sum,
  );

  Future<void> _loadCart() async {
    if (!signedIn) return;
    try {
      final cart = await fetchCart();
      if (mounted) setState(() => _cart = cart);
    } catch (_) {
      // 배지만 못 바꾼다. 장바구니 화면에서 다시 불러온다
    }
  }

  Future<void> _addToCart(ShopProduct p) async {
    setState(() => _adding = p.id);
    try {
      final cart = await addToCart(p.id);
      if (!mounted) return;
      setState(() => _cart = cart);
      showAppToast(context, '장바구니에 담았어요');
    } catch (e) {
      if (mounted) showAppToast(context, _message(e, '장바구니에 담지 못했어요.'));
    }
    if (mounted) setState(() => _adding = null);
  }

  /// 장바구니·결제 화면은 전체 화면으로 열어 하단 탭바를 가린다(예전 동작). 돌아오면 장바구니를 다시 읽는다.
  Future<void> _push(Widget screen) async {
    await Navigator.of(context)
        .push(MaterialPageRoute<bool>(builder: (_) => screen));
    _loadCart();
  }

  static String _message(Object e, String fallback) => switch (e) {
    ApiException(status: 401) => '로그인이 만료됐어요. 다시 로그인해 주세요.',
    ApiException(:final message) => message,
    _ => fallback,
  };

  Future<void> _loadProducts() async {
    if (!signedIn || _productsLoading) return;
    setState(() {
      _productsLoading = true;
      if (_products == null) _productsError = null;
    });
    List<ShopProduct>? items;
    String? error;
    try {
      items = await fetchProducts();
    } catch (e) {
      error = _message(e, '상품을 불러오지 못했어요.');
    }
    if (!mounted) return;
    setState(() {
      _productsLoading = false;
      if (items != null) {
        _products = items;
        _productsError = null;
      } else if (_products == null) {
        _productsError = error; // 처음 불러오기 실패: 오류 화면
      }
    });
    // 이미 목록이 있으면 그대로 두고 안내만 한다
    if (items == null && _products != null && mounted) {
      showAppToast(context, error ?? '상품을 불러오지 못했어요.');
    }
  }

  Future<void> _loadRecs({bool refresh = false}) async {
    if (!signedIn || _recsLoading) return;
    setState(() {
      _recsLoading = true;
      _recsError = null;
    });
    List<Recommendation>? items;
    String? error;
    try {
      items = await fetchRecommendations(refresh: refresh);
    } catch (e) {
      error = _message(e, 'AI 추천을 불러오지 못했어요.');
    }
    if (!mounted) return;
    setState(() {
      _recsLoading = false;
      if (items != null) _recs = items;
      // 지난 추천이 있으면 그대로 두고 안내만 한다
      _recsError = items == null ? error : null;
    });
  }

  Future<void> _open(String url, LaunchMode mode) async {
    final opened = await openProductPage(url, mode);
    if (!opened && mounted) {
      showAppToast(context, '페이지를 열 수 없어요. 인터넷 연결을 확인해 주세요.');
    }
  }

  // ---- 화면 ----

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppTheme.background,
    child: SafeArea(
      bottom: false,
      child: Column(
        children: [
          ColoredBox(
            color: Colors.white,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 402),
                child: _header(),
              ),
            ),
          ),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 402),
                child: _body(),
              ),
            ),
          ),
          if (signedIn && _cartCount > 0) _cartBar(),
        ],
      ),
    ),
  );

  Widget _header() => Padding(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
    child: Column(
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                '쇼핑',
                style: TextStyle(
                  color: _green,
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (signedIn) ...[
              IconButton.outlined(
                tooltip: '새로 추천받기',
                onPressed: _recsLoading ? null : _refresh,
                icon: const Icon(Icons.refresh, color: _green),
              ),
              const SizedBox(width: 6),
              IconButton.outlined(
                tooltip: '장바구니',
                onPressed: () => _push(const CartScreen()),
                icon: Badge(
                  isLabelVisible: _cartCount > 0,
                  label: Text('$_cartCount'),
                  child: const Icon(Icons.shopping_bag_outlined, color: _green),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        _search(),
      ],
    ),
  );

  Widget _search() => LayoutBuilder(
    builder: (context, box) => RawAutocomplete<String>(
      optionsBuilder: (value) => value.text.isEmpty ? _categories : const [],
      onSelected: (value) => setState(() => _query = value),
      fieldViewBuilder: (context, controller, focusNode, onSubmitted) =>
          TextField(
            controller: controller,
            focusNode: focusNode,
            enabled: signedIn,
            onChanged: (value) => setState(() => _query = value),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search, color: _muted),
              hintText: '등록된 상품 이름·종류·판매처 검색',
              fillColor: _chip,
              isDense: true,
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(13),
                borderSide: BorderSide.none,
              ),
            ),
          ),
      optionsViewBuilder: (context, onSelected, options) => Align(
        alignment: Alignment.topLeft,
        child: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Material(
            color: Colors.white,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: AppTheme.border),
            ),
            child: SizedBox(
              width: box.maxWidth,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Text('추천 검색어', style: _caption),
                  ),
                  for (final option in options)
                    InkWell(
                      onTap: () => onSelected(option),
                      child: Container(
                        height: 44,
                        alignment: Alignment.centerLeft,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Text(
                          option,
                          style: const TextStyle(
                            color: _green,
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 6),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _body() {
    if (!signedIn) {
      return _notice(Icons.lock_outline, '로그인하면 등록 상품과 AI 추천을 볼 수 있어요.');
    }
    final products = _products;
    if (products == null) {
      if (_productsError case final error?) {
        return _notice(
          Icons.error_outline,
          error,
          action: FilledButton(onPressed: _start, child: const Text('다시 시도')),
        );
      }
      // 아직 탭을 열지 않았으면 아무것도 그리지 않는다(숨은 탭에서 스피너가 계속 돌지 않게)
      if (!_productsLoading) return const SizedBox.shrink();
      return const Center(
        child: SizedBox.square(
          dimension: 28,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }

    final recs = {for (final r in _recs ?? <Recommendation>[]) r.product.id: r};
    final recOrder = [
      for (final r in _recs ?? <Recommendation>[]) r.product.id,
    ];
    final words = _query.trim().split(RegExp(r'\s+'));
    final visible = [
      for (final p in products)
        if ((_category == _allCategory || _category == p.type) &&
            (!_aiOnly || recs.containsKey(p.id)) &&
            words.every('${p.name} ${p.type} ${p.seller}'.contains))
          p,
    ];
    if (_sort == _sortPrice) {
      visible.sort((a, b) => a.price.compareTo(b.price));
    } else {
      // AI 추천 상품을 추천 순서대로 먼저, 나머지는 등록 순서
      int rank(ShopProduct p) {
        final i = recOrder.indexOf(p.id);
        return i < 0 ? recOrder.length : i;
      }

      visible.sort((a, b) => rank(a).compareTo(rank(b)));
    }

    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        key: const PageStorageKey('shop-catalog'),
        // 결과가 없어도 당겨서 새로고침할 수 있게 항상 스크롤 가능
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
        children: [
          _aiPanel(),
          const SizedBox(height: 12),
          const Text('카테고리 선택', style: _caption),
          const SizedBox(height: 5),
          AppMenu<String>(
            tooltip: '카테고리 선택',
            width: 362,
            selected: _category,
            items: [
              for (final value in [_allCategory, ..._categories])
                AppMenuItem(value, value),
            ],
            onSelected: (value) => setState(() => _category = value),
            child: _panel([_menuLabel(_category, bold: true)]),
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  '상품 ${visible.length}개',
                  style: const TextStyle(color: _muted),
                ),
              ),
              AppMenu<String>(
                tooltip: '정렬 선택',
                width: 160,
                selected: _sort,
                items: const [
                  AppMenuItem(_sortAi, _sortAi),
                  AppMenuItem(_sortPrice, _sortPrice),
                ],
                onSelected: (value) => setState(() => _sort = value),
                child: _menuLabel(
                  _sort,
                  color: _sort == _sortAi ? _ai : null,
                  bold: _sort == _sortAi,
                  fill: false,
                ),
              ),
            ],
          ),
          for (final p in visible) ...[
            _card(p, recs[p.id]?.reason),
            const SizedBox(height: 10),
          ],
          if (visible.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text(
                  products.isEmpty ? '등록된 상품이 아직 없어요.' : '조건에 맞는 상품이 없어요.',
                  style: _caption,
                ),
              ),
            ),
          const SizedBox(height: 12),
          const Text(
            '가격은 등록 시점 기준이에요. 실제 가격과 재고는 판매처에서 확인해 주세요.\n'
            'AI 추천 이유는 참고용이에요.',
            textAlign: TextAlign.center,
            style: _caption,
          ),
        ],
      ),
    );
  }

  /// 홈 화면과 같은 목표(calorieGoal, macroGoals)와 같은 오늘 식단으로 남은 양을 보여 준다.
  Widget _aiPanel() {
    int total(int index) => widget.todayMeals.values.fold(
      0,
      (sum, meal) => sum + (int.tryParse(meal.values[index]) ?? 0),
    );
    final macros = macroGoals;
    final today = todayKst();
    final left = [
      for (final type in homeMealTypes)
        if (!widget.todayMeals.containsKey(type)) type,
    ];
    String amount(int goal, int eaten) =>
        eaten > goal ? '${eaten - goal}g 초과' : '${goal - eaten}g 남음';
    double ratio(int goal, int eaten) =>
        goal <= 0 ? 0 : (eaten / goal).clamp(0.0, 1.0);

    return _panel([
      Row(
        children: [
          _tag('AI', ai: true),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '${today.month}월 ${today.day}일 기준, 오늘 남은 칼로리',
              style: _caption,
            ),
          ),
        ],
      ),
      // 제목 옆에 두면 좁은 화면에서 단어 중간에 줄이 바뀌어서 아래 줄로 뺐다
      if (left.isNotEmpty)
        Text('아직 기록 안 한 끼니: ${left.join('·')}', style: _caption),
      Row(
        children: [
          Text(
            _comma((calorieGoal - total(1)).clamp(0, calorieGoal)),
            style: const TextStyle(
              color: _green,
              fontSize: 26,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(width: 5),
          const Text('kcal', style: TextStyle(color: _muted)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '목표 ${_comma(calorieGoal)} kcal',
              textAlign: TextAlign.end,
              style: _caption,
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: _Macro(
              '탄수화물',
              amount(macros.carbs, total(2)),
              ratio(macros.carbs, total(2)),
            ),
          ),
          const SizedBox(width: 15),
          Expanded(
            child: _Macro(
              '단백질',
              amount(macros.protein, total(3)),
              ratio(macros.protein, total(3)),
            ),
          ),
          const SizedBox(width: 15),
          Expanded(
            child: _Macro(
              '지방',
              amount(macros.fat, total(4)),
              ratio(macros.fat, total(4)),
            ),
          ),
        ],
      ),
      if (_recsLoading || _recsError != null) ...[
        const SizedBox(height: 10),
        Row(
          children: [
            if (_recsLoading) ...[
              const SizedBox.square(
                dimension: 14,
                child: CircularProgressIndicator(strokeWidth: 2, color: _ai),
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'AI가 오늘 식단에 맞는 상품을 고르는 중이에요',
                  style: TextStyle(color: _ai, fontSize: 12),
                ),
              ),
            ] else ...[
              Expanded(child: Text(_recsError!, style: _caption)),
              TextButton(
                onPressed: () => _loadRecs(),
                child: const Text('AI 추천 다시 받기'),
              ),
            ],
          ],
        ),
      ],
      const Divider(color: AppTheme.border),
      Row(
        children: [
          const Expanded(child: Text('AI 추천 상품만 보기')),
          Switch(
            value: _aiOnly,
            activeThumbColor: Colors.white,
            activeTrackColor: _cyan,
            onChanged: (value) => setState(() => _aiOnly = value),
          ),
        ],
      ),
    ]);
  }

  Widget _card(ShopProduct p, String? reason) {
    final nutrition = [
      if (p.calories case final v?) '${_comma(v)}kcal',
      if (p.carbs case final v?) '탄 ${_comma(v)}g',
      if (p.protein case final v?) '단 ${_comma(v)}g',
      if (p.fat case final v?) '지 ${_comma(v)}g',
    ].join(' · ');
    final card = _panel([
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _thumb(p.type),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 5,
                  runSpacing: 4,
                  children: [
                    _tag(p.type),
                    if (reason != null) _tag('AI 추천', ai: true),
                  ],
                ),
                const SizedBox(height: 5),
                Text(p.name, style: _bold),
                if (nutrition.isNotEmpty) Text(nutrition, style: _caption),
                Text(p.seller, style: _caption),
              ],
            ),
          ),
        ],
      ),
      if (reason != null) ...[
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('✦ ', style: TextStyle(color: _ai)),
            Expanded(
              child: Text(
                reason,
                style: const TextStyle(color: _ai, fontSize: 13),
              ),
            ),
          ],
        ),
      ],
      const SizedBox(height: 12),
      // 카드는 담기만 두고, 구매·구독·링크는 카드를 누르면 뜨는 상세 시트로 옮겼다(한 화면에 여러 상품이 보이게)
      Row(
        children: [
          Expanded(
            child: Text(
              _won(p.price),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
          OutlinedButton(
            onPressed: _adding == p.id ? null : () => _addToCart(p),
            child: const Text('장바구니 담기'),
          ),
        ],
      ),
    ]);
    return Semantics(
      button: true,
      label: '${p.name} 상세 보기',
      child: GestureDetector(onTap: () => _detail(p), child: card),
    );
  }

  /// 상품 상세 시트: 바로 구매, 데모 구독, 판매처 페이지 열기.
  Future<void> _detail(ShopProduct p) => showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    constraints: const BoxConstraints(maxWidth: 402),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheet) {
      void go(Widget screen) {
        Navigator.pop(sheet);
        _push(screen);
      }

      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(p.name, style: _bold),
              Text(p.seller, style: _caption),
              const SizedBox(height: 10),
              const Text('등록 시점 가격', style: _caption),
              Text(
                _won(p.price),
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => go(
                    ShopCheckoutScreen(lines: [(product: p, quantity: 1)]),
                  ),
                  child: const Text('앱에서 구매'),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () {
                    Navigator.pop(sheet);
                    _addToCart(p);
                  },
                  child: const Text('장바구니 담기'),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => go(SubscribeScreen(product: p)),
                  icon: const Icon(Icons.autorenew, size: 18),
                  label: const Text('정기 구독 (데모)'),
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  '앱 구매·구독은 모의 결제예요 (실제로 돈이 빠져나가지 않아요)',
                  style: _caption,
                ),
              ),
              Row(
                children: [
                  TextButton.icon(
                    onPressed: () =>
                        _open(p.productUrl, LaunchMode.inAppBrowserView),
                    icon: const Icon(Icons.storefront_outlined, size: 16),
                    label: const Text('홈페이지에서 보기'),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () =>
                        _open(p.productUrl, LaunchMode.externalApplication),
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: const Text('외부에서 열기'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );

  /// 하단 장바구니 바(담은 상품이 있을 때). 예전 쇼핑 탭과 같은 모양.
  Widget _cartBar() => ColoredBox(
    color: _green,
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 402),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '장바구니 $_cartCount개\n${_won(_cartTotal)}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: _green,
                ),
                onPressed: () => _push(const CartScreen()),
                child: const Text('장바구니 보기'),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _notice(IconData icon, String text, {Widget? action}) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 40, color: _muted),
          const SizedBox(height: 12),
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: _muted),
          ),
          if (action != null) ...[const SizedBox(height: 16), action],
        ],
      ),
    ),
  );
}

// ---- 예전 쇼핑 탭과 같은 모양의 작은 부품 ----

Widget _panel(List<Widget> children) => Container(
  width: double.infinity,
  padding: const EdgeInsets.all(14),
  decoration: BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(20),
  ),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: children,
  ),
);

Widget _tag(String label, {bool ai = false}) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
  decoration: BoxDecoration(
    color: ai ? const Color(0xFFEEEDFC) : _chip,
    borderRadius: BorderRadius.circular(5),
  ),
  child: Text(
    label,
    style: TextStyle(
      color: ai ? _ai : _muted,
      fontSize: 11,
      fontWeight: FontWeight.w700,
    ),
  ),
);

/// 상품 사진은 등록하지 않았으므로 종류 아이콘으로 대신한다.
Widget _thumb(String type) {
  final (color, icon) = switch (type) {
    '식재료' => (const Color(0xFFE2F1F3), Icons.egg_alt_outlined),
    '밀키트' => (const Color(0xFFF3EDDD), Icons.soup_kitchen_outlined),
    '간식' => (const Color(0xFFEAF1ED), Icons.cookie_outlined),
    _ => (const Color(0xFFE2F1F3), Icons.shopping_bag_outlined),
  };
  return Container(
    width: 72,
    height: 72,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(15),
    ),
    alignment: Alignment.center,
    child: Icon(icon, size: 32, color: _green),
  );
}

Widget _menuLabel(
  String text, {
  Color? color,
  bool bold = false,
  bool fill = true,
}) {
  final label = Text(
    text,
    style: TextStyle(color: color, fontWeight: bold ? FontWeight.w700 : null),
  );
  return Padding(
    padding: EdgeInsets.symmetric(vertical: fill ? 0 : 10),
    child: Row(
      mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
      children: [
        if (fill) Expanded(child: label) else label,
        const Icon(Icons.keyboard_arrow_down, color: _muted),
      ],
    ),
  );
}

class _Macro extends StatelessWidget {
  const _Macro(this.label, this.amount, this.progress);
  final String label;
  final String amount;
  final double progress;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: _caption),
      const SizedBox(height: 5),
      LinearProgressIndicator(
        value: progress,
        minHeight: 5,
        borderRadius: BorderRadius.circular(4),
        color: _cyan,
        backgroundColor: AppTheme.border,
      ),
      const SizedBox(height: 5),
      Text(
        amount,
        style: const TextStyle(
          color: _green,
          fontSize: 13,
          fontWeight: FontWeight.bold,
        ),
      ),
    ],
  );
}
