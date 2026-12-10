import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/api/auth_api.dart';
import '../../../core/api/record_api.dart';
import '../../../core/state/user_data.dart';
import '../../../core/theme/app_theme.dart';

const homeMealTypes = ['아침', '점심', '저녁', '간식'];
const _labels = ['음식명', '칼로리', '탄수화물', '단백질', '지방'];
const _units = ['', 'kcal', 'g', 'g', 'g'];

typedef HomeMeal = ({String type, List<String> values});

/// 사진을 찍거나 고른 뒤 서버에서 분석한 [이름, 칼로리, 탄수화물, 단백질, 지방]. 취소하면 null.
/// 해상도와 화질을 낮춰 올려서 업로드가 가볍고 HEIC도 JPEG로 바뀐다. 테스트에서 바꿔 끼운다.
@visibleForTesting
Future<List<String>?> Function(bool camera) photoToMealValues = (camera) async {
  final photo = await ImagePicker().pickImage(
    source: camera ? ImageSource.camera : ImageSource.gallery,
    maxWidth: 1280,
    imageQuality: 85,
  );
  if (photo == null) return null;
  final bytes = await photo.readAsBytes();
  pickedMealPhoto = bytes;
  return analyzeFoodPhoto(bytes);
};

/// [보강·하우정] 방금 분석한 사진. 시트가 가져가 저장할 때 식단 사진으로 넘긴다.
@visibleForTesting
Uint8List? pickedMealPhoto;

class HomeMealSheet extends StatefulWidget {
  const HomeMealSheet({
    required this.initialType,
    required this.meals,
    this.date,
    this.canAddNew = true,
    super.key,
  });

  final DateTime? date;

  /// false면(지난 날짜) 이미 기록한 끼니만 고칠 수 있다. 빈 끼니 탭은 고르지 않고 이유를 보여 준다.
  final bool canAddNew;
  final String initialType;
  final Map<String, HomeMeal> meals;

  @override
  State<HomeMealSheet> createState() => _HomeMealSheetState();
}

class _HomeMealSheetState extends State<HomeMealSheet> {
  late String _type = widget.initialType;
  late final _fields = List.generate(_labels.length, (index) {
    return TextEditingController(text: widget.meals[_type]?.values[index]);
  });

  @override
  void dispose() {
    _flashTimer?.cancel();
    for (final field in _fields) {
      field.dispose();
    }
    super.dispose();
  }

  void _selectType(String type) {
    if (type == _type) return;
    if (!widget.canAddNew && !widget.meals.containsKey(type)) {
      // 시트가 토스트를 가리므로 시트 안에 문구로 보여 준다
      setState(() => _note = '새 식단은 오늘만 기록할 수 있어요');
      return;
    }
    setState(() {
      final values = widget.meals[type]?.values;
      for (var i = 0; i < _fields.length; i++) {
        _fields[i].text = values?[i] ?? '';
      }
      _type = type;
    });
  }

  void _save() {
    if (_photoBytes case final photo?) {
      final day = DateUtils.dateOnly(widget.date ?? todayKst());
      mealPhotoDrafts[(day, _type)] = photo;
    }
    Navigator.pop<HomeMeal>(context, (
      type: _type,
      values: [
        _fields.first.text.trim(),
        for (final field in _fields.skip(1))
          (int.tryParse(field.text) ?? 0).toString(),
      ],
    ));
  }

  // 사진 분석 상태. 시트가 토스트를 가리므로 결과 안내는 시트 안에 문구로 보여 준다.
  bool _analyzing = false;
  String? _note;
  Uint8List? _photoBytes; // 분석한 사진. 저장하면 식단 사진으로 올라간다
  // [보강·하우정] 분석 결과가 채워진 것이 눈에 띄게: 칸 위 안내, 사진 썸네일, 칸 상자 잠깐 강조
  String? _aiFood; // 분석으로 채운 음식명. null이면 안내를 숨긴다
  bool _flash = false;
  Timer? _flashTimer;

