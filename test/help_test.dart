import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:schedule_check/help_content.dart';
import 'package:schedule_check/store.dart';
import 'package:schedule_check/ui/fluent.dart';
import 'package:schedule_check/ui/help_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('使い方: 章の id は重ならず、どの章にも中身がある', () {
    final ids = helpChapters.map((c) => c.id).toList();
    expect(ids.toSet().length, ids.length);
    for (final c in helpChapters) {
      expect(c.title, isNotEmpty);
      expect(c.lead, isNotEmpty);
      expect(c.blocks, isNotEmpty, reason: c.id);
    }
  });

  testWidgets('使い方: 見出しを押すと開き、もう一度押すと閉じる（開くのは 1 つ）', (tester) async {
    Fl.use(Brightness.light);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: buildFluentTheme(),
      home: Scaffold(body: HelpPage()),
    ));
    expect(find.text('1. はじめに（ホーム画面に置く）'), findsOneWidget);
    expect(find.textContaining('ホーム画面に追加'), findsNothing);

    await tester.tap(find.byKey(ValueKey('help-start')));
    await tester.pumpAndSettle();
    expect(find.textContaining('「ホーム画面に追加」を選び'), findsOneWidget);

    await tester.tap(find.byKey(ValueKey('help-screen')));
    await tester.pumpAndSettle();
    expect(find.textContaining('「ホーム画面に追加」を選び'), findsNothing);
    expect(find.textContaining('「日 ▼」を押すと'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('使い方: 章を指定して開くと、その章が開いて見える', (tester) async {
    Fl.use(Brightness.light);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: buildFluentTheme(),
      home: Scaffold(body: HelpPage(initial: 'trouble')),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Q. 通知が来ない'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Q. 通知が来ない')).dy, lessThan(844));
  });

  testWidgets('初めての人への帯: 「使い方を見る」か × で、もう出さない', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    Fl.use(Brightness.light);
    await tester.pumpWidget(StoreScope(
      store: store,
      child: MaterialApp(theme: buildFluentTheme(), home: Scaffold(body: FirstRunBanner())),
    ));
    expect(find.byKey(ValueKey('first-run-banner')), findsOneWidget);
    await tester.tap(find.byTooltip('案内を閉じる'));
    await tester.pump();
    expect(find.byKey(ValueKey('first-run-banner')), findsNothing);
    expect(store.helpSeen, isTrue);
  });
}
