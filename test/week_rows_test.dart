import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:schedule_check/main.dart';
import 'package:schedule_check/models.dart';
import 'package:schedule_check/store.dart';
import 'package:schedule_check/ui/edit_pages.dart';
import 'package:schedule_check/ui/mini_month.dart';
import 'package:schedule_check/ui/time_grid.dart';
import 'package:schedule_check/ui/todo_panel.dart';
import 'package:schedule_check/ui/week_rows.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _today = dateOnly(DateTime.now());

Event _ev(String id, String title, int startMin, int endMin,
        {DateTime? date, String place = '', int endOffset = 0}) =>
    Event(
        id: id,
        title: title,
        calendarId: 'lecture',
        date: date ?? _today,
        startMin: startMin,
        endMin: endMin,
        place: place,
        endOffset: endOffset);

Future<AppStore> _store() async {
  SharedPreferences.setMockInitialValues({'ui.view': 'week', 'ui.help.seen': '1'});
  final store = await AppStore.load();
  store.setRowFrame(true);
  store.upsertEvent(_ev('e1', '授業', 10 * 60, 12 * 60, place: 'A1'));
  store.upsertTask(TaskItem(id: 't1', title: 'レポート提出', due: _today, dueMin: 17 * 60));
  return store;
}

Future<void> _open(WidgetTester tester, AppStore store, Size size, {double text = 1}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  await tester.pumpWidget(ScheduleApp(store: store));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('広い画面: 脇の列を置かず、週の表が全幅を使う', (tester) async {
    await _open(tester, await _store(), const Size(1366, 800));
    expect(find.byType(WeekRows), findsOneWidget);
    expect(find.byType(TimeGrid), findsNothing);
    expect(tester.getSize(find.byType(WeekRows)).width, 1366);
    // 時間の部分だけでも、幅の 7 割を超える
    expect((1366 - WeekRows.dateW - WeekRows.sideW(1366)) / 1366, greaterThan(0.7));
    // 1 週間が、縦に動かさずに収まる
    expect(tester.state<ScrollableState>(find.descendant(
            of: find.byType(WeekRows), matching: find.byType(Scrollable)).first)
        .position.maxScrollExtent, 0);
    // 締め切りは、その日の段に出る
    expect(find.descendant(of: find.byType(WeekRows), matching: find.text('レポート提出')),
        findsOneWidget);
    expect(find.text('17:00'), findsNWidgets(2)); // 目盛りと、締め切りの時刻
  });

  testWidgets('広い画面: 低い窓でも、1 週間が縦に動かさずに収まる', (tester) async {
    final store = await _store();
    for (final size in const [Size(1200, 600), Size(1366, 657), Size(1920, 1000)]) {
      await _open(tester, store, size);
      expect(
          tester
              .state<ScrollableState>(find
                  .descendant(of: find.byType(WeekRows), matching: find.byType(Scrollable))
                  .first)
              .position
              .maxScrollExtent,
          0,
          reason: '$size');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('広い画面: 予定・空いている所・日付・締め切りを押せる', (tester) async {
    final store = await _store();
    await _open(tester, store, const Size(1366, 800));
    await tester.tap(find.text('授業'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('編集'), findsWidgets);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    // 今日の段の 14 時台を押すと、14:00 からの予定を作る画面
    final hourW = (1366 - WeekRows.dateW - WeekRows.sideW(1366)) / 14;
    final y = tester.getCenter(find.text('授業')).dy;
    await tester.tapAt(Offset(WeekRows.dateW + hourW * 6.2, y));
    await tester.pumpAndSettle();
    final page = tester.widget<EventEditPage>(find.byType(EventEditPage));
    expect(page.initialDate, _today);
    expect(page.initialStartMin, 14 * 60);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('レポート提出を完了にする'));
    await tester.pumpAndSettle();
    expect(store.tasks.single.done, isTrue);

    await tester.tap(find.text('今日').last);
    await tester.pumpAndSettle();
    expect(find.byType(WeekRows), findsNothing);
    expect(find.byType(TimeGrid), findsOneWidget);
  });

  testWidgets('広い画面: 上の行から To Do・取り込み・設定へ移り、日付から月の表が出る', (tester) async {
    await _open(tester, await _store(), const Size(1100, 720));
    expect(find.byType(MiniMonth), findsNothing);
    await tester.tap(find.byKey(const ValueKey('date-sheet')));
    await tester.pumpAndSettle();
    expect(find.byType(MiniMonth), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(MiniMonth), findsNothing);
    for (final t in ['To Do', '取り込み', '設定']) {
      await tester.tap(find.text(t).last);
      await tester.pumpAndSettle();
      expect(find.byType(WeekRows), findsNothing, reason: t);
    }
    await tester.tap(find.text('予定').last);
    await tester.pumpAndSettle();
    expect(find.byType(WeekRows), findsOneWidget);
    expect(find.byType(TodoPanel), findsNothing);
  });

  testWidgets('狭い画面: 今日だけ開いていて、ほかの日は押すと開く', (tester) async {
    final store = await _store();
    final other = _today.weekday == DateTime.saturday ? addDays(_today, -1) : addDays(_today, 1);
    store.upsertEvent(_ev('e2', '別の日の予定', 13 * 60, 14 * 60, date: other, place: 'B2'));
    await _open(tester, store, const Size(390, 800));
    expect(find.byType(WeekList), findsOneWidget);
    expect(find.text('10:00〜12:00  A1'), findsOneWidget);
    expect(find.text('13:00〜14:00  B2'), findsNothing);
    await tester.tap(find.textContaining('別の日の予定'));
    await tester.pumpAndSettle();
    expect(find.text('13:00〜14:00  B2'), findsOneWidget);
    expect(find.text('10:00〜12:00  A1'), findsNothing);
    // 横にはらうと次の週へ
    await tester.fling(find.byType(WeekList), const Offset(-300, 0), 1200);
    await tester.pumpAndSettle();
    expect(find.textContaining('別の日の予定'), findsNothing);
  });

  testWidgets('重なり・短い予定・早朝・日またぎ・長い題名でも、はみ出さない', (tester) async {
    final store = await _store();
    final next = addDays(_today, 1);
    for (final e in [
      _ev('a', '重なる予定', 10 * 60 + 30, 12 * 60 + 30, place: '3 号館'),
      _ev('b', '電話', 11 * 60, 11 * 60 + 15),
      _ev('c', 'とても長い題名の予定で枠の中に入りきらないもの', 11 * 60, 13 * 60, place: 'とても長い名前の場所の大講義室'),
      _ev('d', '朝の観測', 5 * 60 + 30, 7 * 60),
      _ev('n', '夜行バス', 22 * 60 + 30, 6 * 60, endOffset: 1, place: '東京駅'),
      _ev('z', '深夜の作業', 23 * 60, 23 * 60 + 59, date: next),
      Event(id: 'all', title: '冬休み', calendarId: 'other', date: _today, endOffset: 2),
    ]) {
      store.upsertEvent(e);
    }
    for (var i = 0; i < 6; i++) {
      store.upsertTask(TaskItem(id: 'x$i', title: '長めの題名の締め切りその $i', due: _today, dueMin: i * 200));
    }
    for (final (size, text) in [
      (const Size(1366, 800), 1.0),
      (const Size(1100, 600), 1.0),
      (const Size(1366, 800), 1.5),
      (const Size(1100, 700), 2.0),
      (const Size(820, 1100), 1.0),
      (const Size(390, 800), 1.0),
      (const Size(320, 600), 1.0),
      (const Size(360, 700), 2.0),
    ]) {
      await _open(tester, store, size, text: text);
      expect(tester.takeException(), isNull, reason: '$size 文字 $text');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('キーボードだけで予定を開ける', (tester) async {
    await _open(tester, await _store(), const Size(1366, 800));
    var opened = false;
    for (var i = 0; i < 60 && !opened; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final f = FocusManager.instance.primaryFocus?.context;
      if (f == null) continue;
      final here = find.descendant(
          of: find.byElementPredicate((e) => e == f), matching: find.text('授業'));
      if (here.evaluate().length == 1 &&
          (f.findRenderObject()! as RenderBox).size.width < 400) {
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        opened = true;
      }
    }
    expect(opened, isTrue);
    expect(find.byTooltip('編集'), findsWidgets);
  });

  testWidgets('形は端末に覚え、いつでも前の形に戻せる', (tester) async {
    final store = await _store();
    await _open(tester, store, const Size(1366, 800));
    store.setRowFrame(false);
    await tester.pumpAndSettle();
    expect(find.byType(WeekRows), findsNothing);
    expect(find.byType(TimeGrid), findsOneWidget);
    expect(find.text('新しい予定'), findsOneWidget);
    expect((await SharedPreferences.getInstance()).getString('ui.frame'), 'columns');
  });
}
