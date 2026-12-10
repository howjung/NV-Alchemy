import 'package:flutter/material.dart';

import '../../../core/api/auth_api.dart';
import '../../../core/api/record_api.dart' show todayKst;
import '../../../core/api/shop_api.dart';
import '../../../core/state/food_style.dart';
import '../../../core/state/shop_cart.dart';
import '../../../core/state/shop_recs.dart';
import '../../../core/state/body_metrics.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_overlays.dart';
import '../../home/presentation/home_meal_sheet.dart'
    show HomeMeal, homeMealTypes;
import 'checkout_screens.dart';
import 'product_detail_screen.dart';
import 'product_image.dart';
import 'shop_ui.dart';

// 예전 가짜 쇼핑 탭(정리하며 지움)의 화면 배치를 그대로 쓰고,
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
const _cartBarHeight = 56.0;

String _comma(num value) => value.round().toString().replaceAllMapped(
  RegExp(r'\B(?=(\d{3})+(?!\d))'),
  (_) => ',',
);

String _won(int value) => '${_comma(value)}원';

/// 쇼핑 탭: 서버에 등록된 상품 목록 + AI가 오늘 식단에 맞춰 고른 추천.
/// [active]가 처음 true가 될 때(탭을 처음 열 때) 불러온다.
/// [todayMeals]는 홈 화면과 같은 오늘 식단이라, AI 패널의 남은 양이 홈과 같은 숫자가 된다.
/// [aiOnlyRequest]가 늘면 카테고리를 전체로 풀고 "AI 추천 상품만 보기"를 켠다(식단 저장 뒤 [추천 보기]).
class ShopTab extends StatefulWidget {
  const ShopTab({
    this.active = true,
    this.todayMeals = const {},
    this.aiOnlyRequest = 0,
    super.key,
  });
  final bool active;
  final Map<String, HomeMeal> todayMeals;
  final int aiOnlyRequest;

  @override
  State<ShopTab> createState() => _ShopTabState();
}

class _ShopTabState extends State<ShopTab> {
  List<ShopProduct>? _products;
  String? _productsError;
  bool _productsLoading = false;

  // AI 추천은 기록 탭 AI 추천 시트와 같은 결과를 쓴다(Gemini를 두 번 부르지 않게)
  List<Recommendation>? get _recs => shopRecs.items;
  String? get _recsError => shopRecs.error;
  bool get _recsLoading => shopRecs.loading;

  // 서버 장바구니(배지·하단 장바구니 바)
  int? _adding; // 담는 중인 상품 id

  bool _started = false;
  String _query = '';
  String _category = _allCategory;
  String _sort = _sortAi;
  bool _aiOnly = false;

  @override
  void initState() {
    super.initState();
    shopRecs.addListener(_onRecs);
    foodStyleVersion.addListener(_onFoodStyle);
    if (widget.active) _start();
  }

  @override
  void dispose() {
    shopRecs.removeListener(_onRecs);
    foodStyleVersion.removeListener(_onFoodStyle);
    super.dispose();
  }

  // 선호 식단이 바뀌면 기본 카테고리를 다시 맞추고, 보고 있으면 추천도 바로 다시 받는다
  void _onFoodStyle() {
    if (!mounted) return;
    setState(() => _category = shopDefaultCategory() ?? _allCategory);
    if (widget.active && _started && signedIn) shopRecs.ensure();
  }

