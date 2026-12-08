import 'package:flutter/foundation.dart';

import '../api/auth_api.dart';
import '../api/shop_api.dart';

/// AI 추천 상품 공유 상태. 쇼핑 탭과 기록 탭 AI 추천 시트가 같은 결과를 본다.
/// 서버 추천은 Gemini를 부르므로, 이미 받은 결과가 있으면 다시 부르지 않는다.
/// 식단을 저장·삭제하면 [markStale]로 표시해 두고, 다음에 추천을 볼 때 한 번만 다시 받는다.
class ShopRecs extends ChangeNotifier {
  List<Recommendation>? _items;
  String? _error;
  bool _stale = false;
  Future<void>? _pending;
  int _round = 0; // clear 뒤에 늦게 온 이전 계정의 응답을 버린다
  int _changes = 0; // 받는 동안 식단이 또 바뀌었으면 stale을 그대로 둔다

  /// 받은 추천. 아직 못 받았으면 null.
  List<Recommendation>? get items => _items;

  /// 마지막 요청이 실패했을 때의 안내 문구. 지난 추천이 있어도 함께 둔다.
  String? get error => _error;

  bool get loading => _pending != null;

  /// 오늘 식단이 바뀌어 다시 받아야 하는지.
  bool get stale => _stale;

  /// 아직 받지 않았거나 식단이 바뀌었으면 받는다(화면을 열 때 부른다).
  Future<void> ensure() =>
      _items == null || _stale ? load() : Future<void>.value();

  /// 서버에서 받는다. 이미 요청 중이면 그 요청을 같이 기다린다(Gemini를 두 번 부르지 않게).
  /// [refresh]면 서버가 최근 추천한 상품을 빼고 고른다(쇼핑 탭 새로고침).
  Future<void> load({bool refresh = false}) {
    if (_pending case final pending?) return pending;
    _error = null;
    final request = _fetch(refresh);
    _pending = request;
    notifyListeners();
    return request;
  }

  Future<void> _fetch(bool refresh) async {
    final round = _round;
    final changes = _changes;
    List<Recommendation>? items;
    String? error;
    try {
      items = await fetchRecommendations(refresh: refresh);
    } on ApiException catch (e) {
      error = e.status == 401 ? '로그인이 만료됐어요. 다시 로그인해 주세요.' : e.message;
    } catch (_) {
      error = 'AI 추천을 불러오지 못했어요.';
    }
    if (round != _round) return;
    if (items != null) {
      _items = items;
      if (changes == _changes) _stale = false;
    }
    _error = error;
    _pending = null;
    notifyListeners();
  }

  void markStale() {
    _changes++;
    if (_stale) return;
    _stale = true;
    notifyListeners();
  }

  /// 계정이 바뀔 때 비운다.
  void clear() {
    _round++;
    _items = null;
    _error = null;
    _stale = false;
    _pending = null;
    notifyListeners();
  }
}

final shopRecs = ShopRecs();
