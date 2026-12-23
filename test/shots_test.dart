// 主な画面の画像を撮る（目の確認用）。ふだんのテストでは飛ばす。
// 撮る: KM1_SHOTS=1 KM1_FONT_JP=<Noto Sans JP の ttf・otf・ttc> flutter test test/shots_test.dart --update-goldens
// → test/shots/<画面>_<幅>.png（.gitignore 済み）
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:km1/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:schedule_check/main.dart';
import 'package:schedule_check/models.dart';
import 'package:schedule_check/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<AppStore> _store() async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  final today = dateOnly(DateTime.now());
  final mon = addDays(today, -(today.weekday % 7));
  void ev(String id, String t, String cal, int day, int s, int e, {String place = ''}) => store.upsertEvent(
      Event(id: id, title: t, calendarId: cal, date: addDays(mon, day), startMin: s, endMin: e, place: place));
  ev('a', '気象学', 'lecture', 1, 9 * 60, 10 * 60 + 40, place: 'W5-201');
  ev('b', '統計演習', 'lecture', 1, 13 * 60, 14 * 60 + 40, place: 'W2-101');
  ev('c', 'アルバイト', 'shift', 1, 17 * 60 + 30, 21 * 60 + 30);
  ev('d', '地球化学実験', 'lecture', 2, 13 * 60, 16 * 60 + 10, place: '実験棟 2F');
  ev('e', 'ゼミ', 'other', 3, 10 * 60 + 40, 12 * 60 + 10);
  ev('f', 'アルバイト', 'shift', 4, 18 * 60, 22 * 60);
  ev('g', '気象学', 'lecture', 5, 9 * 60, 10 * 60 + 40, place: 'W5-201');
  store.upsertTask(TaskItem(id: 't1', title: '統計演習 レポート 3', due: addDays(today, 1), important: true));
  store.upsertTask(TaskItem(id: 't2', title: '地球化学 小テストの復習', due: addDays(today, 3)));
  store.upsertTask(TaskItem(id: 't3', title: 'サークル 会計報告', due: addDays(today, 10)));
  return store;
}

void main() {
  if (!km1Shots) return;
  km1SetUpFonts();
  setUpAll(() async {
    final l = FontLoader('packages/km2/KM2Gothic')
      ..addFont(rootBundle.load('packages/km2/fonts/KM2Gothic-Regular.ttf'))
      ..addFont(rootBundle.load('packages/km2/fonts/KM2Gothic-Bold.ttf'));
    await l.load();
    for (final f in ['Regular', 'Filled']) {
      await (FontLoader('packages/fluentui_system_icons/FluentSystemIcons-$f')
            ..addFont(rootBundle.load('packages/fluentui_system_icons/fonts/FluentSystemIcons-$f.ttf')))
          .load();
    }
  });
  Directory('test/shots').createSync(recursive: true);
  for (final (w, h, touch) in [(1366.0, 768.0, false), (393.0, 852.0, true)]) {
    testWidgets('撮る $w', (t) async {
      debugDefaultTargetPlatformOverride = touch ? TargetPlatform.android : TargetPlatform.windows;
      t.view.physicalSize = Size(w, h);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(ScheduleApp(store: await _store()));
      await t.pumpAndSettle();
      Future<void> shot(String n) async {
        await expectLater(find.byType(ScheduleApp), matchesGoldenFile('shots/${n}_${w.toInt()}.png'));
      }
      Future<void> close() async {
        await t.state<NavigatorState>(find.byType(Navigator).first).maybePop();
        await t.pumpAndSettle();
      }
      await shot('calendar');
      if (w > 1000) {
        await t.tap(find.text('予定を追加').first);
      } else {
        await t.tap(find.byTooltip('追加'));
        await t.pumpAndSettle();
        await t.tap(find.text('予定を作る').last);
      }
      await t.pumpAndSettle();
      await shot('edit');
      await close();
      for (final (label, name) in [('To Do', 'todo'), ('取り込み', 'import'), ('設定', 'settings'), ('予定', 'back')]) {
        await t.tap(find.text(label).last);
        await t.pumpAndSettle();
        if (name != 'back') await shot(name);
      }
      await t.tap(find.byTooltip('表示形式'));
      await t.pumpAndSettle();
      await shot('menu');
      await t.tap(find.text('月').last);
      await t.pumpAndSettle();
      await shot('month');
      debugDefaultTargetPlatformOverride = null;
    });
  }
}
