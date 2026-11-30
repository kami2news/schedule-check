import 'package:flutter_test/flutter_test.dart';
import 'package:schedule_check/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('朝のまとめの設定はアカウントの設定に入り、通知サーバーが読む形（digest: {on, min}）', () async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    expect(store.digestOn, isFalse);
    expect(store.digestMin, 7 * 60);
    store.setDigest(on: true, min: 6 * 60 + 30);
    expect(store.syncedSettings['digest'], {'on': true, 'min': 390});
  });
}
