import 'dart:async';
import 'dart:convert';

import 'package:capstone/core/api/auth_api.dart';
import 'package:capstone/features/social/presentation/post_detail_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('liking twice before the server answers sends one request', () async {
    SharedPreferences.setMockInitialValues({});
    signedIn = true;
    addTearDown(() => signedIn = false);
    final answer = Completer<http.Response>();
    var calls = 0;
    apiClient = MockClient((_) {
      calls++;
      return answer.future;
    });
    final store = PostInteractionStore()..seed(-7, likes: 3);

    store.toggleLike(-7);
    store.toggleLike(-7); // 응답 전 연타는 무시된다
    await pumpEventQueue();
    expect(calls, 1);
    expect(store.isLiked(-7), isTrue);

    answer.complete(
      http.Response(jsonEncode({'liked': true, 'likes': 4}), 201),
    );
    await pumpEventQueue();
    store.toggleLike(-7); // 응답이 온 뒤에는 다시 누를 수 있다
    expect(store.isLiked(-7), isFalse);
  });
}