  /// 사진을 찍거나 골라 분석하고 다섯 칸을 채운다. 수치는 추정치라 칸은 그대로 고칠 수 있다.
  Future<void> _photo() async {
    if (_analyzing) return;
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
    if (camera == null || !mounted) return;
    setState(() {
      _analyzing = true;
      _note = null;
      _aiFood = null;
    });
    try {
      final values = await photoToMealValues(camera);
      if (values == null || !mounted) return; // 사진 고르기를 취소함
      _photoBytes = pickedMealPhoto;
      pickedMealPhoto = null;
      setState(() {
        for (var i = 0; i < _fields.length; i++) {
          _fields[i].text = values[i];
        }
        _aiFood = values.first;
        _flash = true;
      });
      _flashTimer?.cancel();
      _flashTimer = Timer(const Duration(milliseconds: 900), () {
        if (mounted) setState(() => _flash = false);
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _note = e.message);
    } on PlatformException {
      if (mounted) setState(() => _note = '사진을 가져오지 못했어요. 접근 권한을 확인해 주세요.');
    } finally {
      if (mounted) setState(() => _analyzing = false);
    }
  }

  /// 음식 DB에서 고른 음식과 먹은 양으로 다섯 칸을 채운다. 칸은 그대로 고칠 수 있다.
  Future<void> _pickFood() async {
    final picked = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _FoodSearchSheet(),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _aiFood = null;
      for (var i = 0; i < _fields.length; i++) {
        _fields[i].text = picked[i];
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final today = widget.date ?? DateTime.now();
    final weekday = ['월', '화', '수', '목', '금', '토', '일'][today.weekday - 1];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 36,
          height: 4,
          decoration: BoxDecoration(
            color: AppTheme.border,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('취소'),
            ),
            Expanded(
              child: Column(
                children: [
                  const Text(
                    '식단 기록',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  Text(
                    '${today.month}월 ${today.day}일 $weekday요일',
                    style: const TextStyle(color: AppTheme.muted, fontSize: 12),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: _fields.first.text.trim().isEmpty ? null : _save,
              child: const Text('저장'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: const Color(0xFFDDEAE6),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              for (final type in homeMealTypes)
                Expanded(
                  child: Semantics(
                    selected: type == _type,
                    button: true,
                    child: Material(
                      color: type == _type ? Colors.white : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => _selectType(type),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Text(type, textAlign: TextAlign.center),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _MealSheetRow(
          onTap: _photo,
          icon: Icons.photo_camera_outlined,
          image: _aiFood == null ? null : _photoBytes,
          title: '사진',
          subtitle: _analyzing
              ? '분석하는 중이에요…'
              : _aiFood != null
              ? 'AI 분석 완료 · $_aiFood'
              : '찍은 음식을 분석해 칸을 채워요',
        ),
        const SizedBox(height: 14),
        if (_aiFood != null)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Icon(Icons.check_circle, size: 16, color: AppTheme.accent),
                SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'AI 분석 결과로 채웠어요. 맞는지 확인하고 고쳐 주세요.',
                    style: TextStyle(
                      color: AppTheme.accent,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          decoration: BoxDecoration(
            color: _flash ? const Color(0xFFD3ECF1) : const Color(0xFFF0F5F3),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: [
              for (var i = 0; i < _labels.length; i++) ...[
                if (i > 0) const Divider(height: 1, indent: 14, endIndent: 14),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    children: [
                      Text(_labels[i]),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _fields[i],
                          textAlign: TextAlign.end,
                          keyboardType: i == 0
                              ? TextInputType.text
                              : TextInputType.number,
                          inputFormatters: i == 0
                              ? null
                              : [FilteringTextInputFormatter.digitsOnly],
                          onChanged: i == 0 ? (_) => setState(() {}) : null,
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            filled: false,
                            hintText: i == 0 ? '예) 닭가슴살 샐러드' : '0',
                            suffixText: _units[i],
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: 12,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        _MealSheetRow(
          onTap: _pickFood,
          icon: Icons.search,
          title: '음식 DB에서 찾기',
        ),
        if (_note != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              _note!,
              style: const TextStyle(color: AppTheme.muted, fontSize: 12),
            ),
          ),
      ],
    );
  }
}

class _MealSheetRow extends StatelessWidget {
  const _MealSheetRow({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.image,
  });

  final VoidCallback onTap;
  final Uint8List? image; // 있으면 아이콘 대신 썸네일

  final IconData icon;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xFFF0F5F3),
    borderRadius: BorderRadius.circular(14),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            if (image case final bytes?)
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.memory(
                  bytes,
                  width: 40,
                  height: 40,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      Icon(icon, size: 20, color: AppTheme.muted),
                ),
              )
            else
              Icon(icon, size: 20, color: AppTheme.muted),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      style: const TextStyle(
                        color: AppTheme.muted,
                        fontSize: 12,
                      ),
                    ),
                ],
              ),
            ),
            if (subtitle == null)
              const Icon(Icons.chevron_right, size: 18, color: AppTheme.muted),
          ],
        ),
      ),
    ),
  );
}

String _scaled(double value, int amount) =>
    (value * amount / 100).round().toString();

/// 음식 DB 검색. 고르면 [이름, 칼로리, 탄수화물, 단백질, 지방]을 먹은 양에 맞춰 돌려준다.
class _FoodSearchSheet extends StatefulWidget {
  const _FoodSearchSheet();

  @override
  State<_FoodSearchSheet> createState() => _FoodSearchSheetState();
}

class _FoodSearchSheetState extends State<_FoodSearchSheet> {
  final _query = TextEditingController();
  // 비워 두면 음식마다 1인분으로 계산한다
  final _amount = TextEditingController();
  List<Food>? _foods; // null이면 아직 못 받았다
  String? _error;
  var _request = 0; // 늦게 온 이전 검색 결과를 버리기 위한 번호

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    _query.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final request = ++_request;
    setState(() => _error = null);
    try {
      final foods = await searchFoods(_query.text.trim());
      if (mounted && request == _request) setState(() => _foods = foods);
    } on ApiException catch (e) {
      if (mounted && request == _request) setState(() => _error = e.message);
    }
  }

  Widget _body(int? typed) {
    final error = _error;
    if (error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(error),
            TextButton(onPressed: _search, child: const Text('다시 시도')),
          ],
        ),
      );
    }
    final foods = _foods;
    if (foods == null) return const Center(child: CircularProgressIndicator());
    if (foods.isEmpty) {
      return const Center(
        child: Text('검색 결과가 없어요', style: TextStyle(color: AppTheme.muted)),
      );
    }
    return ListView(
      children: [
        for (final food in foods)
          if (typed ?? food.serving.round() case final amount)
            ListTile(
              enabled: amount > 0,
              title: Text(food.name),
              subtitle: Text(
                '${typed == null ? '1인분 ' : ''}$amount${food.unit} · ${_scaled(food.calories, amount)}kcal · '
                '탄 ${_scaled(food.carbs, amount)}g · '
                '단 ${_scaled(food.protein, amount)}g · '
                '지 ${_scaled(food.fat, amount)}g',
              ),
              onTap: () => Navigator.pop(context, [
                food.name,
                _scaled(food.calories, amount),
                _scaled(food.carbs, amount),
                _scaled(food.protein, amount),
                _scaled(food.fat, amount),
              ]),
            ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final typed = int.tryParse(_amount.text);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        8,
        16,
        MediaQuery.viewInsetsOf(context).bottom + 16,
      ),
      child: SizedBox(
        height: 440,
        child: Column(
          children: [
            Row(
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('닫기'),
                ),
                const Expanded(
                  child: Text(
                    '음식 DB에서 찾기',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(width: 64),
              ],
            ),
            TextField(
              controller: _query,
              onChanged: (_) => _search(),
              decoration: const InputDecoration(hintText: '음식 이름 (예: 김치찌개)'),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Text('먹은 양'),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _amount,
                    textAlign: TextAlign.end,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      suffixText: 'g(ml)',
                      hintText: '1인분',
                      errorText: typed == 0 ? '1 이상 입력해 주세요' : null,
                    ),
                  ),
                ),
              ],
            ),
            Expanded(child: _body(typed)),
            // 공공데이터 출처 표시
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                '출처: 식품의약품안전처 식품영양성분 데이터베이스(K-FCDB)',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.muted, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
