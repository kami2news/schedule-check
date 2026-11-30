import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:schedule_check/device_security.dart';
import 'package:schedule_check/kv.dart';
import 'package:schedule_check/models.dart';
import 'package:schedule_check/store.dart';
import 'package:schedule_check/ui/lock_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

Event _ev(String id, String title) => Event(
      id: id,
      title: title,
      calendarId: 'other',
      date: DateTime(2026, 12, 1),
      startMin: 600,
      endMin: 660,
    );

void main() {
  setUp(() => Vault.iterations = 1000); // テストでは鍵作りを軽くする

  test('ログアウト時の消去: 予定・付箋・表示設定は消え、端末モードとテーマは残る', () async {
    SharedPreferences.setMockInitialValues({'themeMode': 'dark'});
    final store = await AppStore.load();
    store.upsertEvent(_ev('e1', 'ダミー予定'));
    store.setUiValue('stickies', '[]');
    await store.clearLocalData();
    final prefs = await SharedPreferences.getInstance();
    expect(store.events, isEmpty);
    expect(prefs.getString('events'), isNull);
    expect(prefs.getString('ui.stickies'), isNull);
    expect(prefs.getString('themeMode'), 'dark');
  });

  test('共用端末: MemoryKV は予定をブラウザに書かない', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = await AppStore.load(kv: MemoryKV(prefs));
    store.upsertEvent(_ev('e1', 'ダミー予定'));
    expect(store.events.map((e) => e.title), ['ダミー予定']);
    expect(prefs.getString('events'), isNull);
  });

  test('PIN ロック: 平文が消え、正しい PIN でだけ戻る', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = await AppStore.load(kv: PrefsKV(prefs));
    store.upsertEvent(_ev('e1', 'ひみつの予定'));
    expect(prefs.getString('events'), contains('ひみつの予定'));

    final kv = await Vault.setup(prefs, '123456');
    expect(deviceModeOf(prefs), DeviceMode.locked);
    expect(prefs.getString('events'), isNull);
    final sealed = prefs.getString('vault.data')!;
    expect(sealed, isNot(contains('ひみつ')));
    expect(kv.getString('events'), contains('ひみつの予定'));

    expect(await Vault.unlock(prefs, '000000'), isNull);
    expect(Vault.failures(prefs), 1);
    final opened = await Vault.unlock(prefs, '123456');
    expect(opened, isNotNull);
    expect(Vault.failures(prefs), 0);
    final again = await AppStore.load(kv: opened);
    expect(again.events.map((e) => e.title), ['ひみつの予定']);

    // 開いたまま書いた分も、flush すれば次に開いたとき読める
    again.upsertEvent(_ev('e2', '追加した予定'));
    await again.flushKv();
    final third = await AppStore.load(kv: await Vault.unlock(prefs, '123456'));
    expect(third.events.map((e) => e.title).toSet(), {'ひみつの予定', '追加した予定'});
  });

  test('PIN を変える・ロックをやめる・忘れた', () async {
    SharedPreferences.setMockInitialValues({'events': '[]'});
    final prefs = await SharedPreferences.getInstance();
    final kv = await Vault.setup(prefs, '111111');
    await kv.setString('memo', 'x');
    await kv.flush();
    await Vault.changePin(prefs, kv, '222222');
    expect(await Vault.unlock(prefs, '111111'), isNull);
    final opened = (await Vault.unlock(prefs, '222222'))!;
    expect(opened.getString('memo'), 'x');

    await Vault.disable(prefs, opened);
    expect(deviceModeOf(prefs), DeviceMode.normal);
    expect(prefs.getString('memo'), 'x');
    expect(prefs.getString('vault.data'), isNull);
    expect(prefs.getString('lock.wrap'), isNull);

    await Vault.setup(prefs, '333333');
    await Vault.forget(prefs);
    await eraseLocalData(prefs);
    expect(deviceModeOf(prefs), DeviceMode.normal);
    expect(prefs.getString('memo'), isNull);
    expect(prefs.getString('vault.data'), isNull);
  });

  test('指紋・顔: 秘密の値で開ける。違う値では開かない。PIN を変えても使える。やめれば使えない', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final kv = await Vault.setup(prefs, '123456');
    await kv.setString('memo', 'z');
    await kv.flush();
    final secret = List<int>.generate(32, (i) => i);
    final salt = Vault.newBioSalt();
    expect(Vault.bioId(prefs), isNull);
    await Vault.enableBio(prefs, kv, id: 'cred-1', salt: salt, secret: secret);
    expect(Vault.bioId(prefs), 'cred-1');
    expect(Vault.bioSalt(prefs), salt);

    expect((await Vault.unlockBio(prefs, secret))?.getString('memo'), 'z');
    expect(await Vault.unlockBio(prefs, List<int>.filled(32, 7)), isNull);

    await Vault.changePin(prefs, kv, '654321');
    expect((await Vault.unlockBio(prefs, secret))?.getString('memo'), 'z');

    await Vault.disableBio(prefs);
    expect(Vault.bioId(prefs), isNull);
    expect(await Vault.unlockBio(prefs, secret), isNull);
    expect((await Vault.unlock(prefs, '654321'))?.getString('memo'), 'z');
  });

  testWidgets('ロック画面: 違う PIN だとエラー、正しい PIN で開く', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.runAsync(() async {
      final kv = await Vault.setup(prefs, '123456');
      await kv.setString('memo', 'y');
      await kv.flush();
    });
    KV? got;
    await tester.pumpWidget(LockApp(prefs: prefs, onUnlocked: (kv) async => got = kv));
    expect(find.text('ロックされています'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '999999');
    await tester.runAsync(() async {
      await tester.tap(find.text('解除'));
      for (var i = 0; i < 50 && Vault.failures(prefs) == 0; i++) {
        await Future<void>.delayed(Duration(milliseconds: 20));
      }
    });
    await tester.pump();
    expect(find.textContaining('PIN が違います'), findsOneWidget);
    expect(got, isNull);

    await tester.enterText(find.byType(TextField), '123456');
    await tester.runAsync(() async {
      await tester.tap(find.text('解除'));
      for (var i = 0; i < 100 && got == null; i++) {
        await Future<void>.delayed(Duration(milliseconds: 20));
      }
    });
    expect(got?.getString('memo'), 'y');
  });
}
