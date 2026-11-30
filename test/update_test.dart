import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:schedule_check/store.dart';
import 'package:schedule_check/ui/fluent.dart';
import 'package:schedule_check/ui/update_banner.dart';
import 'package:schedule_check/update/update_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('公開中のバージョンが今と違えば「新しいバージョンあり」。開発版・取れないときは出さない', () async {
    var published = 'aaa1111';
    final u = UpdateService(current: 'aaa1111', fetchLatest: () async => published);
    await u.check(force: true);
    expect(u.available, isFalse);
    published = 'bbb2222';
    await u.check(force: true);
    expect(u.available, isTrue);
    expect(u.showBanner, isTrue);
    // 「あとで」を押すとそのバージョンでは帯を出さない。さらに新しいものが出たらまた出す
    u.dismiss();
    expect(u.showBanner, isFalse);
    expect(u.available, isTrue);
    published = 'ccc3333';
    await u.check(force: true);
    expect(u.showBanner, isTrue);
    // つながらない（空）ときは前の結果のまま
    published = '';
    await u.check(force: true);
    expect(u.latest, 'ccc3333');

    final dev = UpdateService(current: 'dev', fetchLatest: () async => 'bbb2222');
    await dev.check(force: true);
    expect(dev.available, isFalse);
  });

  test('1 分以内の確認はまとめる（アプリに何度も戻っても読みに行きすぎない）', () async {
    var n = 0;
    final u = UpdateService(current: 'a', fetchLatest: () async {
      n++;
      return 'a';
    });
    await u.check();
    await u.check();
    expect(n, 1);
    await u.check(force: true);
    expect(n, 2);
  });

  testWidgets('帯の［更新］で、書きかけを保存してから読み込み直す', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    var reloaded = false;
    final u = UpdateService(
        current: 'aaa1111',
        fetchLatest: () async => 'bbb2222',
        reload: () async => reloaded = true);
    Fl.use(Brightness.light);
    await tester.pumpWidget(StoreScope(
      store: store,
      child: MaterialApp(
        theme: buildFluentTheme(),
        home: Scaffold(body: Column(children: [UpdateBanner(service: u), UpdateStatus(service: u)])),
      ),
    ));
    expect(find.byKey(ValueKey('update-banner')), findsNothing);
    await u.check(force: true);
    await tester.pump();
    expect(find.text('新しいバージョンがあります'), findsOneWidget);
    expect(find.textContaining('新しいバージョン bbb2222 があります'), findsOneWidget);

    await tester.tap(find.byKey(ValueKey('update-apply')));
    await tester.pump();
    expect(reloaded, isTrue);
  });

  testWidgets('帯の×（あとで）で閉じ、設定には残る', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    final u = UpdateService(current: 'aaa1111', fetchLatest: () async => 'bbb2222');
    Fl.use(Brightness.light);
    await tester.pumpWidget(StoreScope(
      store: store,
      child: MaterialApp(
        theme: buildFluentTheme(),
        home: Scaffold(body: Column(children: [UpdateBanner(service: u), UpdateStatus(service: u)])),
      ),
    ));
    await u.check(force: true);
    await tester.pump();
    await tester.tap(find.byTooltip('あとで'));
    await tester.pump();
    expect(find.byKey(ValueKey('update-banner')), findsNothing);
    expect(find.textContaining('bbb2222 があります'), findsOneWidget);
  });
}