  void _onRecs() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant ShopTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !_started) {
      _start();
    } else if (widget.active && !oldWidget.active && signedIn) {
      shopRecs.ensure(); // 식단이 바뀌었으면 다시 계산한다
    }
    // [추천 보기]는 기본 카테고리(_start)보다 나중에 맞춰 추천이 모두 보이게 한다
    if (widget.aiOnlyRequest != oldWidget.aiOnlyRequest) {
      _category = _allCategory;
      _aiOnly = true;
    }
  }

  void _start() {
    _started = true;
    _category = shopDefaultCategory() ?? _allCategory; // 선호 식단(밀키트 위주면 밀키트)
    if (!signedIn) return;
    _loadProducts();
    shopRecs.ensure();
    _loadCart();
  }

  Future<void> _refresh() =>
      Future.wait([_loadProducts(), shopRecs.load(refresh: true), _loadCart()]);

  Future<void> _loadCart() async {
    if (!signedIn) return;
    try {
      await fetchCart(); // shopCart(배지·하단 바)가 바뀐다
    } catch (_) {
      // 배지만 못 바꾼다. 장바구니 화면에서 다시 불러온다
    }
  }

  Future<void> _addToCart(ShopProduct p) async {
    setState(() => _adding = p.id);
    try {
      // [보강·하우정] 담기 알림은 띄우지 않는다. shopCart(배지·하단 바)가 바로 바뀐다
      await addToCart(p.id);
    } catch (e) {
      if (mounted) showAppToast(context, _message(e, '장바구니에 담지 못했어요.'));
    }
    if (mounted) setState(() => _adding = null);
  }

  /// 상세·장바구니 화면은 전체 화면으로 열어 하단 탭바를 가린다(예전 동작).
  /// 장바구니 숫자는 shopCart가 바로 바꾸므로 돌아와서 다시 읽지 않는다.
  Future<void> _push(Widget screen) =>
      Navigator.of(context)
          .push(MaterialPageRoute<bool>(builder: (_) => screen));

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
          if (signedIn)
            ListenableBuilder(
              listenable: shopCart,
              builder: (_, _) =>
                  shopCart.count > 0 ? _cartBar() : const SizedBox.shrink(),
            ),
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
              const CartIconButton(),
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
          // 메뉴 폭은 화면 폭(좌우 여백 뺀 칸)에 맞춘다(좁은 휴대폰에서 넘치지 않게)
          LayoutBuilder(
            builder: (context, box) => AppMenu<String>(
              key: const ValueKey('shop-category-menu'),
              tooltip: '카테고리 선택',
              width: box.maxWidth,
              selected: _category,
              items: [
                for (final value in [_allCategory, ..._categories])
                  AppMenuItem(value, value),
              ],
              onSelected: (value) => setState(() => _category = value),
              child: _panel([_menuLabel(_category, bold: true)]),
            ),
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
          const SizedBox(height: 6),
          const Text(
            productPhotoCredit,
            textAlign: TextAlign.center,
            style: TextStyle(color: _muted, fontSize: 11),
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
          shopTag('AI', ai: true),
          const SizedBox(width: 6),
          // [보강·하우정] 제목이 두 줄로 깨지고 끼니 이름이 붙어 보이던 문제: 제목은 한 줄, 끼니는 '남은 끼니'로 오른쪽 끝에
          Expanded(
            child: Text(
              '${today.month}월 ${today.day}일 기준, 오늘 남은 칼로리',
              style: _caption,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (left.isNotEmpty) ...[
            const SizedBox(width: 8),
            Text('남은 끼니 ${left.join('·')}', style: _caption),
          ],
        ],
      ),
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
                onPressed: () => shopRecs.load(),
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
    return _panel(
      onTap: () => _push(ProductDetailScreen(product: p, reason: reason)),
      [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ProductImage(name: p.name, type: p.type, imageUrl: p.imageUrl),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 5,
                    runSpacing: 4,
                    children: [
                      shopTag(p.type),
                      if (reason != null) shopTag('AI 추천', ai: true),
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
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('등록 시점 가격', style: _caption),
                  Text(
                    _won(p.price),
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
            OutlinedButton(
              onPressed: _adding == p.id ? null : () => _addToCart(p),
              child: const Text('장바구니 담기'),
            ),
          ],
        ),
      ],
    );
  }

  /// 하단 장바구니 바(담은 상품이 1개 이상일 때). 쇼핑 탭 안의 맨 아래라 하단 탭바와 겹치지 않는다.
  Widget _cartBar() => ColoredBox(
    key: const ValueKey('cart-bar'),
    color: _green,
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 402),
        child: SizedBox(
          height: _cartBarHeight,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                const Icon(
                  Icons.shopping_bag_outlined,
                  color: Colors.white,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '장바구니 ${cartBadgeText(shopCart.count)}개 담김 · 합계 ${_won(shopCart.total)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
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
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => _push(const CartScreen()),
                  child: const Text('이동하기'),
                ),
              ],
            ),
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

/// 흰 둥근 상자. onTap이 있으면 상자 전체를 누를 수 있다(상품 카드 → 상세 화면).
Widget _panel(List<Widget> children, {VoidCallback? onTap}) {
  final content = Padding(
    padding: const EdgeInsets.all(14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    ),
  );
  return Container(
    width: double.infinity,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
    ),
    child: onTap == null
        ? content
        : Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: onTap,
              child: content,
            ),
          ),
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
